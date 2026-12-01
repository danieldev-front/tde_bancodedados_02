"""
 Interface WEB da Clínica Médica.
CRUD completo de 3 entidades: Pacientes, Médicos e Especialidades.

Autor do código: Carlos Daniel Silva Barbosa
"""
from __future__ import annotations

import hmac
import os
import secrets

from flask import Flask, abort, flash, redirect, render_template, request, session, url_for

from db import ErroBanco, consultar
from entrada import converter, formatar, tabela_formatada, valor_formulario
from repositorios.especialidade_repo import EspecialidadeRepo
from repositorios.medico_repo import MedicoRepo
from repositorios.paciente_repo import PacienteRepo

app = Flask(__name__)

app.secret_key = os.environ.get("FLASK_SECRET_KEY") or secrets.token_hex(32)


ENTIDADES = {
    "pacientes": ("Pacientes", PacienteRepo()),
    "medicos": ("Médicos", MedicoRepo()),
    "especialidades": ("Especialidades", EspecialidadeRepo()),
}


#  infraestrutura
def _entidade(slug: str):
    if slug not in ENTIDADES:
        abort(404)
    return ENTIDADES[slug]


@app.before_request
def _proteger_csrf():
    """Todo POST precisa carregar o token da sessão (evita envio forjado por outro site)."""
    if request.method == "POST":
        enviado = request.form.get("csrf", "").encode()
        esperado = session.get("csrf", "").encode()
        if not esperado or not hmac.compare_digest(enviado, esperado):
            abort(400, "Sessão expirada. Volte à página anterior, recarregue e tente de novo.")


@app.context_processor
def _contexto():
    if "csrf" not in session:
        session["csrf"] = secrets.token_hex(16)
    return {"csrf_token": session["csrf"],
            "menu": {slug: titulo for slug, (titulo, _) in ENTIDADES.items()}}


@app.errorhandler(ErroBanco)
def _erro_banco(erro):
    return render_template("erro.html", mensagem=str(erro)), 500


def _ler_formulario(campos, valores: dict):
    """Converte/valida os textos do formulário. Retorna (dados, erros_por_campo)."""
    dados, erros = {}, {}
    for campo in campos:
        try:
            valor = converter(campo, valores.get(campo.nome, ""))
        except ValueError as erro:
            erros[campo.nome] = str(erro)
            continue
        if valor is None and campo.obrigatorio:
            erros[campo.nome] = "Campo obrigatório."
            continue
        dados[campo.nome] = valor
    return dados, erros


# ----------------------------------------------------------------- páginas
@app.route("/")
def home():
    info = consultar("SELECT CURRENT_USER() AS u, DATABASE() AS d", um=True)
    return render_template("home.html", info=info)


@app.route("/<slug>/")
def listar(slug):
    titulo, repo = _entidade(slug)
    busca = request.args.get("busca", "").strip()
    linhas = repo.listar(busca)
    cabecalho, celulas = tabela_formatada(linhas, repo)
    ids = [linha[repo.chave] for linha in linhas]
    return render_template("lista.html", slug=slug, titulo=titulo, busca=busca,
                           cabecalho=cabecalho, linhas=list(zip(ids, celulas)),
                           limite_atingido=len(linhas) >= 20)


@app.route("/<slug>/<int:id_>")
def detalhe(slug, id_):
    titulo, repo = _entidade(slug)
    registro = repo.buscar(id_)
    if registro is None:
        abort(404)
    campos = [("ID", str(registro[repo.chave]))] + [
        (c.rotulo, formatar(registro.get(c.nome), c.tipo)) for c in repo.campos]
    return render_template("detalhe.html", slug=slug, titulo=titulo, id_=id_, campos=campos)


@app.route("/<slug>/novo", methods=["GET", "POST"])
def novo(slug):
    titulo, repo = _entidade(slug)
    campos = [c for c in repo.campos if not c.so_alteracao]
    valores, erros = {}, {}
    if request.method == "POST":
        valores = {c.nome: request.form.get(c.nome, "") for c in campos}
        dados, erros = _ler_formulario(campos, valores)
        if not erros:
            try:
                novo_id = repo.inserir(dados)
                flash(f"Cadastrado com sucesso! ID = {novo_id}", "ok")
                return redirect(url_for("listar", slug=slug))
            except ErroBanco as erro:
                flash(str(erro), "erro")
    return render_template("form.html", slug=slug, titulo=titulo, acao="Novo cadastro",
                           campos=campos, valores=valores, erros=erros)


@app.route("/<slug>/<int:id_>/editar", methods=["GET", "POST"])
def editar(slug, id_):
    titulo, repo = _entidade(slug)
    atual = repo.buscar(id_)
    if atual is None:
        abort(404)
    campos = repo.campos
    erros = {}
    if request.method == "POST":
        valores = {c.nome: request.form.get(c.nome, "") for c in campos}
        dados, erros = _ler_formulario(campos, valores)
        if not erros:
            try:
                repo.atualizar(id_, dados)
                flash("Registro atualizado!", "ok")
                return redirect(url_for("listar", slug=slug))
            except ErroBanco as erro:
                flash(str(erro), "erro")
    else:
        valores = {c.nome: valor_formulario(atual.get(c.nome), c.tipo) for c in campos}
    return render_template("form.html", slug=slug, titulo=titulo, acao=f"Alterar (ID {id_})",
                           campos=campos, valores=valores, erros=erros)


@app.route("/<slug>/<int:id_>/excluir", methods=["POST"])
def excluir(slug, id_):
    _, repo = _entidade(slug)
    try:
        repo.excluir(id_)
        flash("Registro excluído.", "ok")
    except ErroBanco as erro:
        mensagem = str(erro)
        if erro.errno == 1451:
            mensagem += " Dica: em vez de excluir, edite e marque como inativo."
        flash(mensagem, "erro")
    return redirect(url_for("listar", slug=slug))


if __name__ == "__main__":
   
    app.run(host="127.0.0.1", port=5000, debug=False)
