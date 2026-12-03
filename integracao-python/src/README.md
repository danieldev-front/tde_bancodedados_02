# aplicativo Python — clínica Médica (Flask + MySQL)

**discente responsável pelo código:** Carlos Daniel Silva Barbosa

Aplicativo ligado ao banco MySQL `clinica_db`, com **CRUD completo** (inserir, consultar, alterar e excluir) de 3 entidades: **Pacientes**, **Médicos** e **Especialidades**. Tem duas interfaces que usam o mesmo código de banco:

- **Site com Flask** (`appTDE.py`) — abre no navegador.
- **Menu de terminal** (`main.py`) — opcional.

## Requisitos

- VS Code com a extensão **Python** (Microsoft)
- Python 3.10 ou superior
- MySQL 8.0 ou superior, com o banco criado pelos scripts da pasta `sql/` (`00_instalar.sql`)
- Bibliotecas: `pip install -r requirements.txt` (Flask e mysql-connector-python)

## Configuração

Crie um arquivo `.env` (ou `env`) dentro de `src/` — pode copiar o `.env.example` da raiz:

```
DB_HOST=localhost
DB_PORT=3306
DB_NAME=clinica_db
DB_USER=clinica_app
DB_PASSWORD=sua_senha
```

O aplicativo conecta com a conta **`clinica_app`** (menor privilégio). Por regra do projeto, ele **recusa conexão como `root`**.

## Como executar no VS Code

1. **File > Open Folder** e abra a pasta `projeto-banco-dados`.
2. No terminal do VS Code (**Ctrl + '**): `pip install -r requirements.txt`
3. Pressione **F5** e escolha **Site Flask (app.py)** — ou, no terminal:
   ```bash
   cd src
   python app.py
   ```
4. Abra **http://127.0.0.1:5000** no navegador (Ctrl + clique no link do terminal).
5. Para encerrar, **Ctrl + C** no terminal.

Outras opções do F5: **Autoteste da conexão (db.py)** e **Menu no terminal (main.py)**.

## Estrutura

| Arquivo | Função |
|---|---|
| `app.py` | Site Flask: rotas de listar, ver, inserir, alterar e excluir (com proteção CSRF) |
| `templates/` | Páginas HTML (um conjunto serve para as 3 entidades) |
| `conexao_sqlpython.py` | Módulo de conexão reutilizável: lê o `.env`, trata `mysql.connector.Error` com mensagens amigáveis e garante o fechamento da conexão |
| `main.py` | Menu de terminal (alternativa ao site) |
| `entrada.py` | Validação do que o usuário digita e formatação dos dados |
| `repositorios/base.py` | CRUD genérico com consultas parametrizadas (sem SQL injection) |
| `repositorios/paciente_repo.py` | Entidade Paciente |
| `repositorios/medico_repo.py` | Entidade Médico |
| `repositorios/especialidade_repo.py` | Entidade Especialidade |

## Observações

- As regras do banco (restrições e triggers) continuam valendo: CPF, CRM ou e-mail duplicado, convênio sem carteirinha etc. aparecem como mensagens amigáveis.
- Registros com histórico (ex.: paciente com consultas) não podem ser excluídos por causa das chaves estrangeiras; nesse caso use **Editar** e marque como inativo.
- O site escuta apenas em `127.0.0.1` (só o seu computador acessa).


Como executar o aplicativo: voce vera o aplicativo que devera ser executado na pasta src/ junto da conexao do sql e python,
depois execute no python com o flask para a aplicaçao web, nao foi feito nenhum codigo no css.

