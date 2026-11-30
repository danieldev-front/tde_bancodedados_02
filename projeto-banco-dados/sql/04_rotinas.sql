
SET NAMES utf8mb4;
USE clinica_db;

DELIMITER $$

-- ######################################################################
--                              FUNÇÕES
-- #####################################################################

-- ---------------------------------------------------------------------
-- fn_idade: idade em anos completos numa data de referência.
-- Recebe a data de referência por parâmetro => DETERMINISTIC (reutilizável
-- tanto para "idade hoje" quanto para "idade no dia da consulta").
-- ---------------------------------------------------------------------
DROP FUNCTION IF EXISTS fn_idade$$
CREATE FUNCTION fn_idade(p_nascimento DATE, p_referencia DATE)
RETURNS INT
DETERMINISTIC
NO SQL
BEGIN
  RETURN TIMESTAMPDIFF(YEAR, p_nascimento, p_referencia);
END$$

-- ---------------------------------------------------------------------
-- fn_faixa_etaria: classifica a idade em faixas para relatórios.
-- ---------------------------------------------------------------------
DROP FUNCTION IF EXISTS fn_faixa_etaria$$
CREATE FUNCTION fn_faixa_etaria(p_idade INT)
RETURNS VARCHAR(20)
DETERMINISTIC
NO SQL
BEGIN
  RETURN CASE
           WHEN p_idade IS NULL THEN 'Desconhecida'
           WHEN p_idade < 18    THEN '0-17'
           WHEN p_idade < 30    THEN '18-29'
           WHEN p_idade < 45    THEN '30-44'
           WHEN p_idade < 60    THEN '45-59'
           ELSE '60+'
         END;
END$$

-- ----------------------------------------------------------------------
-- fn_total_consulta: valor_consulta + soma dos procedimentos da consulta.
-- ATENÇÃO (desempenho): executa 1 consulta por chamada. Use em listas
-- pequenas ou depois de LIMIT; para relatórios em massa prefira JOIN/CTE.
-- ---------------------------------------------------------------------
DROP FUNCTION IF EXISTS fn_total_consulta$$
CREATE FUNCTION fn_total_consulta(p_id_consulta BIGINT UNSIGNED)
RETURNS DECIMAL(12,2)
NOT DETERMINISTIC
READS SQL DATA
BEGIN
  DECLARE v_total DECIMAL(12,2);

  SELECT c.valor_consulta
         + COALESCE((SELECT SUM(cp.quantidade * cp.valor_unitario)
                     FROM consulta_procedimento cp
                     WHERE cp.id_consulta = c.id_consulta), 0)
    INTO v_total
    FROM consulta c
   WHERE c.id_consulta = p_id_consulta;

  RETURN COALESCE(v_total, 0);
END$$

-- ---------------------------------------------------------------------
-- fn_valor_paciente (RN-11): parte que o PACIENTE paga.
-- total * (1 - cobertura%). Particular => cobertura 0 => paga tudo.
-- -----------------------------------------------------------------------
DROP FUNCTION IF EXISTS fn_valor_paciente$$
CREATE FUNCTION fn_valor_paciente(p_id_consulta BIGINT UNSIGNED)
RETURNS DECIMAL(12,2)
NOT DETERMINISTIC
READS SQL DATA
BEGIN
  DECLARE v_cobertura DECIMAL(5,2) DEFAULT 0;

  SELECT COALESCE(cv.percentual_cobertura, 0)
    INTO v_cobertura
    FROM consulta c
    JOIN paciente p       ON p.id_paciente = c.id_paciente
    LEFT JOIN convenio cv ON cv.id_convenio = p.id_convenio
   WHERE c.id_consulta = p_id_consulta;

  RETURN ROUND(fn_total_consulta(p_id_consulta) * (1 - v_cobertura / 100), 2);
END$$

-- ----------------------------------------------------------------------
-- fn_valor_convenio: parte do CONVÊNIO = total - parte do paciente.
-- (Calculado por diferença para que as duas partes SEMPRE somem o total.)
-- ---------------------------------------------------------------------
DROP FUNCTION IF EXISTS fn_valor_convenio$$
CREATE FUNCTION fn_valor_convenio(p_id_consulta BIGINT UNSIGNED)
RETURNS DECIMAL(12,2)
NOT DETERMINISTIC
READS SQL DATA
BEGIN
  RETURN fn_total_consulta(p_id_consulta) - fn_valor_paciente(p_id_consulta);
END$$


-- #####################################################################
--                           PROCEDIMENTOS
-- #####################################################################

-- ---------------------------------------------------------------------
-- sp_validar_conflito_agenda (RN-06) - USO INTERNO (chamada pelos triggers)
-- Impede dois atendimentos sobrepostos para o mesmo MÉDICO, SALA ou PACIENTE.
-- Dois intervalos se sobrepõem quando: inicio_A < fim_B  E  fim_A > inicio_B.
-- Consultas CANCELADAS liberam o horário.
-- OTIMIZAÇÃO: como nenhuma consulta dura mais de 8h (CHECK), basta olhar
-- consultas que COMEÇARAM nas 8h anteriores => range scan curto nos índices
-- (id_medico, data_hora_inicio), (id_sala, ...) e (id_paciente, ...) - ver 08.
-- p_id_consulta: id da consulta que está sendo alterada (0 em INSERT),
-- para ela não conflitar consigo mesma.
-- ---------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_validar_conflito_agenda$$
CREATE PROCEDURE sp_validar_conflito_agenda(
  IN p_id_consulta BIGINT UNSIGNED,
  IN p_id_medico   INT UNSIGNED,
  IN p_id_sala     INT UNSIGNED,
  IN p_id_paciente INT UNSIGNED,
  IN p_inicio      DATETIME,
  IN p_fim         DATETIME
)
BEGIN
  DECLARE v_conflitos INT DEFAULT 0;

  SELECT COUNT(*) INTO v_conflitos
    FROM consulta c
   WHERE c.id_medico = p_id_medico
     AND c.id_consulta <> p_id_consulta
     AND c.status <> 'CANCELADA'
     AND c.data_hora_inicio >  p_inicio - INTERVAL 8 HOUR
     AND c.data_hora_inicio <  p_fim
     AND c.data_hora_fim    >  p_inicio;
  IF v_conflitos > 0 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Conflito de agenda: o médico já possui consulta neste horário.';
  END IF;

  SELECT COUNT(*) INTO v_conflitos
    FROM consulta c
   WHERE c.id_sala = p_id_sala
     AND c.id_consulta <> p_id_consulta
     AND c.status <> 'CANCELADA'
     AND c.data_hora_inicio >  p_inicio - INTERVAL 8 HOUR
     AND c.data_hora_inicio <  p_fim
     AND c.data_hora_fim    >  p_inicio;
  IF v_conflitos > 0 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Conflito de agenda: a sala já está ocupada neste horário.';
  END IF;

  SELECT COUNT(*) INTO v_conflitos
    FROM consulta c
   WHERE c.id_paciente = p_id_paciente
     AND c.id_consulta <> p_id_consulta
     AND c.status <> 'CANCELADA'
     AND c.data_hora_inicio >  p_inicio - INTERVAL 8 HOUR
     AND c.data_hora_inicio <  p_fim
     AND c.data_hora_fim    >  p_inicio;
  IF v_conflitos > 0 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Conflito de agenda: o paciente já possui consulta neste horário.';
  END IF;
END$$


-- sp_agendar_consulta  (RN-04, RN-05, RN-06, RN-08)
-- Cria a consulta de forma ATÔMICA e devolve o id em p_id_consulta (OUT).
--  * Trava a linha do médico (FOR UPDATE): duas recepcionistas agendando o
--    mesmo médico ao mesmo tempo são serializadas => sem "furar" a validação.
--  * RN-08: se o paciente teve consulta REALIZADA com o mesmo médico e
--    especialidade nos 30 dias anteriores => tipo RETORNO, valor 0.
--    Caso contrário => tipo PRIMEIRA, valor = preço de tabela da especialidade.
--  * Validações de passado/ativo/conflito acontecem no trigger trg_consulta_bi.
-- Python: out = cursor.callproc('sp_agendar_consulta', [pac, med, esp, sala, dt, 30, 0])
--         id_novo = out[6]
-- ---------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_agendar_consulta$$
CREATE PROCEDURE sp_agendar_consulta(
  IN  p_id_paciente      INT UNSIGNED,
  IN  p_id_medico        INT UNSIGNED,
  IN  p_id_especialidade INT UNSIGNED,
  IN  p_id_sala          INT UNSIGNED,
  IN  p_inicio           DATETIME,
  IN  p_duracao_min      INT,
  OUT p_id_consulta      BIGINT UNSIGNED
)
BEGIN
  DECLARE v_medico_ativo TINYINT DEFAULT NULL;
  DECLARE v_vinculos     INT DEFAULT 0;
  DECLARE v_retornos     INT DEFAULT 0;
  DECLARE v_valor_base   DECIMAL(10,2) DEFAULT NULL;
  DECLARE v_tipo         VARCHAR(10) DEFAULT 'PRIMEIRA';
  DECLARE v_valor        DECIMAL(10,2);

  DECLARE EXIT HANDLER FOR SQLEXCEPTION
  BEGIN
    ROLLBACK;
    RESIGNAL;
  END;

  SET p_id_consulta = NULL;

  IF p_inicio IS NULL OR p_duracao_min IS NULL OR p_duracao_min < 5 OR p_duracao_min > 480 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Informe início e duração entre 5 e 480 minutos.';
  END IF;

  START TRANSACTION;

  -- trava o médico para serializar agendamentos concorrentes
  SELECT ativo INTO v_medico_ativo FROM medico WHERE id_medico = p_id_medico FOR UPDATE;
  IF v_medico_ativo IS NULL OR v_medico_ativo = 0 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Médico inexistente ou inativo.';
  END IF;

  SELECT COUNT(*) INTO v_vinculos
    FROM medico_especialidade
   WHERE id_medico = p_id_medico AND id_especialidade = p_id_especialidade;
  IF v_vinculos = 0 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'O médico não atende nesta especialidade.';
  END IF;

  SELECT valor_consulta_base INTO v_valor_base
    FROM especialidade
   WHERE id_especialidade = p_id_especialidade AND ativa = 1;
  IF v_valor_base IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Especialidade inexistente ou inativa.';
  END IF;

  -- RN-08: retorno em até 30 dias não é cobrado
  SELECT COUNT(*) INTO v_retornos
    FROM consulta c
   WHERE c.id_paciente      = p_id_paciente
     AND c.id_medico        = p_id_medico
     AND c.id_especialidade = p_id_especialidade
     AND c.status           = 'REALIZADA'
     AND c.data_hora_inicio >= p_inicio - INTERVAL 30 DAY
     AND c.data_hora_inicio <  p_inicio;

  IF v_retornos > 0 THEN
    SET v_tipo = 'RETORNO', v_valor = 0.00;
  ELSE
    SET v_tipo = 'PRIMEIRA', v_valor = v_valor_base;
  END IF;

  INSERT INTO consulta (id_paciente, id_medico, id_especialidade, id_sala,
                        data_hora_inicio, data_hora_fim, status, tipo, valor_consulta)
  VALUES (p_id_paciente, p_id_medico, p_id_especialidade, p_id_sala,
          p_inicio, p_inicio + INTERVAL p_duracao_min MINUTE, 'AGENDADA', v_tipo, v_valor);

  SET p_id_consulta = LAST_INSERT_ID();
  COMMIT;
END$$

-- ----------------------------------------------------------------------
-- sp_confirmar_consulta (RN-07): AGENDADA -> CONFIRMADA.
-- ---------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_confirmar_consulta$$
CREATE PROCEDURE sp_confirmar_consulta(IN p_id_consulta BIGINT UNSIGNED)
BEGIN
  UPDATE consulta
     SET status = 'CONFIRMADA'
   WHERE id_consulta = p_id_consulta
     AND status = 'AGENDADA';

  IF ROW_COUNT() = 0 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Consulta inexistente ou não está no status AGENDADA.';
  END IF;
END$$

-- ----------------------------------------------------------------------
-- sp_cancelar_consulta (RN-07, RN-09, RN-16)  *** TRANSAÇÃO ATÔMICA 1 ***
-- Altera 2 tabelas na mesma transação (+ auditoria via trigger):
--   1) consulta: status = CANCELADA + motivo;
--   2) consulta_procedimento: remove os procedimentos PREVISTOS (a consulta
--      não aconteceu, então não devem aparecer em previsão de faturamento).
-- Só cancela AGENDADA/CONFIRMADA. Qualquer erro => ROLLBACK de tudo.
-- ---------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_cancelar_consulta$$
CREATE PROCEDURE sp_cancelar_consulta(
  IN p_id_consulta BIGINT UNSIGNED,
  IN p_motivo      VARCHAR(255)
)
BEGIN
  DECLARE v_status VARCHAR(20) DEFAULT NULL;

  DECLARE EXIT HANDLER FOR SQLEXCEPTION
  BEGIN
    ROLLBACK;
    RESIGNAL;
  END;

  IF p_motivo IS NULL OR CHAR_LENGTH(TRIM(p_motivo)) < 5 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Informe o motivo do cancelamento (mínimo 5 caracteres).';
  END IF;

  START TRANSACTION;

  SELECT status INTO v_status FROM consulta WHERE id_consulta = p_id_consulta FOR UPDATE;

  IF v_status IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Consulta inexistente.';
  END IF;
  IF v_status NOT IN ('AGENDADA', 'CONFIRMADA') THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Só é possível cancelar consultas AGENDADA ou CONFIRMADA.';
  END IF;

  UPDATE consulta
     SET status = 'CANCELADA', motivo_cancelamento = TRIM(p_motivo)
   WHERE id_consulta = p_id_consulta;

  DELETE FROM consulta_procedimento WHERE id_consulta = p_id_consulta;

  COMMIT;
END$$

-- ---------------------------------------------------------------------
-- sp_adicionar_procedimento (RN-10)
-- Inclui um procedimento na consulta CONGELANDO o preço atual (snapshot).
-- Se o procedimento ja existe na consulta, soma a quantidade.
-- O trigger trg_cp_bi bloqueia consultas que não estejam AGENDADA/CONFIRMADA.
-- -----------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_adicionar_procedimento$$
CREATE PROCEDURE sp_adicionar_procedimento(
  IN p_id_consulta     BIGINT UNSIGNED,
  IN p_id_procedimento INT UNSIGNED,
  IN p_quantidade      INT
)
BEGIN
  DECLARE v_valor DECIMAL(10,2) DEFAULT NULL;

  IF p_quantidade IS NULL OR p_quantidade < 1 OR p_quantidade > 100 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Quantidade deve estar entre 1 e 100.';
  END IF;

  SELECT valor_base INTO v_valor
    FROM procedimento
   WHERE id_procedimento = p_id_procedimento AND ativo = 1;
  IF v_valor IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Procedimento inexistente ou inativo.';
  END IF;

  INSERT INTO consulta_procedimento (id_consulta, id_procedimento, quantidade, valor_unitario)
  VALUES (p_id_consulta, p_id_procedimento, p_quantidade, v_valor)
  ON DUPLICATE KEY UPDATE quantidade = quantidade + VALUES(quantidade);
END$$

-- ---------------------------------------------------------------------
-- sp_registrar_atendimento (RN-11, RN-12, RN-16)  *** TRANSAÇÃO AToMICA 2 ***
-- fecha o atendimento alterando 3 tabelas de uma vez:
--   1) prontuario: grava o registro clínico;
--   2) consulta: status -> REALIZADA (trigger grava a auditoria);
--   3) pagamento: gera as cobranças (parte do paciente PENDENTE e parte do
--      convênio PENDENTE). As duas partes somam exatamente o total.
-- Regras: consulta AGENDADA/CONFIRMADA e já iniciada (não se registra
-- atendimento antes da hora). Erro em qualquer passo => ROLLBACK total
-- (nunca fica prontuário sem cobrança, nem cobrança sem prontuário).
-- ----------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_registrar_atendimento$$
CREATE PROCEDURE sp_registrar_atendimento(
  IN p_id_consulta BIGINT UNSIGNED,
  IN p_queixa      VARCHAR(500),
  IN p_diagnostico VARCHAR(1000),
  IN p_cid10       VARCHAR(8),
  IN p_conduta     TEXT
)
BEGIN
  DECLARE v_status   VARCHAR(20) DEFAULT NULL;
  DECLARE v_inicio   DATETIME;
  DECLARE v_total    DECIMAL(12,2);
  DECLARE v_paciente DECIMAL(12,2);
  DECLARE v_convenio DECIMAL(12,2);

  DECLARE EXIT HANDLER FOR SQLEXCEPTION
  BEGIN
    ROLLBACK;
    RESIGNAL;
  END;

  START TRANSACTION;

  SELECT status, data_hora_inicio INTO v_status, v_inicio
    FROM consulta
   WHERE id_consulta = p_id_consulta
   FOR UPDATE;

  IF v_status IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Consulta inexistente.';
  END IF;
  IF v_status NOT IN ('AGENDADA', 'CONFIRMADA') THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A consulta não está apta para registro de atendimento.';
  END IF;
  IF v_inicio > NOW() THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Não é possível registrar atendimento antes do horário da consulta.';
  END IF;

  -- 1) prontuário (CHECK valida o formato do CID-10)
  INSERT INTO prontuario (id_consulta, queixa_principal, diagnostico, cid10, conduta)
  VALUES (p_id_consulta, p_queixa, p_diagnostico, p_cid10, p_conduta);

  -- 2) consulta realizada
  UPDATE consulta SET status = 'REALIZADA' WHERE id_consulta = p_id_consulta;

  -- 3) cobranças (paciente + convênio) - o trigger trg_pagamento_bi confere o teto
  SET v_total    = fn_total_consulta(p_id_consulta);
  SET v_paciente = fn_valor_paciente(p_id_consulta);
  SET v_convenio = v_total - v_paciente;

  IF v_paciente > 0 THEN
    INSERT INTO pagamento (id_consulta, forma, valor, status)
    VALUES (p_id_consulta, NULL, v_paciente, 'PENDENTE');       -- forma definida na baixa
  END IF;
  IF v_convenio > 0 THEN
    INSERT INTO pagamento (id_consulta, forma, valor, status)
    VALUES (p_id_consulta, 'CONVENIO', v_convenio, 'PENDENTE');
  END IF;

  COMMIT;
END$$

-- ----------------------------------------------------------------------
-- sp_baixar_pagamento (RN-13): marca uma cobrança PENDENTE como PAGA.
-- O trigger trg_pagamento_bu preenche data_pagamento automaticamente.
-- ---------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_baixar_pagamento$$
CREATE PROCEDURE sp_baixar_pagamento(
  IN p_id_pagamento BIGINT UNSIGNED,
  IN p_forma        VARCHAR(20)
)
BEGIN
  IF p_forma IS NULL OR p_forma NOT IN ('DINHEIRO','PIX','CARTAO_CREDITO','CARTAO_DEBITO','CONVENIO') THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Forma de pagamento inválida.';
  END IF;

  UPDATE pagamento
     SET status = 'PAGO', forma = p_forma
   WHERE id_pagamento = p_id_pagamento
     AND status = 'PENDENTE';

  IF ROW_COUNT() = 0 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Pagamento inexistente ou não está PENDENTE.';
  END IF;
END$$

-- ---------------------------------------------------------------------
-- sp_prescrever_medicamento (RN-14)
-- As regras (consulta REALIZADA, medicamento ativo, controlado => CID-10)
-- ficam no trigger trg_prescricao_bi, valendo para QUALQUER caminho de INSERT.
-- ---------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_prescrever_medicamento$$
CREATE PROCEDURE sp_prescrever_medicamento(
  IN p_id_consulta    BIGINT UNSIGNED,
  IN p_id_medicamento INT UNSIGNED,
  IN p_posologia      VARCHAR(255),
  IN p_duracao_dias   INT,
  IN p_caixas         INT
)
BEGIN
  INSERT INTO prescricao (id_consulta, id_medicamento, posologia, duracao_dias, quantidade_caixas)
  VALUES (p_id_consulta, p_id_medicamento, p_posologia, p_duracao_dias, p_caixas);
END$$

-- ---------------------------------------------------------------------
-- sp_historico_paciente: devolve um RESULT SET para o backend.
-- Python: cur.callproc('sp_historico_paciente', [id]);
--         for rs in cur.stored_results(): linhas = rs.fetchall()
-- Funções aplicadas só nas poucas linhas do paciente (custo desprezível).
-- ----------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_historico_paciente$$
CREATE PROCEDURE sp_historico_paciente(IN p_id_paciente INT UNSIGNED)
BEGIN
  SELECT c.id_consulta,
         c.data_hora_inicio,
         c.status,
         c.tipo,
         m.nome  AS medico,
         e.nome  AS especialidade,
         fn_total_consulta(c.id_consulta)  AS valor_total,
         fn_valor_paciente(c.id_consulta)  AS valor_paciente,
         fn_valor_convenio(c.id_consulta)  AS valor_convenio
    FROM consulta c
    JOIN medico        m ON m.id_medico        = c.id_medico
    JOIN especialidade e ON e.id_especialidade = c.id_especialidade
   WHERE c.id_paciente = p_id_paciente
   ORDER BY c.data_hora_inicio DESC;
END$$

-- ----------------------------------------------------------------------
-- sp_faturamento_periodo: relatório gerencial (RESULT SET) com participação
-- percentual de cada especialidade (função de janela sobre o agregado).
-- Intervalo semiaberto [inicio, fim+1 dia) para usar índice por data.
-- ---------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_faturamento_periodo$$
CREATE PROCEDURE sp_faturamento_periodo(IN p_inicio DATE, IN p_fim DATE)
BEGIN
  IF p_inicio IS NULL OR p_fim IS NULL OR p_fim < p_inicio THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Período inválido: informe início e fim (fim >= início).';
  END IF;

  WITH proc AS (
    SELECT id_consulta, SUM(quantidade * valor_unitario) AS total_proc
      FROM consulta_procedimento
     GROUP BY id_consulta
  )
  SELECT e.nome AS especialidade,
         COUNT(*) AS qtd_consultas,
         SUM(c.valor_consulta + COALESCE(proc.total_proc, 0)) AS receita_total,
         ROUND(100 * SUM(c.valor_consulta + COALESCE(proc.total_proc, 0))
               / SUM(SUM(c.valor_consulta + COALESCE(proc.total_proc, 0))) OVER (), 2) AS pct_do_total
    FROM consulta c
    JOIN especialidade e ON e.id_especialidade = c.id_especialidade
    LEFT JOIN proc       ON proc.id_consulta   = c.id_consulta
   WHERE c.status = 'REALIZADA'
     AND c.data_hora_inicio >= p_inicio
     AND c.data_hora_inicio <  DATE_ADD(p_fim, INTERVAL 1 DAY)
   GROUP BY e.id_especialidade, e.nome
   ORDER BY receita_total DESC;
END$$

DELIMITER ;
