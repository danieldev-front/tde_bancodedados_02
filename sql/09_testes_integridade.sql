
SET NAMES utf8mb4;
USE clinica_db;

-- =====================================================================
-- PARTE A - Tentativas INVaLIDAS (o banco deve RECUSAR)
-- ======================================================================

-- A1) UNIQUE: CPF duplicado.                       ESPERADO: ERROR 1062 (23000) Duplicate entry
INSERT INTO paciente (nome, cpf, data_nascimento, sexo)
VALUES ('Teste Duplicado', '52000000013', '1990-01-01', 'F');

-- A2) FOREIGN KEY: consulta para paciente inexistente.   ESPERADO: ERROR 1452 (23000) foreign key
INSERT INTO consulta (id_paciente, id_medico, id_especialidade, id_sala,
                      data_hora_inicio, data_hora_fim, valor_consulta)
VALUES (999999, 1, 1, 1, NOW() + INTERVAL 40 DAY, NOW() + INTERVAL 40 DAY + INTERVAL 30 MINUTE, 200);

-- A3) CHECK: fim da consulta antes do início.      ESPERADO: ERROR 3819 (HY000) Check constraint 'chk_consulta_periodo'
INSERT INTO consulta (id_paciente, id_medico, id_especialidade, id_sala,
                      data_hora_inicio, data_hora_fim, valor_consulta)
VALUES (1, 1, 1, 1, NOW() + INTERVAL 40 DAY, NOW() + INTERVAL 40 DAY - INTERVAL 30 MINUTE, 200);

-- A4) CHECK: CPF com letras.                       ESPERADO: ERROR 3819 'chk_paciente_cpf'
INSERT INTO paciente (nome, cpf, data_nascimento, sexo)
VALUES ('CPF Inválido', 'ABC45678901', '1990-01-01', 'M');

-- A5) CHECK: convênio sem carteirinha.             ESPERADO: ERROR 3819 'chk_paciente_convenio_carteirinha'
INSERT INTO paciente (nome, cpf, data_nascimento, sexo, id_convenio)
VALUES ('Sem Carteirinha', '99999999999', '1990-01-01', 'F', 1);

-- A6) NOT NULL: nome ausente.                      ESPERADO: ERROR 1364 Field 'nome' doesn't have a default value
INSERT INTO paciente (cpf, data_nascimento, sexo) VALUES ('88888888888', '1990-01-01', 'F');

-- A7) FK RESTRICT: excluir médico que possui consultas.  ESPERADO: ERROR 1451 Cannot delete or update a parent row
DELETE FROM medico WHERE id_medico = 1;

-- A8) TRIGGER RN-01: nascimento no futuro.         ESPERADO: ERROR 1644 (45000) Data de nascimento não pode ser futura.
INSERT INTO paciente (nome, cpf, data_nascimento, sexo)
VALUES ('Do Futuro', '77777777777', CURDATE() + INTERVAL 1 DAY, 'M');

-- A9) TRIGGER RN-15: excluir consulta realizada.   ESPERADO: ERROR 1644 Consulta realizada não pode ser excluída.
DELETE FROM consulta WHERE status = 'REALIZADA' LIMIT 1;

-- A10) TRIGGER RN-07: alterar consulta encerrada.  ESPERADO: ERROR 1644 Consulta encerrada ... não pode ser alterada.
UPDATE consulta SET observacoes = 'tentativa' WHERE id_consulta = 1;

-- ======================================================================
-- PARTE B - Regras de negócio nas PROCEDURES (fluxo feliz + erros)
-- =====================================================================

-- B1) Agendar com sucesso (médico 1, esp. 1, sala 1) daqui a 30 dias às 09:00.
SET @inicio := TIMESTAMP(CURDATE() + INTERVAL 30 DAY, '09:00:00');
CALL sp_agendar_consulta(500, 1, 1, 1, @inicio, 30, @id_nova);
SELECT @id_nova AS id_consulta_criada;
SELECT id_consulta, status, tipo, valor_consulta FROM consulta WHERE id_consulta = @id_nova;

-- B2) Mesmo médico, horário sobreposto (09:15), outro paciente/sala.
--     ESPERADO: ERROR 1644 Conflito de agenda: o médico já possui consulta neste horário.
CALL sp_agendar_consulta(501, 1, 1, 2, @inicio + INTERVAL 15 MINUTE, 30, @id_x);

-- B3) Agendar no passado.   ESPERADO: ERROR 1644 Nao é possível agendar consulta no passado.
CALL sp_agendar_consulta(502, 1, 1, 1, NOW() - INTERVAL 1 DAY, 30, @id_x);

-- B4) Medico 1 não é de Neurologia (esp. 8).  ESPERADO: ERROR 1644 O médico não atende nesta especialidade.
CALL sp_agendar_consulta(502, 1, 8, 1, @inicio + INTERVAL 2 DAY, 30, @id_x);

-- B5) TRANSAÇÃO 1 - cancelar (consulta + procedimentos previstos) e ver a auditoria.
CALL sp_adicionar_procedimento(@id_nova, 1, 1);               -- inclui ECG previsto
SELECT * FROM consulta_procedimento WHERE id_consulta = @id_nova;
CALL sp_cancelar_consulta(@id_nova, 'Paciente solicitou remarcação');
SELECT id_consulta, status, motivo_cancelamento FROM consulta WHERE id_consulta = @id_nova;
SELECT COUNT(*) AS itens_restantes FROM consulta_procedimento WHERE id_consulta = @id_nova;  -- 0
SELECT status_anterior, status_novo, usuario_db, data_evento
  FROM auditoria_consulta WHERE id_consulta = @id_nova ORDER BY id_auditoria;

-- B6) Cancelar de novo.  ESPERADO: ERROR 1644 Só é possível cancelar consultas AGENDADA ou CONFIRMADA.
CALL sp_cancelar_consulta(@id_nova, 'Tentando cancelar outra vez');

-- B7) TRANSAÇÃO 2 - ROLLBACK comprovado: CID-10 inválido faz o CHECK do prontuário falhar
--     e NADA muda (a consulta continua CONFIRMADA e sem cobranças).
SELECT id_consulta INTO @id_pend
  FROM consulta WHERE status = 'CONFIRMADA' AND data_hora_inicio < NOW() ORDER BY id_consulta LIMIT 1;

CALL sp_registrar_atendimento(@id_pend, 'Dor de cabeça', 'Cefaleia', 'ERRADO1', 'Repouso');
--   ESPERADO: ERROR 3819 'chk_prontuario_cid10' (e ROLLBACK automático)
SELECT status FROM consulta WHERE id_consulta = @id_pend;                    -- continua CONFIRMADA
SELECT COUNT(*) AS prontuarios FROM prontuario WHERE id_consulta = @id_pend;  -- 0
SELECT COUNT(*) AS cobrancas   FROM pagamento  WHERE id_consulta = @id_pend;  -- 0

-- B8) TRANSAÇÃO 2 - sucesso: prontuário + status REALIZADA + cobranças paciente/convênio.
CALL sp_adicionar_procedimento(@id_pend, 1, 1);                               -- ECG
CALL sp_registrar_atendimento(@id_pend, 'Dor de cabeça recorrente', 'Cefaleia tensional', 'G44.2', 'Hidratação e repouso');
SELECT status FROM consulta WHERE id_consulta = @id_pend;                     -- REALIZADA
SELECT id_pagamento, forma, valor, status FROM pagamento WHERE id_consulta = @id_pend;
SELECT fn_total_consulta(@id_pend)   AS total,
       fn_valor_paciente(@id_pend)   AS paciente,
       fn_valor_convenio(@id_pend)   AS convenio;                            -- paciente + convênio = total

-- B9) Cobrança acima do total.  ESPERADO: ERROR 1644 A soma das cobranças excede o valor total da consulta.
INSERT INTO pagamento (id_consulta, forma, valor, status) VALUES (@id_pend, 'PIX', 99999.00, 'PENDENTE');

-- B10) Baixar a cobrança do paciente (data é preenchida pelo trigger).
SELECT MIN(id_pagamento) INTO @id_pg FROM pagamento WHERE id_consulta = @id_pend AND status = 'PENDENTE';
CALL sp_baixar_pagamento(@id_pg, 'PIX');
SELECT id_pagamento, forma, status, data_pagamento FROM pagamento WHERE id_pagamento = @id_pg;

-- B11) Prescrição: controlado exige CID-10 (aqui tem G44.2, então passa).
CALL sp_prescrever_medicamento(@id_pend, 7, '1 comprimido à noite', 10, 1);   -- Rivotril (controlado)
SELECT * FROM prescricao WHERE id_consulta = @id_pend;

-- B12) Prescrever em consulta que NÃO foi realizada.  ESPERADO: ERROR 1644 Só é possível prescrever em consulta REALIZADA.
CALL sp_prescrever_medicamento(@id_nova, 1, '1 comprimido', 5, 1);

-- B13) Resultados para o backend.
CALL sp_historico_paciente(1);
CALL sp_faturamento_periodo(CURDATE() - INTERVAL 90 DAY, CURDATE());
