"""
Como rodar (dentro da pasta src):   python main.py
pre-requisito:  pip install mysql-connector-python   e arquivo .env configurado.

Autor do código: Carlos Daniel Silva Barbosa
"""
from __future__ import annotations

import sys

from db import consultar, ErroBanco
from entrada import (MANTER, confirmar, ler_id, mostrar_registro,
                     mostrar_tabela, perguntar_campo)
from repositorios.especialidade_repo import EspecialidadeRepo
from repositorios.medico_repo import MedicoRepo
from repositorios.paciente_repo import PacienteRepo


# operações
def op_listar(repo) -> None:
    busca = input("Nome começa com (ENTER lista todos): ").strip()
    linhas = repo.listar(busca)
    print()
    mostrar_tabela(linhas, repo)
    if len(linhas) == 20:
        print("  (mostrando os 20 primeiros; use a busca por nome para filtrar)")


def op_detalhar(repo) -> None:
    id_ = ler_id()
    if id_ is None:
        return
    registro = repo.buscar(id_)
    print()
    if registro is None:
        print("  Registro não encontrado.")
    else:
        mostrar_registro(registro, repo)


def op_inserir(repo) -> None:
    print("\nNovo cadastro (Ctrl+C cancela):")
    dados = {}
    for campo in repo.campos:
        if campo.so_alteracao:
            continue
        dados[campo.nome] = perguntar_campo(campo)
    novo_id = repo.inserir(dados)
    print(f"\n[OK] Cadastrado com sucesso! ID = {novo_id}")


def op_alterar(repo) -> None:
    id_ = ler_id()
    if id_ is None:
        return
    atual = repo.buscar(id_)
    if atual is None:
        print("  Registro não encontrado.")
        return
    print("\nAlterando (ENTER mantém o valor atual):")
    novos = {}
    for campo in repo.campos:
        resposta = perguntar_campo(campo, atual=atual.get(campo.nome), alterando=True)
        if resposta is not MANTER:
            novos[campo.nome] = resposta
    if not novos:
        print("\nNada foi alterado.")
        return
    repo.atualizar(id_, novos)
    print("\n[OK] Registro atualizado!")


def op_excluir(repo) -> None:
    id_ = ler_id()
    if id_ is None:
        return
    registro = repo.buscar(id_)
    if registro is None:
        print("  Registro não encontrado.")
        return
    print()
    mostrar_registro(registro, repo)
    if not confirmar("\nConfirma a EXCLUSÃO definitiva?"):
        print("Exclusão cancelada.")
        return
    repo.excluir(id_)
    print("\n[OK] Registro excluído.")


# menus
def menu_crud(titulo: str, repo) -> None:
    acoes = {"1": op_listar, "2": op_detalhar, "3": op_inserir, "4": op_alterar, "5": op_excluir}
    while True:
        print(f"\n===== {titulo.upper()} =====")
        print(" 1 - Listar / buscar por nome")
        print(" 2 - Ver detalhes (por ID)")
        print(" 3 - Inserir")
        print(" 4 - Alterar")
        print(" 5 - Excluir")
        print(" 0 - Voltar")
        opcao = input("Opção: ").strip()
        if opcao == "0":
            return
        if opcao not in acoes:
            print("Opção inválida.")
            continue
        try:
            acoes[opcao](repo)
        except ErroBanco as erro:
            print(f"\n[ERRO] {erro}")
            if erro.errno == 1451:
                print("       Dica: em vez de excluir, use 'Alterar' e marque como inativo (N).")
        except KeyboardInterrupt:
            print("\nOperação cancelada.")


def main() -> int:
    try:
        sys.stdout.reconfigure(encoding="utf-8")  # acentos no terminal do windows
    except Exception:
        pass

    try:
        info = consultar("SELECT CURRENT_USER() AS u, DATABASE() AS d", um=True)
    except ErroBanco as erro:
        print(f"[ERRO] Não foi possível conectar ao banco: {erro}")
        return 1

    entidades = {"1": ("Pacientes", PacienteRepo()),
                 "2": ("Médicos", MedicoRepo()),
                 "3": ("Especialidades", EspecialidadeRepo())}
    try:
        while True:
            print("\n==============================================")
            print("      CLÍNICA MÉDICA - Cadastros")
            print(f"      Conectado: {info['u']} @ {info['d']}")
            print("==============================================")
            print(" 1 - Pacientes")
            print(" 2 - Médicos")
            print(" 3 - Especialidades")
            print(" 0 - Sair")
            opcao = input("Opção: ").strip()
            if opcao == "0":
                print("Até logo!")
                return 0
            if opcao in entidades:
                titulo, repo = entidades[opcao]
                menu_crud(titulo, repo)
            else:
                print("Opção inválida.")
    except (KeyboardInterrupt, EOFError):
        print("\nEncerrado.")
        return 0


if __name__ == "__main__":
    sys.exit(main())
