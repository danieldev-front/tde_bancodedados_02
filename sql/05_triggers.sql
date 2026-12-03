
SET NAMES utf8mb4;
USE clinica_db;

DELIMITER $$

-- ###################################################################
--  PACIENTE
-- #####################################################################

-- RN-01: data de nascimento não pode estar no futuro (CHECK não aceita CURDATE()).
-- Também normaliza nome (TRIM) e e-mail (minúsculas).
DROP TRIGGER IF EXISTS trg_paciente_bi$$
CREATE TRIGGER trg_paciente_bi BEFORE INSERT ON paciente
FOR EACH ROW
BEGIN
  IF NEW.data_nascimento > CURDATE() THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Data de nascimento não pode ser futura.';
  END IF;
  SET NEW.nome  = TRIM(NEW.nome);
  SET NEW.email = LOWER(TRIM(NEW.email));
END$$

-- RN-01 + RN-03: mesma validação de data; paciente com consultas AGENDADAS/
-- CONFIRMADAS nao pode ser inativado (primeiro cancele ou conclua as consultas).
DROP TRIGGER IF EXISTS trg_paciente_bu$$
CREATE TRIGGER trg_paciente_bu BEFORE UPDATE ON paciente
FOR EACH ROW
BEGIN
  DECLARE v_pendentes INT DEFAULT 0;

  IF NEW.data_nascimento > CURDATE() THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Data de nascimento não pode ser futura.';
  END IF;

  IF OLD.ativo = 1 AND NEW.ativo = 0 THEN
    SELECT COUNT(*) INTO v_pendentes
      FROM consulta c
     WHERE c.id_paciente = NEW.id_paciente
       AND c.status IN ('AGENDADA', 'CONFIRMADA');
    IF v_pendentes > 0 THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Paciente possui consultas pendentes e não pode ser inativado.';
    END IF;
  END IF;

  SET NEW.nome  = TRIM(NEW.nome);
  SET NEW.email = LOWER(TRIM(NEW.email));
END$$

-- #################################################################=
--  MEDICO
-- #####################################################################

-- RN-03: médico com consultas futuras não pode ser inativado.
DROP TRIGGER IF EXISTS trg_medico_bu$$
CREATE TRIGGER trg_medico_bu BEFORE UPDATE ON medico
FOR EACH ROW
BEGIN
  DECLARE v_pendentes INT DEFAULT 0;

  IF OLD.ativo = 1 AND NEW.ativo = 0 THEN
    SELECT COUNT(*) INTO v_pendentes
      FROM consulta c
     WHERE c.id_medico = NEW.id_medico
       AND c.status IN ('AGENDADA', 'CONFIRMADA');
    IF v_pendentes > 0 THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Médico possui consultas pendentes e não pode ser inativado.';
    END IF;
  END IF;
END$$

-- #####################################################################
--  CONSULTA
-- ####################################################################

-- RN-04, RN-05, RN-06: validações de uma NOVA consulta.
DROP TRIGGER IF EXISTS trg_consulta_bi$$
CREATE TRIGGER trg_consulta_bi BEFORE INSERT ON consulta
FOR EACH ROW
BEGIN
  DECLARE v_pac_ativo TINYINT DEFAULT NULL;
  DECLARE v_med_ativo TINYINT DEFAULT NULL;
  DECLARE v_sala_ativa TINYINT DEFAULT NULL;

  -- RN-04: não se agenda no passado
  IF NEW.status IN ('AGENDADA', 'CONFIRMADA') AND NEW.data_hora_inicio < NOW() THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Não é possível agendar consulta no passado.';
  END IF;

  -- RN-05: paciente, medico e sala precisam estar ativos
  SELECT ativo INTO v_pac_ativo  FROM paciente WHERE id_paciente = NEW.id_paciente;
  SELECT ativo INTO v_med_ativo  FROM medico   WHERE id_medico   = NEW.id_medico;
  SELECT ativa INTO v_sala_ativa FROM sala     WHERE id_sala     = NEW.id_sala;

  IF v_pac_ativo IS NOT NULL AND v_pac_ativo = 0 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Paciente inativo não pode ser agendado.';
  END IF;
  IF v_med_ativo IS NOT NULL AND v_med_ativo = 0 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Médico inativo não pode receber agendamentos.';
  END IF;
  IF v_sala_ativa IS NOT NULL AND v_sala_ativa = 0 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Sala inativa não pode ser utilizada.';
  END IF;

  -- RN-06: sem sobreposição de horário (médico, sala, paciente)
  IF NEW.status <> 'CANCELADA' THEN
    CALL sp_validar_conflito_agenda(0, NEW.id_medico, NEW.id_sala, NEW.id_paciente,
                                    NEW.data_hora_inicio, NEW.data_hora_fim);
  END IF;
END$$

-- RN-07: maquina de estados + remarcação.
--   AGENDADA  -> CONFIRMADA | CANCELADA | REALIZADA | FALTOU
--   CONFIRMADA-> CANCELADA | REALIZADA | FALTOU
--   REALIZADA / CANCELADA / FALTOU: estados FINAIS, a linha fica imutável.
-- Remarcar (mudar horario/médico/sala/paciente) revalida passado e conflitos.
DROP TRIGGER IF EXISTS trg_consulta_bu$$
CREATE TRIGGER trg_consulta_bu BEFORE UPDATE ON consulta
FOR EACH ROW
BEGIN
  IF OLD.status IN ('REALIZADA', 'CANCELADA', 'FALTOU') THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Consulta encerrada (realizada, cancelada ou falta) não pode ser alterada.';
  END IF;

  IF OLD.status = 'CONFIRMADA' AND NEW.status = 'AGENDADA' THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Consulta confirmada não pode voltar para AGENDADA.';
  END IF;

  IF NEW.status IN ('AGENDADA', 'CONFIRMADA')
     AND NOT (NEW.data_hora_inicio <=> OLD.data_hora_inicio
              AND NEW.data_hora_fim <=> OLD.data_hora_fim
              AND NEW.id_medico     <=> OLD.id_medico
              AND NEW.id_sala       <=> OLD.id_sala
              AND NEW.id_paciente   <=> OLD.id_paciente) THEN
    IF NEW.data_hora_inicio < NOW() THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Não é possível remarcar para o passado.';
    END IF;
    CALL sp_validar_conflito_agenda(OLD.id_consulta, NEW.id_medico, NEW.id_sala, NEW.id_paciente,
                                    NEW.data_hora_inicio, NEW.data_hora_fim);
  END IF;
END$$

-- RN-16: auditoria do status inicial...
DROP TRIGGER IF EXISTS trg_consulta_ai$$
CREATE TRIGGER trg_consulta_ai AFTER INSERT ON consulta
FOR EACH ROW
BEGIN
  INSERT INTO auditoria_consulta (id_consulta, status_anterior, status_novo, usuario_db)
  VALUES (NEW.id_consulta, NULL, NEW.status, CURRENT_USER());
END$$

-- ... e de cada mudança de status (quem mudou, de quê, para que, quando).
DROP TRIGGER IF EXISTS trg_consulta_au$$
CREATE TRIGGER trg_consulta_au AFTER UPDATE ON consulta
FOR EACH ROW
BEGIN
  IF NOT (OLD.status <=> NEW.status) THEN
    INSERT INTO auditoria_consulta (id_consulta, status_anterior, status_novo, usuario_db)
    VALUES (NEW.id_consulta, OLD.status, NEW.status, CURRENT_USER());
  END IF;
END$$

-- RN-15: consulta REALIZzADA é documento clínico/fiscal: não pode ser excluida
DROP TRIGGER IF EXISTS trg_consulta_bd$$
CREATE TRIGGER trg_consulta_bd BEFORE DELETE ON consulta
FOR EACH ROW
BEGIN
  IF OLD.status = 'REALIZADA' THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Consulta realizada não pode ser excluída.';
  END IF;
END$$

-- ###################################################################3#
--  CONSULTA_PROCEDIMENTO
-- ####################################################################

-- RN-10: procedimentos só entram enquanto a consulta ainda não foi fechada.
-- Depois do atendimento o faturamento é calculado e não pode mais mudar.
DROP TRIGGER IF EXISTS trg_cp_bi$$
CREATE TRIGGER trg_cp_bi BEFORE INSERT ON consulta_procedimento
FOR EACH ROW
BEGIN
  DECLARE v_status VARCHAR(20) DEFAULT NULL;

  SELECT status INTO v_status FROM consulta WHERE id_consulta = NEW.id_consulta;
  IF v_status IS NOT NULL AND v_status NOT IN ('AGENDADA', 'CONFIRMADA') THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Procedimentos só podem ser incluídos em consultas AGENDADA ou CONFIRMADA.';
  END IF;
END$$

-- #####################################################################
--  PRONTUARIO
-- #####################################################################

-- RN-15: prontuário nunca é excluído.
DROP TRIGGER IF EXISTS trg_prontuario_bd$$
CREATE TRIGGER trg_prontuario_bd BEFORE DELETE ON prontuario
FOR EACH ROW
BEGIN
  SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Prontuário é documento clínico e não pode ser excluído.';
END$$

-- #####################################################################
--  PRESCRICAO
-- #####################################################################

-- RN-14: prescrição só em consulta REALIZADA, com medicamento ATIVO;
-- medicamento CONTROLADO exige CID-10 registrado no prontuário.
DROP TRIGGER IF EXISTS trg_prescricao_bi$$
CREATE TRIGGER trg_prescricao_bi BEFORE INSERT ON prescricao
FOR EACH ROW
BEGIN
  DECLARE v_status      VARCHAR(20) DEFAULT NULL;
  DECLARE v_ativo       TINYINT DEFAULT NULL;
  DECLARE v_controlado  TINYINT DEFAULT NULL;
  DECLARE v_cid         VARCHAR(8) DEFAULT NULL;

  SELECT status INTO v_status FROM consulta WHERE id_consulta = NEW.id_consulta;
  IF v_status IS NOT NULL AND v_status <> 'REALIZADA' THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Só é possível prescrever em consulta REALIZADA.';
  END IF;

  SELECT ativo, controlado INTO v_ativo, v_controlado
    FROM medicamento WHERE id_medicamento = NEW.id_medicamento;
  IF v_ativo IS NOT NULL AND v_ativo = 0 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Medicamento inativo não pode ser prescrito.';
  END IF;

  IF v_controlado = 1 THEN
    SELECT cid10 INTO v_cid FROM prontuario WHERE id_consulta = NEW.id_consulta;
    IF v_cid IS NULL THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Medicamento controlado exige CID-10 no prontuário da consulta.';
    END IF;
  END IF;
END$$

-- ######################################################################
--  PAGAMENTO
-- #####################################################################

-- RN-12: só se cobra consulta REALIZADA e a soma das cobranças vigentes
-- (PENDENTE + PAGO) nunca ultrapassa o total da consulta.
-- RN-13: ao nascer PAGO, a data é preenchida automaticamente.
DROP TRIGGER IF EXISTS trg_pagamento_bi$$
CREATE TRIGGER trg_pagamento_bi BEFORE INSERT ON pagamento
FOR EACH ROW
BEGIN
  DECLARE v_status VARCHAR(20) DEFAULT NULL;
  DECLARE v_ja_cobrado DECIMAL(12,2) DEFAULT 0;

  SELECT status INTO v_status FROM consulta WHERE id_consulta = NEW.id_consulta;
  IF v_status IS NOT NULL AND v_status <> 'REALIZADA' THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Só é possível cobrar consulta REALIZADA.';
  END IF;

  SELECT COALESCE(SUM(valor), 0) INTO v_ja_cobrado
    FROM pagamento
   WHERE id_consulta = NEW.id_consulta
     AND status IN ('PENDENTE', 'PAGO');

  IF v_ja_cobrado + NEW.valor > fn_total_consulta(NEW.id_consulta) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A soma das cobranças excede o valor total da consulta.';
  END IF;

  IF NEW.status = 'PAGO' AND NEW.data_pagamento IS NULL THEN
    SET NEW.data_pagamento = NOW();
  END IF;
END$$

-- RN-13: ciclo de vida do pagamento.
--   PENDENTE -> PAGO | CANCELADO     PAGO -> ESTORNADO
--   ESTORNADO / CANCELADO: finais.   valor e consulta são imutáveis.
DROP TRIGGER IF EXISTS trg_pagamento_bu$$
CREATE TRIGGER trg_pagamento_bu BEFORE UPDATE ON pagamento
FOR EACH ROW
BEGIN
  IF OLD.status IN ('ESTORNADO', 'CANCELADO') THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Pagamento encerrado (estornado/cancelado) não pode ser alterado.';
  END IF;

  IF NEW.id_consulta <> OLD.id_consulta OR NEW.valor <> OLD.valor THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Valor e consulta de um pagamento são imutáveis.';
  END IF;

  IF OLD.status = 'PAGO' AND NEW.status NOT IN ('PAGO', 'ESTORNADO') THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Pagamento já pago só pode ser ESTORNADO.';
  END IF;

  IF NEW.status = 'PAGO' AND NEW.data_pagamento IS NULL THEN
    SET NEW.data_pagamento = NOW();
  END IF;
END$$

DELIMITER ;
