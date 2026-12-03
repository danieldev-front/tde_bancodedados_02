
SET NAMES utf8mb4;
USE clinica_db;

-- ---------------------------------------------------------------------
-- Contas
-- ---------------------------------------------------------------------
CREATE USER IF NOT EXISTS 'clinica_admin'@'localhost' IDENTIFIED BY 'Admin#Clinica2026!';
GRANT ALL PRIVILEGES ON clinica_db.* TO 'clinica_admin'@'localhost';

CREATE USER IF NOT EXISTS 'clinica_app'@'localhost' IDENTIFIED BY 'App#Clinica2026!';

-- ---------------------------------------------------------------------
-- Role da aplicação
-- ---------------------------------------------------------------------
CREATE ROLE IF NOT EXISTS 'role_clinica_app';

-- Leitura: views (principal forma de consulta do backend)
GRANT SELECT ON clinica_db.vw_consulta_detalhe        TO 'role_clinica_app';
GRANT SELECT ON clinica_db.vw_agenda_futura           TO 'role_clinica_app';
GRANT SELECT ON clinica_db.vw_faturamento_mensal      TO 'role_clinica_app';
GRANT SELECT ON clinica_db.vw_paciente_resumo         TO 'role_clinica_app';
GRANT SELECT ON clinica_db.vw_pendencias_financeiras  TO 'role_clinica_app';

-- Leitura: tabelas de cadastro/apoio (listas, combos, telas de CRUD)
GRANT SELECT ON clinica_db.especialidade         TO 'role_clinica_app';
GRANT SELECT ON clinica_db.medico                TO 'role_clinica_app';
GRANT SELECT ON clinica_db.medico_especialidade  TO 'role_clinica_app';
GRANT SELECT ON clinica_db.paciente              TO 'role_clinica_app';
GRANT SELECT ON clinica_db.convenio              TO 'role_clinica_app';
GRANT SELECT ON clinica_db.sala                  TO 'role_clinica_app';
GRANT SELECT ON clinica_db.procedimento          TO 'role_clinica_app';
GRANT SELECT ON clinica_db.medicamento           TO 'role_clinica_app';

-- Escrita direta: SOMENTE nas entidades do CRUD (as constraints e triggers protegem os dados)
GRANT INSERT, UPDATE, DELETE ON clinica_db.paciente              TO 'role_clinica_app';
GRANT INSERT, UPDATE, DELETE ON clinica_db.medico                TO 'role_clinica_app';
GRANT INSERT, UPDATE, DELETE ON clinica_db.medico_especialidade  TO 'role_clinica_app';
GRANT INSERT, UPDATE, DELETE ON clinica_db.especialidade         TO 'role_clinica_app';

-- Execução: apenas rotinas de negócio (sp_validar_conflito_agenda é interna: sem GRANT)
GRANT EXECUTE ON PROCEDURE clinica_db.sp_agendar_consulta        TO 'role_clinica_app';
GRANT EXECUTE ON PROCEDURE clinica_db.sp_confirmar_consulta      TO 'role_clinica_app';
GRANT EXECUTE ON PROCEDURE clinica_db.sp_cancelar_consulta       TO 'role_clinica_app';
GRANT EXECUTE ON PROCEDURE clinica_db.sp_adicionar_procedimento  TO 'role_clinica_app';
GRANT EXECUTE ON PROCEDURE clinica_db.sp_registrar_atendimento   TO 'role_clinica_app';
GRANT EXECUTE ON PROCEDURE clinica_db.sp_baixar_pagamento        TO 'role_clinica_app';
GRANT EXECUTE ON PROCEDURE clinica_db.sp_prescrever_medicamento  TO 'role_clinica_app';
GRANT EXECUTE ON PROCEDURE clinica_db.sp_historico_paciente      TO 'role_clinica_app';
GRANT EXECUTE ON PROCEDURE clinica_db.sp_faturamento_periodo     TO 'role_clinica_app';
GRANT EXECUTE ON FUNCTION  clinica_db.fn_idade                   TO 'role_clinica_app';
GRANT EXECUTE ON FUNCTION  clinica_db.fn_faixa_etaria            TO 'role_clinica_app';
GRANT EXECUTE ON FUNCTION  clinica_db.fn_total_consulta          TO 'role_clinica_app';
GRANT EXECUTE ON FUNCTION  clinica_db.fn_valor_paciente          TO 'role_clinica_app';
GRANT EXECUTE ON FUNCTION  clinica_db.fn_valor_convenio          TO 'role_clinica_app';

-- ---------------------------------------------------------------------
-- Vincula a role à conta e a ATIVA por padrão no login
-- (sem SET DEFAULT ROLE a conta conectaria sem nenhum privilégio)
-- ---------------------------------------------------------------------
GRANT 'role_clinica_app' TO 'clinica_app'@'localhost';
SET DEFAULT ROLE 'role_clinica_app' TO 'clinica_app'@'localhost';

FLUSH PRIVILEGES;

-- Verificação (rode como root):
--   SHOW GRANTS FOR 'clinica_app'@'localhost' USING 'role_clinica_app';
-- Teste de menor privilégio (conectado como clinica_app, deve dar ERROR 1142):
--   DELETE FROM clinica_db.consulta WHERE id_consulta = 1;
--   INSERT INTO clinica_db.pagamento (id_consulta, valor) VALUES (1, 10);
