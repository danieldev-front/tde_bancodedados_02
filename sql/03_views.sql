
SET NAMES utf8mb4;
USE clinica_db;

-- ---------------------------------------------------------------------
-- VIEW 1: vw_consulta_detalhe
-- Visão "completa" de uma consulta (5 tabelas + convênio + total).
-- Uso típico no backend: SELECT * FROM vw_consulta_detalhe WHERE id_consulta = %s
-- O total de procedimentos é uma subconsulta correlacionada pela PK de
-- consulta_procedimento: barata para buscas pontuais.
-- ----------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_consulta_detalhe AS
SELECT c.id_consulta,
       c.data_hora_inicio,
       c.data_hora_fim,
       c.status,
       c.tipo,
       p.id_paciente,
       p.nome            AS paciente_nome,
       cv.nome           AS convenio_nome,
       m.id_medico,
       m.nome            AS medico_nome,
       e.id_especialidade,
       e.nome            AS especialidade,
       s.id_sala,
       s.numero          AS sala,
       c.valor_consulta,
       COALESCE((SELECT SUM(cp.quantidade * cp.valor_unitario)
                 FROM consulta_procedimento cp
                 WHERE cp.id_consulta = c.id_consulta), 0)                        AS total_procedimentos,
       c.valor_consulta + COALESCE((SELECT SUM(cp.quantidade * cp.valor_unitario)
                                    FROM consulta_procedimento cp
                                    WHERE cp.id_consulta = c.id_consulta), 0)     AS valor_total,
       c.motivo_cancelamento
FROM consulta c
JOIN paciente      p  ON p.id_paciente      = c.id_paciente
JOIN medico        m  ON m.id_medico        = c.id_medico
JOIN especialidade e  ON e.id_especialidade = c.id_especialidade
JOIN sala          s  ON s.id_sala          = c.id_sala
LEFT JOIN convenio cv ON cv.id_convenio     = p.id_convenio;

-- -----------------------------------------------------------------------
-- VIEW 2: vw_agenda_futura
-- Agenda das consultas AGENDADAS/CONFIRMADAS a partir de agora.
-- Filtra por (status, data) -> aproveita o indice idx_consulta_status_data (08).
-- ----------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_agenda_futura AS
SELECT c.id_consulta,
       DATE(c.data_hora_inicio)  AS dia,
       TIME(c.data_hora_inicio)  AS hora,
       c.status,
       m.id_medico,
       m.nome                    AS medico,
       e.nome                    AS especialidade,
       p.id_paciente,
       p.nome                    AS paciente,
       p.telefone                AS telefone_paciente,
       s.numero                  AS sala
FROM consulta c
JOIN medico        m ON m.id_medico        = c.id_medico
JOIN especialidade e ON e.id_especialidade = c.id_especialidade
JOIN paciente      p ON p.id_paciente      = c.id_paciente
JOIN sala          s ON s.id_sala          = c.id_sala
WHERE c.status IN ('AGENDADA', 'CONFIRMADA')
  AND c.data_hora_inicio >= NOW();

-- ---------------------------------------------------------------------
-- VIEW 3: vw_faturamento_mensal
-- Receita por mês e especialidade (somente consultas REALIZADAS).
-- Os procedimentos são pré-agregados por consulta ANTES do JOIN, para não
-- multiplicar linhas (evita somar o valor da consulta várias vezes).
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_faturamento_mensal AS
SELECT DATE_FORMAT(c.data_hora_inicio, '%Y-%m')                     AS competencia,
       e.id_especialidade,
       e.nome                                                       AS especialidade,
       COUNT(*)                                                     AS qtd_consultas,
       SUM(c.valor_consulta)                                        AS receita_consultas,
       SUM(COALESCE(cp.total_proc, 0))                              AS receita_procedimentos,
       SUM(c.valor_consulta + COALESCE(cp.total_proc, 0))           AS receita_total
FROM consulta c
JOIN especialidade e ON e.id_especialidade = c.id_especialidade
LEFT JOIN (SELECT id_consulta, SUM(quantidade * valor_unitario) AS total_proc
           FROM consulta_procedimento
           GROUP BY id_consulta) cp ON cp.id_consulta = c.id_consulta
WHERE c.status = 'REALIZADA'
GROUP BY DATE_FORMAT(c.data_hora_inicio, '%Y-%m'), e.id_especialidade, e.nome;

-- ---------------------------------------------------------------------
-- VIEW 4: vw_paciente_resumo
-- Resumo do paciente com CPF MASCARADO (LGPD: o backend nunca precisa do CPF
-- completo para listar). Uma única passada em consulta via agregação condicional.
-- ----------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_paciente_resumo AS
SELECT p.id_paciente,
       p.nome,
       CONCAT('***.', SUBSTRING(p.cpf, 4, 3), '.***-**')       AS cpf_mascarado,
       TIMESTAMPDIFF(YEAR, p.data_nascimento, CURDATE())        AS idade,
       p.sexo,
       p.telefone,
       cv.nome                                                  AS convenio,
       p.ativo,
       COALESCE(h.qtd_realizadas, 0)                            AS consultas_realizadas,
       COALESCE(h.qtd_faltas, 0)                                AS faltas,
       h.ultima_consulta
FROM paciente p
LEFT JOIN convenio cv ON cv.id_convenio = p.id_convenio
LEFT JOIN (SELECT id_paciente,
                  SUM(status = 'REALIZADA')                              AS qtd_realizadas,
                  SUM(status = 'FALTOU')                                 AS qtd_faltas,
                  MAX(CASE WHEN status = 'REALIZADA' THEN data_hora_inicio END) AS ultima_consulta
           FROM consulta
           GROUP BY id_paciente) h ON h.id_paciente = p.id_paciente;

-- -----------------------------------------------------------------------
-- VIEW 5: vw_pendencias_financeirass
-- Cobranças PENDENTES (do paciente ou do convênio) e há quantos dias estão abertas.
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_pendencias_financeiras AS
SELECT pg.id_pagamento,
       pg.id_consulta,
       IF(pg.forma = 'CONVENIO', 'CONVENIO', 'PACIENTE')   AS devedor,
       p.id_paciente,
       p.nome                                               AS paciente,
       cv.nome                                              AS convenio,
       pg.valor,
       DATE(c.data_hora_inicio)                             AS data_atendimento,
       DATEDIFF(CURDATE(), DATE(c.data_hora_inicio))        AS dias_em_aberto
FROM pagamento pg
JOIN consulta c       ON c.id_consulta = pg.id_consulta
JOIN paciente p       ON p.id_paciente = c.id_paciente
LEFT JOIN convenio cv ON cv.id_convenio = p.id_convenio
WHERE pg.status = 'PENDENTE';
