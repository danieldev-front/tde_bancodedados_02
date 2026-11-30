
SET NAMES utf8mb4;

DROP DATABASE IF EXISTS clinica_db;
CREATE DATABASE clinica_db
  CHARACTER SET utf8mb4
  COLLATE utf8mb4_0900_ai_ci;
USE clinica_db;

-- ---------------------------------------------------------------------
-- ESPECIALIDADE
-- ---------------------------------------------------------------------
CREATE TABLE especialidade (
  id_especialidade     INT UNSIGNED  NOT NULL AUTO_INCREMENT,
  nome                 VARCHAR(80)   NOT NULL,
  descricao            VARCHAR(255)  NULL,
  valor_consulta_base  DECIMAL(10,2) NOT NULL DEFAULT 0.00,  -- preço de tabela da consulta
  ativa                TINYINT(1)    NOT NULL DEFAULT 1,
  PRIMARY KEY (id_especialidade),
  UNIQUE KEY uq_especialidade_nome (nome),
  CONSTRAINT chk_especialidade_valor CHECK (valor_consulta_base >= 0)
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- MEDICO
-- ---------------------------------------------------------------------
CREATE TABLE medico (
  id_medico      INT UNSIGNED NOT NULL AUTO_INCREMENT,
  nome           VARCHAR(120) NOT NULL,
  crm            VARCHAR(10)  NOT NULL,
  uf_crm         CHAR(2)      NOT NULL,
  email          VARCHAR(120) NOT NULL,
  telefone       VARCHAR(20)  NULL,
  data_admissao  DATE         NOT NULL,
  ativo          TINYINT(1)   NOT NULL DEFAULT 1,
  PRIMARY KEY (id_medico),
  UNIQUE KEY uq_medico_crm (crm, uf_crm),   -- o CRM só é único dentro da UF
  UNIQUE KEY uq_medico_email (email),
  CONSTRAINT chk_medico_crm   CHECK (crm REGEXP '^[0-9]{4,10}$'),
  CONSTRAINT chk_medico_email CHECK (email LIKE '%_@_%._%')
) ENGINE=InnoDB;

-- -----------------------------------------------------------------------
-- MEDICO_ESPECIALIDADE  (N:N com atributos proprios)
-- CASCADE no médico: se o médico é removido, seus vínculos vão junto.
-- (Médico com consultas nunca é removido: a FK composta de consulta bloqueia.)
-- ---------------------------------------------------------------------
CREATE TABLE medico_especialidade (
  id_medico         INT UNSIGNED NOT NULL,
  id_especialidade  INT UNSIGNED NOT NULL,
  rqe               VARCHAR(20)  NULL,          -- Registro de Qualificação de Especialistap
  data_titulacao    DATE         NOT NULL,
  principal         TINYINT(1)   NOT NULL DEFAULT 0,
  PRIMARY KEY (id_medico, id_especialidade),
  CONSTRAINT fk_me_medico
    FOREIGN KEY (id_medico) REFERENCES medico (id_medico)
    ON DELETE CASCADE ON UPDATE RESTRICT,
  CONSTRAINT fk_me_especialidade
    FOREIGN KEY (id_especialidade) REFERENCES especialidade (id_especialidade)
    ON DELETE RESTRICT ON UPDATE RESTRICT
) ENGINE=InnoDB;

-- -----------------------------------------------------------------------
-- CONVENIO
-- ----------------------------------------------------------------------
CREATE TABLE convenio (
  id_convenio           INT UNSIGNED NOT NULL AUTO_INCREMENT,
  nome                  VARCHAR(100) NOT NULL,
  cnpj                  CHAR(14)     NOT NULL,
  percentual_cobertura  DECIMAL(5,2) NOT NULL,   -- % do valor total pago pelo convênio
  ativo                 TINYINT(1)   NOT NULL DEFAULT 1,
  PRIMARY KEY (id_convenio),
  UNIQUE KEY uq_convenio_nome (nome),
  UNIQUE KEY uq_convenio_cnpj (cnpj),
  CONSTRAINT chk_convenio_cobertura CHECK (percentual_cobertura BETWEEN 0 AND 100),
  CONSTRAINT chk_convenio_cnpj      CHECK (cnpj REGEXP '^[0-9]{14}$')
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- PACIENTE
-- ON DELETE RESTRICT no convênio: convenio nunca é apagado, apenas inativado
-- (assim a regra convênio <-> carteirinha não é quebrada por ação em cascata).
-- Obs.: data de nascimento futura não pode ser validada por CHECK no MySQL
-- (CURDATE() não é permitido em CHECK) -> validada por trigger (RN-01).
-- ----------------------------------------------------------------------
CREATE TABLE paciente (
  id_paciente         INT UNSIGNED NOT NULL AUTO_INCREMENT,
  nome                VARCHAR(120) NOT NULL,
  cpf                 CHAR(11)     NOT NULL,
  data_nascimento     DATE         NOT NULL,
  sexo                ENUM('F','M','O') NOT NULL,
  email               VARCHAR(120) NULL,
  telefone            VARCHAR(20)  NULL,
  id_convenio         INT UNSIGNED NULL,          -- NULL = paciente particular
  numero_carteirinha  VARCHAR(30)  NULL,
  data_cadastro       DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  ativo               TINYINT(1)   NOT NULL DEFAULT 1,
  PRIMARY KEY (id_paciente),
  UNIQUE KEY uq_paciente_cpf (cpf),
  UNIQUE KEY uq_paciente_email (email),
  CONSTRAINT fk_paciente_convenio
    FOREIGN KEY (id_convenio) REFERENCES convenio (id_convenio)
    ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT chk_paciente_cpf CHECK (cpf REGEXP '^[0-9]{11}$'),
  -- RN-02: convenio e carteirinha andam sempre juntos
  CONSTRAINT chk_paciente_convenio_carteirinha CHECK (
       (id_convenio IS NULL AND numero_carteirinha IS NULL)
    OR (id_convenio IS NOT NULL AND numero_carteirinha IS NOT NULL)
  )
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- SALA
-- ---------------------------------------------------------------------
CREATE TABLE sala (
  id_sala    INT UNSIGNED NOT NULL AUTO_INCREMENT,
  numero     VARCHAR(10)  NOT NULL,
  andar      TINYINT      NOT NULL DEFAULT 1,
  descricao  VARCHAR(100) NULL,
  ativa      TINYINT(1)   NOT NULL DEFAULT 1,
  PRIMARY KEY (id_sala),
  UNIQUE KEY uq_sala_numero (numero)
) ENGINE=InnoDB;

-- ----------------------------------------------------------------------
-- PROCEDIMENTO (catalogo)
-- ---------------------------------------------------------------------
CREATE TABLE procedimento (
  id_procedimento  INT UNSIGNED  NOT NULL AUTO_INCREMENT,
  codigo           VARCHAR(20)   NOT NULL,
  nome             VARCHAR(120)  NOT NULL,
  valor_base       DECIMAL(10,2) NOT NULL,
  duracao_min      SMALLINT UNSIGNED NOT NULL DEFAULT 15,
  ativo            TINYINT(1)    NOT NULL DEFAULT 1,
  PRIMARY KEY (id_procedimento),
  UNIQUE KEY uq_procedimento_codigo (codigo),
  CONSTRAINT chk_procedimento_valor   CHECK (valor_base > 0),
  CONSTRAINT chk_procedimento_duracao CHECK (duracao_min BETWEEN 1 AND 480)
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- MEDICAMENTO (catalogo)
-- ---------------------------------------------------------------------
CREATE TABLE medicamento (
  id_medicamento  INT UNSIGNED NOT NULL AUTO_INCREMENT,
  nome_comercial  VARCHAR(100) NOT NULL,
  principio_ativo VARCHAR(100) NOT NULL,
  apresentacao    VARCHAR(60)  NOT NULL,
  controlado      TINYINT(1)   NOT NULL DEFAULT 0,  -- exige CID-10 no prontuário (RN-14)
  ativo           TINYINT(1)   NOT NULL DEFAULT 1,
  PRIMARY KEY (id_medicamento),
  UNIQUE KEY uq_medicamento_nome_apres (nome_comercial, apresentacao)
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- CONSULTA
-- FK composta (id_medico, id_especialidade) -> medico_especialidade garante
-- que o médico SÓ atende pelas especialidades em que é titulado.
-- Todas as FKs são RESTRICT: histórico clínico/financeiro não se apaga em cascata.
-- ---------------------------------------------------------------------
CREATE TABLE consulta (
  id_consulta          BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  id_paciente          INT UNSIGNED NOT NULL,
  id_medico            INT UNSIGNED NOT NULL,
  id_especialidade     INT UNSIGNED NOT NULL,
  id_sala              INT UNSIGNED NOT NULL,
  data_hora_inicio     DATETIME     NOT NULL,
  data_hora_fim        DATETIME     NOT NULL,
  status               ENUM('AGENDADA','CONFIRMADA','REALIZADA','CANCELADA','FALTOU')
                       NOT NULL DEFAULT 'AGENDADA',
  tipo                 ENUM('PRIMEIRA','RETORNO') NOT NULL DEFAULT 'PRIMEIRA',
  valor_consulta       DECIMAL(10,2) NOT NULL,       -- snapshot do preço (desnormalização intencional)
  motivo_cancelamento  VARCHAR(255) NULL,
  observacoes          VARCHAR(500) NULL,
  criado_em            DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  atualizado_em        DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (id_consulta),
  CONSTRAINT fk_consulta_paciente
    FOREIGN KEY (id_paciente) REFERENCES paciente (id_paciente)
    ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT fk_consulta_medico_especialidade
    FOREIGN KEY (id_medico, id_especialidade)
    REFERENCES medico_especialidade (id_medico, id_especialidade)
    ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT fk_consulta_sala
    FOREIGN KEY (id_sala) REFERENCES sala (id_sala)
    ON DELETE RESTRICT ON UPDATE RESTRICT,
  -- período coerente: fim > inicio e duração máxima de 8h
  -- (o limite de 8h também permite otimizar a busca de conflitos de agenda)
  CONSTRAINT chk_consulta_periodo
    CHECK (data_hora_fim > data_hora_inicio AND data_hora_fim <= data_hora_inicio + INTERVAL 8 HOUR),
  CONSTRAINT chk_consulta_valor CHECK (valor_consulta >= 0),
  -- RN-09: cancelamento exige motivo
  CONSTRAINT chk_consulta_motivo CHECK (status <> 'CANCELADA' OR motivo_cancelamento IS NOT NULL)
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- CONSULTA_PROCEDIMENTO (N:N com atributos: quantidade e preço cobrado)
-- CASCADE: os itens pertencem à consulta (não existem sem ela).
-- ---------------------------------------------------------------------
CREATE TABLE consulta_procedimento (
  id_consulta      BIGINT UNSIGNED NOT NULL,
  id_procedimento  INT UNSIGNED    NOT NULL,
  quantidade       SMALLINT UNSIGNED NOT NULL DEFAULT 1,
  valor_unitario   DECIMAL(10,2)   NOT NULL,       -- snapshot do preço (RN-10)
  PRIMARY KEY (id_consulta, id_procedimento),
  CONSTRAINT fk_cp_consulta
    FOREIGN KEY (id_consulta) REFERENCES consulta (id_consulta)
    ON DELETE CASCADE ON UPDATE RESTRICT,
  CONSTRAINT fk_cp_procedimento
    FOREIGN KEY (id_procedimento) REFERENCES procedimento (id_procedimento)
    ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT chk_cp_quantidade CHECK (quantidade BETWEEN 1 AND 100),
  CONSTRAINT chk_cp_valor      CHECK (valor_unitario > 0)
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- PRONTUARIO (1:1 com consulta). RESTRICT: documento clinico nao se apaga (RN-15).
-- -----------------------------------------------------------------------
CREATE TABLE prontuario (
  id_consulta       BIGINT UNSIGNED NOT NULL,
  queixa_principal  VARCHAR(500)  NOT NULL,
  diagnostico       VARCHAR(1000) NOT NULL,
  cid10             VARCHAR(8)    NULL,
  conduta           TEXT          NULL,
  registrado_em     DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id_consulta),
  CONSTRAINT fk_prontuario_consulta
    FOREIGN KEY (id_consulta) REFERENCES consulta (id_consulta)
    ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT chk_prontuario_cid10 CHECK (cid10 REGEXP '^[A-Z][0-9]{2}([.][0-9A-Z]{1,4})?$')
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- PRESCRICAO (N:N consulta x medicamento, com posologia)
-- ---------------------------------------------------------------------
CREATE TABLE prescricao (
  id_consulta        BIGINT UNSIGNED NOT NULL,
  id_medicamento     INT UNSIGNED    NOT NULL,
  posologia          VARCHAR(255)    NOT NULL,
  duracao_dias       SMALLINT UNSIGNED NOT NULL,
  quantidade_caixas  TINYINT UNSIGNED  NOT NULL DEFAULT 1,
  PRIMARY KEY (id_consulta, id_medicamento),
  CONSTRAINT fk_prescricao_consulta
    FOREIGN KEY (id_consulta) REFERENCES consulta (id_consulta)
    ON DELETE CASCADE ON UPDATE RESTRICT,
  CONSTRAINT fk_prescricao_medicamento
    FOREIGN KEY (id_medicamento) REFERENCES medicamento (id_medicamento)
    ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT chk_prescricao_dias   CHECK (duracao_dias BETWEEN 1 AND 365),
  CONSTRAINT chk_prescricao_caixas CHECK (quantidade_caixas BETWEEN 1 AND 10)
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- PAGAMENTO. Uma consulta pode ter 2 cobranças: parte do paciente e parte do convênio.
-- forma é NULL enquanto a cobrança do paciente está PENDENTE (ainda não escolheu como pagar).
-- ----------------------------------------------------------------------
CREATE TABLE pagamento (
  id_pagamento    BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  id_consulta     BIGINT UNSIGNED NOT NULL,
  forma           ENUM('DINHEIRO','PIX','CARTAO_CREDITO','CARTAO_DEBITO','CONVENIO') NULL,
  valor           DECIMAL(10,2)   NOT NULL,
  status          ENUM('PENDENTE','PAGO','ESTORNADO','CANCELADO') NOT NULL DEFAULT 'PENDENTE',
  data_pagamento  DATETIME        NULL,
  criado_em       DATETIME        NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id_pagamento),
  CONSTRAINT fk_pagamento_consulta
    FOREIGN KEY (id_consulta) REFERENCES consulta (id_consulta)
    ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT chk_pagamento_valor CHECK (valor > 0),
  -- RN-13: pagamento efetivado exige forma e data
  CONSTRAINT chk_pagamento_pago CHECK (status <> 'PAGO' OR (data_pagamento IS NOT NULL AND forma IS NOT NULL))
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- AUDITORIA_CONSULTA (preenchida por triggers - RN-16). Sem FK de propósito.
-- ---------------------------------------------------------------------
CREATE TABLE auditoria_consulta (
  id_auditoria     BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  id_consulta      BIGINT UNSIGNED NOT NULL,
  status_anterior  ENUM('AGENDADA','CONFIRMADA','REALIZADA','CANCELADA','FALTOU') NULL,
  status_novo      ENUM('AGENDADA','CONFIRMADA','REALIZADA','CANCELADA','FALTOU') NOT NULL,
  usuario_db       VARCHAR(100) NOT NULL,
  data_evento      DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  PRIMARY KEY (id_auditoria)
) ENGINE=InnoDB;
