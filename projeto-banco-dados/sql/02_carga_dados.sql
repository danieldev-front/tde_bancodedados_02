
SET NAMES utf8mb4;
USE clinica_db;

-- ---------------------------------------------------------------------
-- Tabelas auxiliares para gerar sequencias
-- ---------------------------------------------------------------------
CREATE TABLE aux_digitos (v TINYINT UNSIGNED NOT NULL PRIMARY KEY) ENGINE=InnoDB;
INSERT INTO aux_digitos (v) VALUES (0),(1),(2),(3),(4),(5),(6),(7),(8),(9);

CREATE TABLE aux_sequencia (n INT UNSIGNED NOT NULL PRIMARY KEY) ENGINE=InnoDB;
INSERT INTO aux_sequencia (n)
SELECT s.n
FROM (
  SELECT t0.v + t1.v * 10 + t2.v * 100 + t3.v * 1000 + t4.v * 10000 + 1 AS n
  FROM aux_digitos t0
  CROSS JOIN aux_digitos t1
  CROSS JOIN aux_digitos t2
  CROSS JOIN aux_digitos t3
  CROSS JOIN aux_digitos t4
  WHERE t4.v <= 1
) s
WHERE s.n <= 12000;

-- ---------------------------------------------------------------------
-- Tabelas pequenas (valores explicitos)
-- ---------------------------------------------------------------------
INSERT INTO especialidade (nome, descricao, valor_consulta_base) VALUES
 ('Clínica Geral',  'Atendimento clínico geral e check-up',          200.00),
 ('Cardiologia',    'Coração e sistema circulatório',                350.00),
 ('Dermatologia',   'Pele, cabelos e unhas',                         300.00),
 ('Ortopedia',      'Ossos, músculos e articulações',                320.00),
 ('Pediatria',      'Saúde de crianças e adolescentes',              250.00),
 ('Ginecologia',    'Saúde da mulher',                               300.00),
 ('Oftalmologia',   'Saúde ocular',                                  280.00),
 ('Neurologia',     'Sistema nervoso',                               400.00);

INSERT INTO convenio (nome, cnpj, percentual_cobertura) VALUES
 ('UniSaúde Fictícia', '11111111000101',  70.00),
 ('Saúde Total',       '22222222000102',  80.00),
 ('Vída Plus',         '33333333000103',  60.00),
 ('MedPrev',           '44444444000104',  90.00),
 ('CliniPlan Master',  '55555555000105', 100.00);   -- 100%: paciente não paga nada

INSERT INTO procedimento (codigo, nome, valor_base, duracao_min) VALUES
 ('PRC001', 'Eletrocardiograma',               120.00, 20),
 ('PRC002', 'Ecocardiograma',                  280.00, 40),
 ('PRC003', 'Curativo simples',                 60.00, 15),
 ('PRC004', 'Sutura',                          150.00, 30),
 ('PRC005', 'Biópsia de pele',                 220.00, 30),
 ('PRC006', 'Crioterapia',                     180.00, 20),
 ('PRC007', 'Infiltração articular',           350.00, 30),
 ('PRC008', 'Imobilização com tala',           130.00, 25),
 ('PRC009', 'Tonometria',                       90.00, 10),
 ('PRC010', 'Mapeamento de retina',            200.00, 25),
 ('PRC011', 'Eletroencefalograma',             310.00, 45),
 ('PRC012', 'Aplicação de medicação injetável', 70.00, 10);

INSERT INTO medicamento (nome_comercial, principio_ativo, apresentacao, controlado) VALUES
 ('Dipirona Gotas',      'Dipirona sódica',        'Frasco 20 ml',      0),
 ('Amoxil 500',          'Amoxicilina',            'Caixa 21 cápsulas', 0),
 ('Losartan Max',        'Losartana potássica',    'Caixa 30 comp.',    0),
 ('Atenolol Plus',       'Atenolol',               'Caixa 30 comp.',    0),
 ('Ibuprax',             'Ibuprofeno',             'Caixa 20 comp.',    0),
 ('Omeprazol 20',        'Omeprazol',              'Caixa 28 cápsulas', 0),
 ('Rivotril Gen 2mg',    'Clonazepam',             'Caixa 30 comp.',    1),
 ('Tramal Gen',          'Tramadol',               'Caixa 10 cápsulas', 1),
 ('Dermacort Creme',     'Hidrocortisona',         'Bisnaga 30 g',      0),
 ('Colírio Lubrix',      'Carmelose sódica',       'Frasco 10 ml',      0),
 ('Gabapex 300',         'Gabapentina',            'Caixa 30 cápsulas', 1),
 ('Loratadina 10',       'Loratadina',             'Caixa 12 comp.',    0),
 ('Naproxeno 500',       'Naproxeno sódico',       'Caixa 20 comp.',    0),
 ('Sertralina 50',       'Sertralina',             'Caixa 30 comp.',    1),
 ('Vitamina D 7000UI',   'Colecalciferol',         'Caixa 4 cápsulas',  0);

-- ---------------------------------------------------------------------=
-- Salas (20) e medicos (20)
-- ---------------------------------------------------------------------
INSERT INTO sala (numero, andar, descricao)
SELECT CONCAT('S', LPAD(a.n, 2, '0')), IF(a.n <= 10, 1, 2), CONCAT('Consultório ', a.n)
FROM aux_sequencia a
WHERE a.n <= 20
ORDER BY a.n;

INSERT INTO medico (nome, crm, uf_crm, email, telefone, data_admissao)
SELECT CONCAT(ELT(1 + ((a.n - 1) MOD 10), 'Roberto','Fernanda','Marcelo','Patrícia','Alexandre',
                                           'Juliana','Ricardo','Camila','Eduardo','Beatriz'),
              ' ',
              ELT(1 + ((a.n - 1) DIV 2 MOD 10), 'Andrade','Barbosa','Cardoso','Dias','Esteves',
                                                'Fonseca','Guimarães','Humberto','Ibrahim','Jardim')),
       CAST(10000 + a.n * 37 AS CHAR),
       'MG',
       CONCAT('medico', a.n, '@clinica.fake'),
       CONCAT('(31) 3000-', LPAD(a.n, 4, '0')),
       DATE_SUB(CURDATE(), INTERVAL (200 + a.n * 90) DAY)
FROM aux_sequencia a
WHERE a.n <= 20
ORDER BY a.n;

-- Especialidade principal (8 especialidades distribuídas entre os 20 médicos)
INSERT INTO medico_especialidade (id_medico, id_especialidade, rqe, data_titulacao, principal)
SELECT m.id_medico, ((m.id_medico - 1) MOD 8) + 1,
       CONCAT('RQE', LPAD(m.id_medico * 13, 5, '0')),
       DATE_SUB(m.data_admissao, INTERVAL 1000 DAY), 1
FROM medico m;

-- Segunda especialidade para 1 a cada 4 médicos (sempre diferente da principal)
INSERT INTO medico_especialidade (id_medico, id_especialidade, rqe, data_titulacao, principal)
SELECT m.id_medico, ((m.id_medico + 3) MOD 8) + 1,
       CONCAT('RQE', LPAD(m.id_medico * 17, 5, '0')),
       DATE_SUB(m.data_admissao, INTERVAL 500 DAY), 0
FROM medico m
WHERE m.id_medico MOD 4 = 0;

-- ----------------------------------------------------------------------
-- Pacientes (3.000). 1/3 são particulares (sem convênio).
-- ---------------------------------------------------------------------
INSERT INTO paciente (nome, cpf, data_nascimento, sexo, email, telefone,
                      id_convenio, numero_carteirinha, data_cadastro)
SELECT CONCAT(ELT(1 + (a.n MOD 20), 'Ana','Bruno','Carla','Daniel','Eduarda','Felipe','Gabriela',
                                    'Henrique','Isabela','João','Karina','Lucas','Mariana','Nicolas',
                                    'Olívia','Pedro','Quésia','Rafael','Sofia','Thiago'),
              ' ',
              ELT(1 + ((a.n DIV 20) MOD 15), 'Silva','Souza','Oliveira','Santos','Pereira','Lima',
                                             'Carvalho','Ferreira','Rodrigues','Almeida','Nascimento',
                                             'Araújo','Ribeiro','Gomes','Martins'),
              ' ',
              ELT(1 + ((a.n DIV 7) MOD 8), 'Costa','Barros','Moreira','Cavalcanti','Teixeira','Moura',
                                           'Correia','Pinto')),
       CAST(52000000000 + a.n * 13 AS CHAR),
       DATE_SUB(CURDATE(), INTERVAL (6600 + ((a.n * 97) MOD 22000)) DAY),     -- ~18 a ~78 anos
       ELT(1 + (a.n MOD 2), 'F', 'M'),
       CONCAT('paciente', a.n, '@email.fake'),
       CONCAT('(31) 9', LPAD(a.n * 7 MOD 10000, 4, '0'), '-', LPAD(a.n MOD 10000, 4, '0')),
       IF(a.n MOD 3 = 0, NULL, 1 + (a.n MOD 5)),
       IF(a.n MOD 3 = 0, NULL, CONCAT('CT', LPAD(a.n, 8, '0'))),
       DATE_SUB(NOW(), INTERVAL (a.n MOD 700) DAY)
FROM aux_sequencia a
WHERE a.n <= 3000
ORDER BY a.n;

-- ---------------------------------------------------------------------
-- CONSULTAS HISTÓRICAS (12.000)
-- Construção que garante AUSÊNCIA de conflitos:
--  * cada médico tem 3 horários/dia (08:00, 10:00, 14:30), só em dias úteis;
--  * sala = id do médico (20 salas, 20 médicos);
--  * paciente = 1 + (n*37 mod 3000): nunca repete no mesmo horário.
-- Distribuição de status: 80% REALIZADA, 10% CANCELADA, 10% FALTOU.
-- 1 a cada 6 é RETORNO (valor 0).
-- ---------------------------------------------------------------------
SET @base := DATE_SUB(CURDATE() - INTERVAL 300 DAY, INTERVAL WEEKDAY(CURDATE() - INTERVAL 300 DAY) DAY);  -- uma segunda-feira

INSERT INTO consulta (id_paciente, id_medico, id_especialidade, id_sala,
                      data_hora_inicio, data_hora_fim, status, tipo,
                      valor_consulta, motivo_cancelamento, criado_em)
SELECT 1 + ((x.n * 37) MOD 3000),
       x.m, x.esp, x.m,
       x.ini, x.ini + INTERVAL 30 MINUTE,
       CASE WHEN x.n MOD 10 < 8 THEN 'REALIZADA'
            WHEN x.n MOD 10 = 8 THEN 'CANCELADA'
            ELSE 'FALTOU' END,
       IF(x.n MOD 6 = 0, 'RETORNO', 'PRIMEIRA'),
       IF(x.n MOD 6 = 0, 0.00, e.valor_consulta_base),
       IF(x.n MOD 10 = 8, 'Cancelada pelo paciente (carga fictícia)', NULL),
       x.ini - INTERVAL 7 DAY
FROM (
  SELECT y.n, y.m,
         ((y.m - 1) MOD 8) + 1 AS esp,
         TIMESTAMP(
           DATE_ADD(@base, INTERVAL (((y.k DIV 3) DIV 5) * 7 + ((y.k DIV 3) MOD 5)) DAY),
           ELT((y.k MOD 3) + 1, '08:00:00', '10:00:00', '14:30:00')
         ) AS ini
  FROM (
    SELECT a.n, 1 + ((a.n - 1) MOD 20) AS m, (a.n - 1) DIV 20 AS k
    FROM aux_sequencia a
    WHERE a.n <= 12000
  ) y
) x
JOIN especialidade e ON e.id_especialidade = x.esp
ORDER BY x.n;

-- ---------------------------------------------------------------------
-- CONSULTAS FUTURAS (20) - para demonstrar agenda, confirmação e cancelamento
-- Horário 09:00 nunca colide com a carga histórica (08:00, 10:00, 14:30).
-- ---------------------------------------------------------------------
INSERT INTO consulta (id_paciente, id_medico, id_especialidade, id_sala,
                      data_hora_inicio, data_hora_fim, status, tipo, valor_consulta)
SELECT 100 + a.n, a.n, ((a.n - 1) MOD 8) + 1, a.n,
       TIMESTAMP(DATE_ADD(CURDATE(), INTERVAL a.n DAY), '09:00:00'),
       TIMESTAMP(DATE_ADD(CURDATE(), INTERVAL a.n DAY), '09:30:00'),
       IF(a.n MOD 2 = 1, 'AGENDADA', 'CONFIRMADA'),
       'PRIMEIRA',
       e.valor_consulta_base
FROM aux_sequencia a
JOIN especialidade e ON e.id_especialidade = ((a.n - 1) MOD 8) + 1
WHERE a.n <= 20
ORDER BY a.n;

-- 3 consultas CONFIRMADAS de 2 dias atrás, ainda sem registro de atendimento
-- (servem para demonstrar sp_registrar_atendimento).
INSERT INTO consulta (id_paciente, id_medico, id_especialidade, id_sala,
                      data_hora_inicio, data_hora_fim, status, tipo, valor_consulta)
SELECT 200 + a.n, a.n, ((a.n - 1) MOD 8) + 1, a.n,
       TIMESTAMP(DATE_SUB(CURDATE(), INTERVAL 2 DAY), '09:00:00'),
       TIMESTAMP(DATE_SUB(CURDATE(), INTERVAL 2 DAY), '09:30:00'),
       'CONFIRMADA',
       'PRIMEIRA',
       e.valor_consulta_base
FROM aux_sequencia a
JOIN especialidade e ON e.id_especialidade = ((a.n - 1) MOD 8) + 1
WHERE a.n <= 3
ORDER BY a.n;

-- ---------------------------------------------------------------------
-- Procedimentos realizados (1 a cada 3 consultas realizadas)
-- valor_unitario = snapshot do valor_base vigente (RN-10)
-- ---------------------------------------------------------------------
INSERT INTO consulta_procedimento (id_consulta, id_procedimento, quantidade, valor_unitario)
SELECT c.id_consulta, pr.id_procedimento, 1 + (c.id_consulta MOD 2), pr.valor_base
FROM consulta c
JOIN procedimento pr ON pr.id_procedimento = 1 + (c.id_consulta MOD 12)
WHERE c.status = 'REALIZADA'
  AND c.id_consulta MOD 3 = 0;

-- ---------------------------------------------------------------------
-- Prontuários (um para cada consulta REALIZADA)
-- ---------------------------------------------------------------------
INSERT INTO prontuario (id_consulta, queixa_principal, diagnostico, cid10, conduta, registrado_em)
SELECT c.id_consulta,
       ELT(1 + (c.id_consulta MOD 6), 'Dor de cabeça recorrente', 'Dor torácica leve', 'Lesão na pele',
                                      'Dor lombar', 'Febre há 3 dias', 'Revisão de rotina'),
       ELT(1 + (c.id_consulta MOD 6), 'Cefaleia tensional', 'Dor musculoesquelética', 'Dermatite de contato',
                                      'Lombalgia', 'Infecção viral de vias aéreas', 'Paciente saudável'),
       ELT(1 + (c.id_consulta MOD 6), 'G44.2', 'R07.4', 'L25.9', 'M54.5', 'J06.9', 'Z00.0'),
       'Orientações gerais e retorno se persistirem os sintomas.',
       c.data_hora_fim
FROM consulta c
WHERE c.status = 'REALIZADA';

-- ---------------------------------------------------------------------
-- Prescrições (1 a cada 4 consultas realizadas)
-- ---------------------------------------------------------------------
INSERT INTO prescricao (id_consulta, id_medicamento, posologia, duracao_dias, quantidade_caixas)
SELECT c.id_consulta, 1 + (c.id_consulta MOD 15),
       ELT(1 + (c.id_consulta MOD 3), '1 comprimido a cada 8 horas', '1 comprimido ao dia, pela manhã',
                                      '20 gotas a cada 6 horas se dor'),
       7 + (c.id_consulta MOD 15),
       1 + (c.id_consulta MOD 2)
FROM consulta c
WHERE c.status = 'REALIZADA'
  AND c.id_consulta MOD 4 = 0;

-- ---------------------------------------------------------------------
-- Pagamentos das consultas REALIZADAS (RN-11 / RN-12)
-- total = valor_consulta + SUM(procedimentos)
-- parte do paciente  = ROUND(total * (1 - cobertura/100), 2)
-- parte do convênio  = total - parte do paciente   (soma sempre = total)
-- Cobranças de valor 0 não são criadas (CHECK valor > 0).
-- ---------------------------------------------------------------------
INSERT INTO pagamento (id_consulta, forma, valor, status, data_pagamento)
SELECT t.id_consulta,
       IF(t.id_consulta MOD 25 = 0, NULL,
          ELT(1 + (t.id_consulta MOD 4), 'PIX', 'CARTAO_CREDITO', 'CARTAO_DEBITO', 'DINHEIRO')),
       t.v_paciente,
       IF(t.id_consulta MOD 25 = 0, 'PENDENTE', 'PAGO'),
       IF(t.id_consulta MOD 25 = 0, NULL, t.data_hora_inicio + INTERVAL 1 DAY)
FROM (
  SELECT c.id_consulta, c.data_hora_inicio,
         ROUND((c.valor_consulta + COALESCE(cp.total_proc, 0))
               * (1 - COALESCE(cv.percentual_cobertura, 0) / 100), 2) AS v_paciente
  FROM consulta c
  JOIN paciente p      ON p.id_paciente = c.id_paciente
  LEFT JOIN convenio cv ON cv.id_convenio = p.id_convenio
  LEFT JOIN (SELECT id_consulta, SUM(quantidade * valor_unitario) AS total_proc
             FROM consulta_procedimento GROUP BY id_consulta) cp ON cp.id_consulta = c.id_consulta
  WHERE c.status = 'REALIZADA'
) t
WHERE t.v_paciente > 0;

INSERT INTO pagamento (id_consulta, forma, valor, status, data_pagamento)
SELECT t.id_consulta,
       'CONVENIO',
       t.v_total - t.v_paciente,
       IF(t.id_consulta MOD 7 = 0, 'PENDENTE', 'PAGO'),
       IF(t.id_consulta MOD 7 = 0, NULL, t.data_hora_inicio + INTERVAL 10 DAY)
FROM (
  SELECT c.id_consulta, c.data_hora_inicio,
         c.valor_consulta + COALESCE(cp.total_proc, 0) AS v_total,
         ROUND((c.valor_consulta + COALESCE(cp.total_proc, 0))
               * (1 - COALESCE(cv.percentual_cobertura, 0) / 100), 2) AS v_paciente
  FROM consulta c
  JOIN paciente p      ON p.id_paciente = c.id_paciente
  JOIN convenio cv     ON cv.id_convenio = p.id_convenio          -- só quem tem convênio
  LEFT JOIN (SELECT id_consulta, SUM(quantidade * valor_unitario) AS total_proc
             FROM consulta_procedimento GROUP BY id_consulta) cp ON cp.id_consulta = c.id_consulta
  WHERE c.status = 'REALIZADA'
) t
WHERE t.v_total - t.v_paciente > 0;

-- ---------------------------------------------------------------------
-- Limpeza das tabelas auxiliares
-- ---------------------------------------------------------------------
DROP TABLE aux_sequencia;
DROP TABLE aux_digitos;

-- Conferência rápida (volumes)
SELECT 'paciente' AS tabela, COUNT(*) AS linhas FROM paciente
UNION ALL SELECT 'medico', COUNT(*) FROM medico
UNION ALL SELECT 'consulta', COUNT(*) FROM consulta
UNION ALL SELECT 'prontuario', COUNT(*) FROM prontuario
UNION ALL SELECT 'pagamento', COUNT(*) FROM pagamento
UNION ALL SELECT 'consulta_procedimento', COUNT(*) FROM consulta_procedimento
UNION ALL SELECT 'prescricao', COUNT(*) FROM prescricao;
