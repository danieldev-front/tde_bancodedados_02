
SET NAMES utf8mb4;
USE clinica_db;

-- ---------------------------------------------------------------------
-- Q01 | JOIN de 5 tabelas
-- Negocio: agenda dos proximos 7 dias por médico (recepção e confirmações).
-- Usa o índice (status, data) e depois PKs das tabelas de apoio.
-- ---------------------------------------------------------------------
SELECT m.nome AS medico, e.nome AS especialidade,
       DATE(c.data_hora_inicio) AS dia, TIME(c.data_hora_inicio) AS hora,
       p.nome AS paciente, s.numero AS sala, c.status
FROM consulta c
JOIN medico        m ON m.id_medico        = c.id_medico
JOIN especialidade e ON e.id_especialidade = c.id_especialidade
JOIN paciente      p ON p.id_paciente      = c.id_paciente
JOIN sala          s ON s.id_sala          = c.id_sala
WHERE c.status IN ('AGENDADA', 'CONFIRMADA')
  AND c.data_hora_inicio >= NOW()
  AND c.data_hora_inicio <  NOW() + INTERVAL 7 DAY
ORDER BY c.data_hora_inicio, m.nome;

-- ---------------------------------------------------------------------
-- Q02 | GROUP BY + HAVING
-- Negócio: pacientes com 2+ faltas nos últimos 12 meses (política de
-- confirmação reforçada / overbooking controlado).
-- ---------------------------------------------------------------------
SELECT p.id_paciente, p.nome, p.telefone, COUNT(*) AS faltas
FROM consulta c
JOIN paciente p ON p.id_paciente = c.id_paciente
WHERE c.status = 'FALTOU'
  AND c.data_hora_inicio >= CURDATE() - INTERVAL 12 MONTH
GROUP BY p.id_paciente, p.nome, p.telefone
HAVING COUNT(*) >= 2
ORDER BY faltas DESC, p.nome;

-- ---------------------------------------------------------------------
-- Q03 | CTE + LAG (função de janela)
-- Negócio: variação da receita de cada especialidade em relação ao mês anterior.
-- Parte da view vw_faturamento_mensal
-- ---------------------------------------------------------------------
WITH mensal AS (
  SELECT competencia, especialidade, receita_total
  FROM vw_faturamento_mensal
)
SELECT competencia, especialidade, receita_total,
       LAG(receita_total) OVER (PARTITION BY especialidade ORDER BY competencia) AS receita_mes_anterior,
       ROUND((receita_total
              / NULLIF(LAG(receita_total) OVER (PARTITION BY especialidade ORDER BY competencia), 0)
              - 1) * 100, 1) AS variacao_pct
FROM mensal
ORDER BY especialidade, competencia;

-- ---------------------------------------------------------------------
-- Q04 | RANK() OVER (PARTITION BY) sobre agregado + JOIN de 4 tabelas
-- Negocio: top 3 médicos em receita ddentro de cada especialidade.
-- Procedimentos pré-agregados por consulta para não duplicar o valor da consulta.
-- ---------------------------------------------------------------------
SELECT r.especialidade, r.medico, r.receita, r.posicao
FROM (
  SELECT e.nome AS especialidade, m.nome AS medico,
         SUM(c.valor_consulta + COALESCE(cp.total_proc, 0)) AS receita,
         RANK() OVER (PARTITION BY e.id_especialidade
                      ORDER BY SUM(c.valor_consulta + COALESCE(cp.total_proc, 0)) DESC) AS posicao
  FROM consulta c
  JOIN medico        m ON m.id_medico        = c.id_medico
  JOIN especialidade e ON e.id_especialidade = c.id_especialidade
  LEFT JOIN (SELECT id_consulta, SUM(quantidade * valor_unitario) AS total_proc
             FROM consulta_procedimento GROUP BY id_consulta) cp ON cp.id_consulta = c.id_consulta
  WHERE c.status = 'REALIZADA'
  GROUP BY e.id_especialidade, e.nome, m.id_medico, m.nome
) r
WHERE r.posicao <= 3
ORDER BY r.especialidade, r.posicao;

-- ---------------------------------------------------------------------
-- Q05 | JOIN de 3 tabelas + COUNT(DISTINCT)
-- Negócio: 10 medicamentos mais prescritos e para quantos pacientes diferentes.
-- ---------------------------------------------------------------------
SELECT md.nome_comercial, md.principio_ativo,
       COUNT(*) AS prescricoes,
       COUNT(DISTINCT c.id_paciente) AS pacientes_distintos
FROM prescricao pr
JOIN medicamento md ON md.id_medicamento = pr.id_medicamento
JOIN consulta    c  ON c.id_consulta     = pr.id_consulta
GROUP BY md.id_medicamento, md.nome_comercial, md.principio_ativo
ORDER BY prescricoes DESC
LIMIT 10;

-- ---------------------------------------------------------------------
-- Q06 | NOT EXISTS (anti-join)
-- Negócio: pacientes ativos SEM consulta realizada nos últimos 6 meses
-- (lista para campanha de retorno/check-up). NOT EXISTS para na primeira
-- consulta encontrada e usa o índice (id_paciente, status, data) como cobertura.
-- ---------------------------------------------------------------------
SELECT p.id_paciente, p.nome, p.telefone, p.email
FROM paciente p
WHERE p.ativo = 1
  AND NOT EXISTS (SELECT 1
                  FROM consulta c
                  WHERE c.id_paciente = p.id_paciente
                    AND c.status = 'REALIZADA'
                    AND c.data_hora_inicio >= CURDATE() - INTERVAL 6 MONTH)
ORDER BY p.nome
LIMIT 100;

-- ---------------------------------------------------------------------
-- Q07 | CTE + JOIN (em vez de subconsulta correlacionada)
-- Negócio: atendimentos "fora da curva" - valor total 50% acima da média da
-- própria especialidade (possível auditoria de cobrança).
-- A média por especialidade é calculada UMA vez (CTE) e juntada; uma
-- subconsulta correlacionada recalcularia a média para cada linha.
-- ---------------------------------------------------------------------
WITH total_por_consulta AS (
  SELECT c.id_consulta, c.id_especialidade, c.id_paciente,
         c.valor_consulta + COALESCE(cp.total_proc, 0) AS valor_total
  FROM consulta c
  LEFT JOIN (SELECT id_consulta, SUM(quantidade * valor_unitario) AS total_proc
             FROM consulta_procedimento GROUP BY id_consulta) cp ON cp.id_consulta = c.id_consulta
  WHERE c.status = 'REALIZADA'
),
media_especialidade AS (
  SELECT id_especialidade, AVG(valor_total) AS media
  FROM total_por_consulta
  GROUP BY id_especialidade
)
SELECT t.id_consulta, e.nome AS especialidade, p.nome AS paciente,
       t.valor_total, ROUND(me.media, 2) AS media_da_especialidade
FROM total_por_consulta t
JOIN media_especialidade me ON me.id_especialidade = t.id_especialidade
JOIN especialidade       e  ON e.id_especialidade  = t.id_especialidade
JOIN paciente            p  ON p.id_paciente       = t.id_paciente
WHERE t.valor_total > me.media * 1.5
ORDER BY t.valor_total DESC
LIMIT 50;

-- ---------------------------------------------------------------------
-- Q08 | FUNÇoES armazenadas (fn_idade, fn_faixa_etaria) + GROUP BY
-- Negócio: perfil etário (idade NO DIA do atendimento) e receita por faixa.
-- A faixa é calculada numa tabela derivada para o GROUP BY ficar limpo.
-- Funções DETERMINISTIC/NO SQL: custo desprezível, sem acesso a tabelas.
-- ---------------------------------------------------------------------
SELECT f.faixa_etaria,
       COUNT(*) AS atendimentos,
       COUNT(DISTINCT f.id_paciente) AS pacientes,
       SUM(f.valor_consulta) AS receita_consultas
FROM (
  SELECT c.id_paciente, c.valor_consulta,
         fn_faixa_etaria(fn_idade(p.data_nascimento, DATE(c.data_hora_inicio))) AS faixa_etaria
  FROM consulta c
  JOIN paciente p ON p.id_paciente = c.id_paciente
  WHERE c.status = 'REALIZADA'
) f
GROUP BY f.faixa_etaria
ORDER BY f.faixa_etaria;

-- ---------------------------------------------------------------------
-- Q09 | Agregação condicional + HAVING
-- Negócio: taxa de absenteismo por médico (só quem tem volume relevante).
-- Uma única passada na tabela calcula realizadas, faltas e cancelamentos.
-- ---------------------------------------------------------------------
SELECT m.nome AS medico,
       COUNT(*) AS total_agendadas,
       SUM(c.status = 'REALIZADA') AS realizadas,
       SUM(c.status = 'FALTOU')    AS faltas,
       SUM(c.status = 'CANCELADA') AS canceladas,
       ROUND(100 * SUM(c.status = 'FALTOU') / COUNT(*), 1) AS taxa_falta_pct
FROM consulta c
JOIN medico m ON m.id_medico = c.id_medico
WHERE c.status IN ('REALIZADA', 'FALTOU', 'CANCELADA')
GROUP BY m.id_medico, m.nome
HAVING COUNT(*) >= 100
ORDER BY taxa_falta_pct DESC;

-- ---------------------------------------------------------------------
-- Q10 | CTE + SUM() OVER + AVG() OVER com moldura (janela deslizante)
-- Negócio: receita diária, acumulada e média móvel de 7 dias (últimos 60 dias).
-- ---------------------------------------------------------------------
WITH diario AS (
  SELECT DATE(c.data_hora_inicio) AS dia, SUM(c.valor_consulta) AS receita
  FROM consulta c
  WHERE c.status = 'REALIZADA'
    AND c.data_hora_inicio >= CURDATE() - INTERVAL 60 DAY
  GROUP BY DATE(c.data_hora_inicio)
)
SELECT dia, receita,
       SUM(receita) OVER (ORDER BY dia) AS receita_acumulada,
       ROUND(AVG(receita) OVER (ORDER BY dia ROWS BETWEEN 6 PRECEDING AND CURRENT ROW), 2) AS media_movel_7d
FROM diario
ORDER BY dia;

-- ---------------------------------------------------------------------
-- Q11 | JOIN de 4 tabelas + GROUP BY + HAVING
-- Negócio: quanto cada convênio nos deve (cobranças da parte do convênio ainda
-- pENDENTES) e a data do atendimento mais antigo em aberto (cobrança/glosa).
-- ---------------------------------------------------------------------
SELECT cv.nome AS convenio,
       COUNT(*) AS cobrancas_pendentes,
       SUM(pg.valor) AS total_pendente,
       MIN(DATE(c.data_hora_inicio)) AS atendimento_mais_antigo
FROM pagamento pg
JOIN consulta  c  ON c.id_consulta  = pg.id_consulta
JOIN paciente  p  ON p.id_paciente  = c.id_paciente
JOIN convenio  cv ON cv.id_convenio = p.id_convenio
WHERE pg.status = 'PENDENTE'
  AND pg.forma  = 'CONVENIO'
GROUP BY cv.id_convenio, cv.nome
HAVING SUM(pg.valor) > 0
ORDER BY total_pendente DESC;

-- ---------------------------------------------------------------------
-- Q12 | CTE + LAG sobre histórico do paciente
-- Negócio: pacientes que mais retornam (menor média de dias entre consultas
-- realizadas) - base para programa de fidelidade/acompanhamento cronico.
-- ---------------------------------------------------------------------
WITH hist AS (
  SELECT c.id_paciente, c.data_hora_inicio,
         LAG(c.data_hora_inicio) OVER (PARTITION BY c.id_paciente ORDER BY c.data_hora_inicio) AS anterior
  FROM consulta c
  WHERE c.status = 'REALIZADA'
)
SELECT p.id_paciente, p.nome,
       COUNT(*) AS intervalos,
       ROUND(AVG(DATEDIFF(h.data_hora_inicio, h.anterior)), 1) AS media_dias_entre_consultas
FROM hist h
JOIN paciente p ON p.id_paciente = h.id_paciente
WHERE h.anterior IS NOT NULL
GROUP BY p.id_paciente, p.nome
HAVING COUNT(*) >= 2
ORDER BY media_dias_entre_consultas, p.nome
LIMIT 20;

-- ---------------------------------------------------------------------
-- Q13 | ROW_NUMBER() OVER (PARTITION BY) - top-N por grupo
-- Negócio: 3 diagnósticos (CID-10) mais frequentes em cada especialidade
-- (planejamento de protocolos clínicos e compras).
-- ---------------------------------------------------------------------
SELECT t.especialidade, t.cid10, t.diagnostico, t.ocorrencias
FROM (
  SELECT e.nome AS especialidade, pt.cid10, pt.diagnostico,
         COUNT(*) AS ocorrencias,
         ROW_NUMBER() OVER (PARTITION BY e.id_especialidade ORDER BY COUNT(*) DESC) AS rn
  FROM prontuario pt
  JOIN consulta      c ON c.id_consulta      = pt.id_consulta
  JOIN especialidade e ON e.id_especialidade = c.id_especialidade
  WHERE pt.cid10 IS NOT NULL
  GROUP BY e.id_especialidade, e.nome, pt.cid10, pt.diagnostico
) t
WHERE t.rn <= 3
ORDER BY t.especialidade, t.rn;

-- ------------------------------------------------------------------------
-- Q14 | Funções de negócio aplicadas SÓ depois do LIMIT
-- Negócio: demonstrativo financeiro dos 20 últimos atendimentos (total,
-- parte do paciente e parte do convênio).
-- As funções fn_* fazem consultas internas; por isso são aplicadas na consulta
-- EXTERNA, apenas nas 20 linhas que sobraram da tabela derivada.
-- ---------------------------------------------------------------------
SELECT t.id_consulta, t.data_hora_inicio, t.paciente,
       fn_total_consulta(t.id_consulta)  AS valor_total,
       fn_valor_paciente(t.id_consulta)  AS parte_paciente,
       fn_valor_convenio(t.id_consulta)  AS parte_convenio
FROM (
  SELECT c.id_consulta, c.data_hora_inicio, p.nome AS paciente
  FROM consulta c
  JOIN paciente p ON p.id_paciente = c.id_paciente
  WHERE c.status = 'REALIZADA'
  ORDER BY c.data_hora_inicio DESC
  LIMIT 20
) t
ORDER BY t.data_hora_inicio DESC;
