# Clínica Médica — Projeto Integrador (MySQL + Python)

## Sobre o projeto

Este projeto consiste em um banco de dados para uma clínica médica, desenvolvido em MySQL e preparado para ser utilizado por uma aplicação em Python.

O sistema reúne informações sobre agendamentos, prontuários, prescrições e faturamento, sendo pensado para integração com um backend Python utilizando `mysql-connector-python`.

## Integrantes

- Carlos Daniel Silva Barbosa
- Igor Gabriel Silva Almeida Pires
- Arthur Barboza de Araújo Gois
- Iago Lopes Martins

```bash
mysql -u root -p --default-character-set=utf8mb4 < sql/00_instalar.sql
```

ordem: `01_esquema` → `02_carga_dados` → `03_views` → `04_rotinas` → `05_triggers` → `06_seguranca`.
estudo/demonstração: `07_consultas`, `08_indices` (EXPLAIN antes/depois), `09_testes_integridade`.



-- Checklist dos requisitos do pdf → onde esta

| Requisito                                                            | Onde                                                                      |
| -------------------------------------------------------------------- | ------------------------------------------------------------------------- |
| ≥ 8 tabelas, N:N com atributos                                       | 14 tabelas; `medico_especialidade`, `consulta_procedimento`, `prescricao` |
| PK/FK, NOT NULL, DEFAULT, UNIQUE, CHECK, InnoDB, DECIMAL p/ dinheiro | `sql/01_esquema.sql`                                                      |
| ≥ 3 tentativas invalidas com erro                                    | `sql/09_testes_integridade.sql` (parte A, 10 casos)                       |
| Carga com ≥ 10.000 linhas numa tabela                                | `sql/02_carga_dados.sql` (12.000+ consultas)                              |
| ≥ 10 consultas comentadas (JOIN 3+, GROUP BY/HAVING, CTE, janelas…)  | `sql/07_consultas.sql` (14)                                               |
| EXPLAIN antes/depois de ≥ 3 consultas; índices em ≥ 5 tabelas        | `sql/08_indices.sql` (4 otimizações, 6 tabelas)                           |
| ≥ 3 views                                                            | `sql/03_views.sql` (5)                                                    |
| ≥ 2 transações atômicas multi-tabela                                 | `sp_cancelar_consulta`, `sp_registrar_atendimento`                        |
| ≥ 3 procedures e ≥ 2 funções (usadas em consultas)                   | `sql/04_rotinas.sql` (10 procedures, 5 funções; Q08 e Q14 usam funções)   |
| Triggers                                                             | `sql/05_triggers.sql` (12)                                                |
| ≥ 2 contas, ≥ 1 role, menor privilégio                               | `sql/06_seguranca.sql`                                                    |
| Backend Python, `.env`, README, GitHub                               | **proxima etapa**                                                         |

-- Regras de negócio (RN) — implementadas e comentadas no SQL

| RN  | Regra                                                                   | Mecanismo                             |
| --- | ----------------------------------------------------------------------- | ------------------------------------- |
| 01  | Nascimento não pode ser futuro                                          | trigger `trg_paciente_bi/bu`          |
| 02  | Convênio e carteirinha andam juntos                                     | CHECK                                 |
| 03  | Paciente/medico com consultas pendentes não pode ser inativado          | triggers                              |
| 04  | Não se agenda no passado                                                | trigger `trg_consulta_bi`             |
| 05  | Paciente, médico e sala precisam estar ativos                           | trigger                               |
| 06  | Sem sobreposição de horário (médico, sala, paciente)                    | `sp_validar_conflito_agenda`          |
| 07  | Estados da consulta; encerradas ficam imutáveis                         | trigger `trg_consulta_bu`             |
| 08  | Retorno em até 30 dias com o mesmo médico/especialidade não é cobrado   | `sp_agendar_consulta`                 |
| 09  | Cancelamento exige motivo                                               | CHECK + `sp_cancelar_consulta`        |
| 10  | Procedimentos só antes do atendimento; preço congelado (snapshot)       | `sp_adicionar_procedimento` + trigger |
| 11  | Atendimento gera prontuário + realizada + cobranças (paciente/convênio) | `sp_registrar_atendimento`            |
| 12  | Só cobra consulta realizada; soma das cobranças ≤ total                 | trigger `trg_pagamento_bi`            |
| 13  | Pago exige forma e data; pago só pode ser estornado                     | CHECK + trigger                       |
| 14  | Prescrição só em consulta realizada; controlado exige CID-10            | trigger `trg_prescricao_bi`           |
| 15  | Prontuário e consulta realizada não podem ser excluídos                 | triggers                              |
| 16  | Toda mudança de status é auditada                                       | triggers `trg_consulta_ai/au`         |

-- Contrato para o backend Python (resumo)

- **Escrita de negócio só por procedures** (`CALL`): agendar, confirmar, cancelar, adicionar procedimento, registrar atendimento, baixar pagamento, prescrever.
- **Leitura pelas views** (`vw_*`) e por `sp_historico_paciente` / `sp_faturamento_periodo` (result sets via `cursor.stored_results()`).
- **CRUD direto** (a conta tem INSERT/UPDATE/DELETE): `paciente`, `medico` (+ `medico_especialidade`), `especialidade`.
- **Erros**: regras de negócio chegam como `mysql.connector.Error` com `errno 1644` e mensagem pronta para o usuário. Outros códigos úteis: `1062` (duplicado), `1451`/`1452` (FK), `3819` (CHECK).
- **Parâmetro OUT**: `args = cur.callproc('sp_agendar_consulta', [pac, med, esp, sala, dt, 30, 0])`; o id novo está em `args[6]`.
- Os scripts com `DELIMITER` (04 e 05) são executados pelo cliente `mysql`, não pelo Python.


Para executar a aplicação basta usar o app e conexao que estao na pasta integracao-python/src/ para funcionar corretamente, foi usado vscode para os testes então ele é recomendado, além do flask para a aplicaçao web( nao foi feito nenhum codigo no css para interface ou o visual do html)e a biblioteca `pip install -r requirements.txt` ser tambm essencial.



UM DER ESCOLHIDO DO BANCO:

## Diagrama Entidade-Relacionamento (DER)

mermaid
erDiagram
    PACIENTE {
        int id_paciente PK
    }

    SALA {
        int id_sala PK
    }

    MEDICO_ESPECIALIDADE {
        int id_medico PK, FK
        int id_especialidade PK, FK
    }

    CONSULTA {
        bigint id_consulta PK
        int id_paciente FK
        int id_medico FK
        int id_especialidade FK
        int id_sala FK
        datetime data_hora_inicio
        datetime data_hora_fim
        enum status
        enum tipo
        decimal valor_consulta
        varchar motivo_cancelamento
        varchar observacoes
        datetime criado_em
        datetime atualizado_em
    }

    AUDITORIA_CONSULTA {
        bigint id_auditoria PK
        bigint id_consulta
        enum status_anterior
        enum status_novo
        varchar usuario_db
        datetime data_evento
    }

    PACIENTE ||--o{ CONSULTA : "agenda/realiza"
    SALA ||--o{ CONSULTA : "ocupa"
    MEDICO_ESPECIALIDADE ||--o{ CONSULTA : "atende"

