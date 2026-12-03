
SET NAMES utf8mb4;
USE clinica_db;

-- ======================================================================
-- OTIMIZAÇÃO 1 - Faltas recentes (base das consultas Q02 e Q09)
-- Problema: filtra por status (baixa seletividade sozinho) + faixa de datas.=
-- Antes: varredura completa de consulta (~12 mil linhas).
-- Soluçao: índice COMPOSTO (status, data_hora_inicio): igualdade primeiro,
-- intervalo depois => o MySQL entra direto na faixa 'FALTOU' + datas.
-- =====================================================================
EXPLAIN ANALYZE
SELECT COUNT(*)
FROM consulta
WHERE status = 'FALTOU'
  AND data_hora_inicio >= CURDATE() - INTERVAL 90 DAY;

CREATE INDEX idx_consulta_status_data ON consulta (status, data_hora_inicio);

EXPLAIN ANALYZE
SELECT COUNT(*)
FROM consulta
WHERE status = 'FALTOU'
  AND data_hora_inicio >= CURDATE() - INTERVAL 90 DAY;
-- Também acelera: vw_agenda_futura e a Q01 (status IN (...) + data).

-- =====================================================================
-- OTIMIZAÇÃO 2 - Agenda de um médico em um período
-- (tela de agenda + validação de conflito em sp_validar_conflito_agenda)
-- Antes: usa o índice automático da FK (id_medico, id_especialidade): lê as
--        ~600 consultas do médico e filtra datas + ordena em memória (filesort).
-- Solução: índice COMPOSTO (id_medico, data_hora_inicio): igualdade no médico
--        e intervalo na data; já devolve em ordem de data (sem filesort).
-- =====================================================================
EXPLAIN ANALYZE
SELECT id_consulta, data_hora_inicio, status
FROM consulta
WHERE id_medico = 7
  AND data_hora_inicio >= CURDATE() - INTERVAL 60 DAY
  AND data_hora_inicio <  CURDATE()
ORDER BY data_hora_inicio;

CREATE INDEX idx_consulta_medico_data ON consulta (id_medico, data_hora_inicio);

EXPLAIN ANALYZE
SELECT id_consulta, data_hora_inicio, status
FROM consulta
WHERE id_medico = 7
  AND data_hora_inicio >= CURDATE() - INTERVAL 60 DAY
  AND data_hora_inicio <  CURDATE()
ORDER BY data_hora_inicio;

-- Mesma ideia para a validação de conflito de SALA e de PACIENTE (RN-06):
CREATE INDEX idx_consulta_sala_data     ON consulta (id_sala, data_hora_inicio);
-- (id_paciente, status, data): índice de COBERTURA para Q06 (NOT EXISTS),
-- histórico do paciente e conflito de paciente - responde sem ler a tabela.
CREATE INDEX idx_consulta_paciente_status_data ON consulta (id_paciente, status, data_hora_inicio);

-- =====================================================================
-- OTIMIZAÇÃO 3 - Cobranças pendentes (vw_pendencias_financeiras, Q11)
-- Antes: varredura completa de pagamento (~10 mil linhas) para achar PENDENTE.
-- Solução: índice (status, id_consulta): localiza os PENDENTES (poucos) e já
-- traz id_consulta para o JOIN com consulta (cobertura parcial).
-- =====================================================================
EXPLAIN ANALYZE
SELECT pg.id_pagamento, pg.valor, c.data_hora_inicio
FROM pagamento pg
JOIN consulta c ON c.id_consulta = pg.id_consulta
WHERE pg.status = 'PENDENTE';

CREATE INDEX idx_pagamento_status_consulta ON pagamento (status, id_consulta);

EXPLAIN ANALYZE
SELECT pg.id_pagamento, pg.valor, c.data_hora_inicio
FROM pagamento pg
JOIN consulta c ON c.id_consulta = pg.id_consulta
WHERE pg.status = 'PENDENTE';

-- =====================================================================--
-- OTIMIZAÇÃO 4 - Busca de paciente por nome (tela de CRUD do backend)
-- Antes: varredura completa de paciente (3.000 linhas).
-- =====================================================================
EXPLAIN ANALYZE
SELECT id_paciente, nome FROM paciente WHERE nome LIKE 'Ana S%';

CREATE INDEX idx_paciente_nome ON paciente (nome);

EXPLAIN ANALYZE
SELECT id_paciente, nome FROM paciente WHERE nome LIKE 'Ana S%';

-- =====================================================================-
-- DEMAIS ÍNDICES (justificativa do porquê de cada coluna)
-- =====================================================================
-- prontuario(cid10): Q13 agrupa/filtra por CID-10; coluna usada em GROUP BY
-- e WHERE cid10 IS NOT NULL.
CREATE INDEX idx_prontuario_cid10 ON prontuario (cid10);

-- auditoria_consulta(id_consulta, data_evento): "linha do tempo de uma consulta"
-- = igualdade em id_consulta + ordenação cronológica por data_evento.
CREATE INDEX idx_auditoria_consulta_data ON auditoria_consulta (id_consulta, data_evento);

-- medicamento(principio_ativo): busca/relatório por princípio ativo (genéricos).
CREATE INDEX idx_medicamento_principio ON medicamento (principio_ativo);

-- Resumo - tabelas com índices próprios criados aqui: consulta (4), pagamento,
-- paciente, prontuario, auditoria_consulta, medicamento  => 6 tabelas.
-- Índices que o InnoDB já cria por FK/UNIQUE continuam valendo:
--   consulta_procedimento.id_procedimento, prescricao.id_medicamento,
--   paciente.id_convenio, medico_especialidade.id_especialidade, etc.
