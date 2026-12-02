"""
entrada.py - Leitura e validação do que o usuário digita + formatação da tela.
Autor: Carlos Daniel Silva Barbosa
"""
from __future__ import annotations

import re
from datetime import date, datetime
from decimal import Decimal, InvalidOperation

MANTER = object()  # sinal: "o usuario apertou enter, mantenha o valor atual"


# conversão
def converter(campo, texto: str):
    """Converte o texto digitado para o tipo do campo. Levanta ValueError com
    mensagem amigável se for inválido. Texto vazio -> None."""
    t = texto.strip()
    if t == "":
        return None
    tipo = campo.tipo

    if campo.tamanho and len(t) > campo.tamanho:
        raise ValueError(f"Máximo de {campo.tamanho} caracteres.")

    if tipo == "texto":
        return t
    if tipo == "email":
        if not re.match(r"^[^@\s]+@[^@\s]+\.[^@\s]+$", t):
            raise ValueError("E-mail inválido (ex.: nome@dominio.com).")
        return t.lower()
    if tipo == "cpf":
        numeros = re.sub(r"[.\-\s]", "", t)
        if not re.fullmatch(r"\d{11}", numeros):
            raise ValueError("CPF deve ter 11 números.")
        return numeros
    if tipo == "crm":
        if not re.fullmatch(r"\d{4,10}", t):
            raise ValueError("CRM deve ter de 4 a 10 números.")
        return t
    if tipo == "uf":
        if not re.fullmatch(r"[A-Za-z]{2}", t):
            raise ValueError("UF deve ter 2 letras (ex.: MG).")
        return t.upper()
    if tipo == "data":
        for formato in ("%d/%m/%Y", "%Y-%m-%d"):
            try:
                return datetime.strptime(t, formato).date()
            except ValueError:
                pass
        raise ValueError("Data inválida. Use DD/MM/AAAA.")
    if tipo == "decimal":
        if "," in t:                       
            t = t.replace(".", "").replace(",", ".")
        try:
            valor = Decimal(t).quantize(Decimal("0.01"))
        except InvalidOperation:
            raise ValueError("Valor inválido (ex.: 250,00).")
        if valor < 0 or valor > Decimal("99999999.99"):
            raise ValueError("Valor deve estar entre 0 e 99.999.999,99.")
        return valor
    if tipo == "inteiro":
        if not re.fullmatch(r"\d+", t) or int(t) < 1:
            raise ValueError("Digite um número inteiro positivo.")
        return int(t)
    if tipo == "escolha":
        if t.upper() not in campo.escolhas:
            raise ValueError("Escolha entre: " + ", ".join(campo.escolhas) + ".")
        return t.upper()
    if tipo == "bool":
        if t.lower() in ("s", "sim", "1"):
            return 1
        if t.lower() in ("n", "nao", "não", "0"):
            return 0
        raise ValueError("Responda S ou N.")
    return t



def formatar(valor, tipo: str = "texto") -> str:
    if valor is None:
        return "-"
    if tipo == "bool":
        return "Sim" if valor else "Não"
    if tipo == "data":
        if isinstance(valor, (date, datetime)):
            return valor.strftime("%d/%m/%Y")
        if isinstance(valor, str) and re.match(r"^\d{4}-\d{2}-\d{2}", valor):
            a, m, d = valor[:10].split("-")
            return f"{d}/{m}/{a}"
    if tipo == "decimal":
        texto = f"{Decimal(str(valor)):,.2f}"          # 1,250.50
        return "R$ " + texto.replace(",", "X").replace(".", ",").replace("X", ".")
    if tipo == "cpf" and re.fullmatch(r"\d{11}", str(valor)):
        v = str(valor)
        return f"{v[:3]}.{v[3:6]}.{v[6:9]}-{v[9:]}"
    return str(valor)


def tabela_formatada(linhas: list[dict], repo) -> tuple[list[str], list[list[str]]]:
    """Devolve (cabeçalho, células já formatadas) - usado pelo terminal e pela web."""
    if not linhas:
        return [], []
    colunas = list(linhas[0].keys())
    tipos = {repo.chave: "inteiro"}
    rotulos = {repo.chave: "ID"}
    for c in repo.campos:
        tipos[c.nome], rotulos[c.nome] = c.tipo, c.rotulo
    celulas = [[formatar(l[c], tipos.get(c, "texto")) for c in colunas] for l in linhas]
    return [rotulos.get(c, c) for c in colunas], celulas


def valor_formulario(valor, tipo: str) -> str:
    """Valor como deve aparecer dentro de um campo de formulário (edição)."""
    if valor is None:
        return ""
    if tipo == "data":
        return formatar(valor, "data")
    if tipo == "decimal":
        return f"{Decimal(str(valor)):.2f}".replace(".", ",")
    if tipo == "bool":
        return "1" if valor else "0"
    return str(valor)


def mostrar_tabela(linhas: list[dict], repo) -> None:
    """Imprime uma lista de dicionários como tabela alinhada (terminal)."""
    if not linhas:
        print("  (nenhum registro encontrado)")
        return
    cabecalho, celulas = tabela_formatada(linhas, repo)
    larguras = [min(30, max(len(cabecalho[i]), *(len(r[i]) for r in celulas)))
                for i in range(len(cabecalho))]

    def corta(texto, largura):
        return texto if len(texto) <= largura else texto[: largura - 3] + "..."

    def linha(valores):
        return " | ".join(corta(v, larguras[i]).ljust(larguras[i]) for i, v in enumerate(valores))

    print("  " + linha(cabecalho))
    print("  " + "-+-".join("-" * w for w in larguras))
    for r in celulas:
        print("  " + linha(r))


def mostrar_registro(registro: dict, repo) -> None:
    """Imprime um registro campo a campo."""
    print(f"  {'ID':<24}: {registro[repo.chave]}")
    for c in repo.campos:
        print(f"  {c.rotulo:<24}: {formatar(registro.get(c.nome), c.tipo)}")


#  perguntas
def perguntar_campo(campo, atual=None, alterando: bool = False):
    """Pergunta um campo até a resposta ser válida.
    No modo alteração: ENTER mantém o valor atual e '-' limpa (campos opcionais)."""
    dica = f" ({campo.ajuda})" if campo.ajuda else ""
    while True:
        if alterando:
            limpar = "" if campo.obrigatorio else ", '-' limpa"
            texto = input(f"{campo.rotulo}{dica} [atual: {formatar(atual, campo.tipo)}] "
                          f"(ENTER mantém{limpar}): ").strip()
            if texto == "":
                return MANTER
            if texto == "-":
                if campo.obrigatorio:
                    print("  -> Campo obrigatório não pode ser limpo.")
                    continue
                return None
        else:
            opcional = "" if campo.obrigatorio else " [opcional]"
            texto = input(f"{campo.rotulo}{dica}{opcional}: ").strip()

        try:
            valor = converter(campo, texto)
        except ValueError as erro:
            print(f"  -> {erro}")
            continue
        if valor is None and campo.obrigatorio:
            print("  -> Campo obrigatório.")
            continue
        return valor


def ler_id(mensagem: str = "ID do registro (ENTER cancela): ") -> int | None:
    while True:
        texto = input(mensagem).strip()
        if texto == "":
            return None
        if texto.isdigit() and int(texto) > 0:
            return int(texto)
        print("  -> Digite um número inteiro positivo.")


def confirmar(pergunta: str) -> bool:
    return input(f"{pergunta} (S/N): ").strip().lower() in ("s", "sim")
