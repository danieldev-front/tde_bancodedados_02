"""
db.py - Conexão Python MySQL (clinica_db)

REQUISITO (uma vez só):   pip install mysql-connector-python
TESTAR:                   python db.py        (autoteste: conecta, lê, chama rotinas)
USAR EM OUTRO ARQUIVO:    from db import consultar, executar, chamar_procedure, transacao, ErroBanco

Credenciais: lidas do arquivo .env (ou "env") que estiver na mesma pasta deste
arquivo, na pasta acima ou na pasta atual:

    DB_HOST=localhost
    DB_PORT=3306
    DB_NAME=clinica_db
    DB_USER=clinica_app
    DB_PASSWORD=sua_senha

Regra do projeto: o backend conecta com a conta da aplicação (clinica_app),
não com root
"""
from __future__ import annotations

import os
import re
import sys
from contextlib import contextmanager
from pathlib import Path

try:
    import mysql.connector
    from mysql.connector import Error
except ImportError:  # biblioteca não instalada
    raise SystemExit("Biblioteca ausente. Instale com:  pip install mysql-connector-python")

__all__ = ["ErroBanco", "conectar", "conexao", "transacao",
           "consultar", "executar", "chamar_procedure", "autoteste"]



# 1) Erros 

class ErroBanco(Exception):
    """Erro com mensagem pronta para mostrar ao usuário."""

    def __init__(self, mensagem: str, errno: int | None = None, detalhe: str = ""):
        super().__init__(mensagem)
        self.errno = errno
        self.detalhe = detalhe  


_MENSAGENS = {
    1045: "Acesso negado: usuário ou senha incorretos. Confira DB_USER e DB_PASSWORD no .env.",
    1049: "Banco de dados não encontrado. Confira DB_NAME no .env e se o banco foi criado.",
    2003: "Não foi possível conectar ao servidor MySQL. Verifique se o serviço está ligado "
          "e confira DB_HOST e DB_PORT no .env.",
    2005: "Servidor MySQL não encontrado. Confira DB_HOST no .env.",
    1044: "A conta da aplicação não tem permissão para esta operação.",
    1142: "A conta da aplicação não tem permissão para esta operação.",
    1143: "A conta da aplicação não tem permissão para esta coluna.",
    1370: "A conta da aplicação não tem permissão para executar esta rotina.",
    1305: "Rotina não encontrada no banco. Execute os scripts sql/04_rotinas.sql e 05_triggers.sql.",
    1062: "Registro duplicado: já existe um valor igual em um campo único (CPF, e-mail, CRM...).",
    1451: "Não é possível excluir/alterar: existem registros que dependem deste.",
    1452: "Referência inválida: o registro relacionado não existe.",
    3819: "Valor inválido: viola uma regra de validação (CHECK) do banco.",
    1048: "Campo obrigatório não informado.",
    1364: "Campo obrigatório não informado.",
    1406: "Texto longo demais para o campo.",
}


def _erro(e: Exception) -> ErroBanco:
    """Converte mysql.connector.Error em ErroBanco com texto amigável."""
    if isinstance(e, ErroBanco):
        return e
    n = getattr(e, "errno", None)
    bruto = getattr(e, "msg", None) or str(e)
    if n == 1644:  # SIGNAL das nossas regras de negócio: a mensagem já é amigável
        return ErroBanco(bruto, n, bruto)
    return ErroBanco(_MENSAGENS.get(n, f"Erro no banco de dados: {bruto}"), n, bruto)


# 2) Configuração (.env) 

def _ler_env(arquivo: Path) -> dict:
    dados = {}
    for linha in arquivo.read_text(encoding="utf-8-sig", errors="replace").splitlines():
        linha = linha.strip()
        if not linha or linha.startswith("#") or "=" not in linha:
            continue
        chave, valor = linha.split("=", 1)
        chave = chave.strip()
        if chave.lower().startswith("export "):
            chave = chave[7:].strip()
        valor = valor.strip()
        if len(valor) >= 2 and valor[0] == valor[-1] and valor[0] in "\"'":
            valor = valor[1:-1]
        dados[chave] = valor
    return dados


def _achar_env() -> tuple[dict, Path | None]:
    aqui = Path(__file__).resolve().parent
    pastas = []
    for p in (aqui, aqui.parent, Path.cwd()):
        if p not in pastas:
            pastas.append(p)
    for pasta in pastas:
        for nome in (".env", "env"):
            arq = pasta / nome
            if arq.is_file():
                return _ler_env(arq), arq
    return {}, None


def obter_config() -> dict:
    env, _ = _achar_env()

    def pega(chave: str, padrao: str = "") -> str:
        return os.environ.get(chave) or env.get(chave) or padrao

    try:
        porta = int(pega("DB_PORT", "3306"))
    except ValueError:
        raise ErroBanco("DB_PORT inválida no .env (use um número, ex.: 3306).")

    cfg = {
        "host": pega("DB_HOST", "localhost"),
        "port": porta,
        "database": pega("DB_NAME", "clinica_db"),
        "user": pega("DB_USER", "clinica_app"),
        "password": pega("DB_PASSWORD", ""),
    }
    if cfg["user"].lower() == "root":
        raise ErroBanco("Por regra do projeto, o backend não pode conectar como root. "
                        "Use a conta clinica_app (DB_USER no .env).")
    return cfg


# 3) Conexão

def conectar():
    """Abre uma conexão nova (o chamador deve fechar). Prefira conexao()/transacao()."""
    cfg = obter_config()
    try:
        con = mysql.connector.connect(**cfg, charset="utf8mb4",
                                      autocommit=False, connection_timeout=10)
    except Error as e:
        raise _erro(e) from e
    _ativar_role(con)
    return con


def _ativar_role(con) -> None:
    """Garante que a role role_clinica_app esteja ativa (sem ela, faltam privilégios)."""
    cur = con.cursor()
    try:
        cur.execute("SELECT CURRENT_ROLE()")
        papel = cur.fetchone()[0]
        if not papel or str(papel).upper() == "NONE":
            cur.execute("SET ROLE ALL")
    except Error:
        pass  
    finally:
        cur.close()


@contextmanager
def conexao():
    """with conexao() as con:  -> abre e GARANTE o fechamento."""
    con = conectar()
    try:
        yield con
    finally:
        try:
            if con.is_connected():
                con.close()
        except Error:
            pass


@contextmanager
def transacao():
    """with transacao() as con:  -> COMMIT se tudo der certo, ROLLBACK se falhar."""
    with conexao() as con:
        try:
            yield con
            con.commit()
        except Error as e:
            con.rollback()
            raise _erro(e) from e
        except Exception:
            con.rollback()
            raise



# 4) Funções de uso diário
 
def consultar(sql: str, params=None, um: bool = False):
    """SELECT. Retorna lista de dicionários (ou um dicionário/None se um=True).
    Sempre use %s + params (nunca f-string) para evitar SQL injection."""
    with conexao() as con:
        cur = con.cursor(dictionary=True)
        try:
            cur.execute(sql, params or ())
            return cur.fetchone() if um else cur.fetchall()
        except Error as e:
            raise _erro(e) from e
        finally:
            cur.close()


def executar(sql: str, params=None) -> tuple[int, int]:
    """INSERT/UPDATE/DELETE com commit. Retorna (linhas_afetadas, ultimo_id_inserido)."""
    with transacao() as con:
        cur = con.cursor()
        try:
            cur.execute(sql, params or ())
            return cur.rowcount, cur.lastrowid
        finally:
            cur.close()


_NOME_ROTINA = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*$")


def chamar_procedure(nome: str, args=()):
    """Chama uma stored procedure.
    Retorna (args_de_saida, resultsets): args_de_saida traz os parâmetros OUT
    preenchidos; resultsets é uma lista de listas de dicionários (se a procedure
    devolver SELECTs). Para parâmetros OUT, passe 0 ou None na posição deles.

    Exemplo:  saida, _ = chamar_procedure("sp_agendar_consulta",
                                          [500, 1, 1, 1, datetime(2026, 12, 20, 9, 0), 30, 0])
              id_nova = saida[6]
    """
    if not _NOME_ROTINA.match(nome):
        raise ErroBanco("Nome de rotina inválido.")
    with transacao() as con:
        cur = con.cursor()
        try:
            saida = cur.callproc(nome, list(args))
            resultsets = []
            for rs in cur.stored_results():
                colunas = [d[0] for d in rs.description]
                resultsets.append([dict(zip(colunas, linha)) for linha in rs.fetchall()])
            return saida, resultsets
        finally:
            cur.close()



# 5) Autoteste

_PROCEDURES = ["sp_agendar_consulta", "sp_confirmar_consulta", "sp_cancelar_consulta",
               "sp_adicionar_procedimento", "sp_registrar_atendimento", "sp_baixar_pagamento",
               "sp_prescrever_medicamento", "sp_historico_paciente", "sp_faturamento_periodo"]
_FUNCOES = ["fn_idade", "fn_faixa_etaria", "fn_total_consulta", "fn_valor_paciente", "fn_valor_convenio"]


def autoteste() -> bool:
    ok = True
    _, arq = _achar_env()
    print("Arquivo de configuração:", arq if arq else "NÃO ENCONTRADO (usando padrões)")

    def passo(titulo, funcao):
        nonlocal ok
        try:
            resultado = funcao()
            print(f"[OK]   {titulo}" + (f": {resultado}" if resultado else ""))
            return True
        except ErroBanco as e:
            ok = False
            print(f"[ERRO] {titulo}: {e}")
            return False

    def identidade():
        r = consultar("SELECT VERSION() AS v, CURRENT_USER() AS u, DATABASE() AS d, "
                      "CURRENT_ROLE() AS papel", um=True)
        return f"MySQL {r['v']} | conta {r['u']} | banco {r['d']} | role {r['papel']}"

    if not passo("Conexão", identidade):
        print("\nCorrija a conexão acima e rode de novo.")
        return False

    def leitura():
        partes = []
        for tabela in ("paciente", "medico", "especialidade"):
            n = consultar(f"SELECT COUNT(*) AS n FROM {tabela}", um=True)["n"]
            partes.append(f"{tabela}={n}")
        return ", ".join(partes)

    passo("Leitura de tabelas", leitura)
    passo("Leitura de view (vw_agenda_futura)",
          lambda: f"{consultar('SELECT COUNT(*) AS n FROM vw_agenda_futura', um=True)['n']} consultas futuras")

    def rotinas():
        achadas = {r["ROUTINE_NAME"] for r in consultar(
            "SELECT ROUTINE_NAME FROM information_schema.ROUTINES WHERE ROUTINE_SCHEMA = DATABASE()")}
        faltam = [n for n in _PROCEDURES + _FUNCOES if n not in achadas]
        if faltam:
            raise ErroBanco("Rotinas ausentes ou sem permissão EXECUTE: " + ", ".join(faltam) +
                            ". Rode sql/04_rotinas.sql e sql/06_seguranca.sql.")
        return f"{len(_PROCEDURES)} procedures e {len(_FUNCOES)} funções disponíveis"

    rotinas_ok = passo("Rotinas armazenadas", rotinas)

    if rotinas_ok:
        def proc():
            _, rs = chamar_procedure("sp_historico_paciente", [1])
            linhas = rs[0] if rs else []
            return f"{len(linhas)} consulta(s) do paciente 1" + (
                f"; mais recente: {linhas[0]['data_hora_inicio']} - {linhas[0]['medico']}" if linhas else "")

        passo("Procedure com result set (sp_historico_paciente)", proc)
        passo("Função em SELECT (fn_idade)", lambda: "idade de quem nasceu em 1990-01-01 = %s" % consultar(
            "SELECT fn_idade('1990-01-01', CURDATE()) AS idade", um=True)["idade"])

    def menor_privilegio():
        try:
            executar("DELETE FROM consulta WHERE id_consulta = 0")  
        except ErroBanco as e:
            if e.errno in (1142, 1143, 1044):
                return "DELETE em 'consulta' foi RECUSADO, como esperado (menor privilégio)"
            raise
        raise ErroBanco("A conta conseguiu DELETE em 'consulta': privilégios em excesso!")

    passo("Teste de menor privilégio", menor_privilegio)

    print("\nRESULTADO:", "tudo certo, conexão funcionando." if ok else "há itens a corrigir (veja [ERRO]).")
    return ok


if __name__ == "__main__":
    try:
        sys.stdout.reconfigure(encoding="utf-8")  
    except Exception:
        pass
    sys.exit(0 if autoteste() else 1)
