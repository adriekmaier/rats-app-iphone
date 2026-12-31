#!/usr/bin/env python3
"""Gera o source.json do AltStore com os dois apps (Rats e Albo) da versão que acabou de compilar.

Uso: fonte.py <repositorio> <data-iso> <anterior.json|-> <app>...
  cada <app> é "chave|versao|build|url-do-ipa|tamanho|sha256", com chave "rats" ou "albo".
O texto de cada versão vem de NOVIDADES.md (Rats) e NOVIDADES-ALBO.md (Albo): o primeiro parágrafo depois do
título. As versões que já estavam na fonte anterior continuam listadas (até 3 por app), pra dar pra voltar
pelo próprio AltStore.
"""
import json
import pathlib
import sys

repo, data, anterior_arq = sys.argv[1:4]
specs = sys.argv[4:]
raiz = pathlib.Path(__file__).resolve().parent.parent


def novidades(arquivo):
    return (raiz / arquivo).read_text(encoding="utf-8").strip().split("\n\n", 1)[-1].strip()


def icone(pasta):
    return f"https://raw.githubusercontent.com/{repo}/main/{pasta}/Assets.xcassets/AppIcon.appiconset/icon-1024.png"


APPS = {
    "rats": {
        "name": "Rats",
        "bundleIdentifier": "app.rats.mesa",
        "developerName": "Rats",
        "subtitle": "A Ratoeira como app",
        "localizedDescription": "Abre a tua Ratoeira com a Mesa inteira: espaços abertos por trás, volta onde parou "
                                "e vídeo em picture-in-picture.",
        "iconURL": icone("Rats"),
        "tintColor": "#7A7A7A",
        "category": "productivity",
        "_novidades": "NOVIDADES.md",
        "appPermissions": {
            "entitlements": ["com.apple.security.application-groups"],
            "privacy": {
                "NSMicrophoneUsageDescription": "Pra gravar áudio no chat da Ratoeira.",
                "NSCameraUsageDescription": "Pra tirar foto e mandar pra Ratoeira.",
                "NSPhotoLibraryUsageDescription": "Pra escolher fotos e vídeos e mandar pra Ratoeira.",
                "NSPhotoLibraryAddUsageDescription": "Pra salvar fotos e vídeos da Ratoeira no teu iPhone.",
            },
        },
    },
    "albo": {
        "name": "Albo",
        "bundleIdentifier": "app.rats.albo",
        "developerName": "Rats",
        "subtitle": "Guardar pra ver depois",
        "localizedDescription": "Abre o teu Albo em tela cheia, com o login guardado. Atalhos no ícone: Caixa, "
                                "Guardar e Buscar.",
        "iconURL": icone("Albo"),
        "tintColor": "#121212",
        "category": "productivity",
        "_novidades": "NOVIDADES-ALBO.md",
        "appPermissions": {
            "entitlements": [],
            "privacy": {
                "NSMicrophoneUsageDescription": "Pra gravar uma ideia em áudio no Albo.",
                "NSCameraUsageDescription": "Pra tirar foto e guardar no Albo.",
                "NSPhotoLibraryUsageDescription": "Pra escolher fotos e guardar no Albo.",
                "NSPhotoLibraryAddUsageDescription": "Pra salvar no teu iPhone uma imagem do Albo.",
            },
        },
    },
}

anteriores = {}
if anterior_arq != "-":
    try:
        velha = json.loads(pathlib.Path(anterior_arq).read_text(encoding="utf-8"))
        for a in velha.get("apps", []):
            anteriores[a.get("bundleIdentifier")] = a.get("versions", [])
    except Exception:
        pass

apps = []
for spec in specs:
    chave, versao, build, url, tamanho, sha = spec.split("|")
    base = dict(APPS[chave])
    texto = novidades(base.pop("_novidades"))
    nova = {
        "version": versao,
        "buildVersion": build,
        "date": data,
        "localizedDescription": texto,
        "downloadURL": url,
        "size": int(tamanho),
        "sha256": sha,
        "minOSVersion": "16.0",
    }
    velhas = [v for v in anteriores.get(base["bundleIdentifier"], [])
              if (v.get("version"), v.get("buildVersion")) != (versao, build)]
    base["versions"] = [nova] + velhas[:2]
    apps.append(base)

fonte = {
    "name": "Rats",
    "identifier": "app.rats.fonte",
    "subtitle": "Rats e Albo como apps de iPhone",
    "description": "Os apps de iPhone da Ratoeira: o Rats (a Mesa inteira) e o Albo.",
    "iconURL": icone("Rats"),
    "website": f"https://github.com/{repo}",
    "apps": apps,
    "news": [],
}
json.dump(fonte, sys.stdout, ensure_ascii=False, indent=2)
