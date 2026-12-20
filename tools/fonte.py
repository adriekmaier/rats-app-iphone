#!/usr/bin/env python3
"""Gera o source.json do AltStore pra versão que acabou de compilar.

Uso: fonte.py <versao> <build> <data-iso> <url-do-ipa> <tamanho> <sha256> <repositorio>
O texto da versão vem de NOVIDADES.md (o primeiro parágrafo depois do título).
"""
import json
import pathlib
import sys

versao, build, data, url, tamanho, sha, repo = sys.argv[1:8]
raiz = pathlib.Path(__file__).resolve().parent.parent
novidades = (raiz / "NOVIDADES.md").read_text(encoding="utf-8").strip().split("\n\n", 1)[-1].strip()
icone = f"https://raw.githubusercontent.com/{repo}/main/Rats/Assets.xcassets/AppIcon.appiconset/icon-1024.png"

privacidade = {
    "NSMicrophoneUsageDescription": "Pra gravar áudio no chat da Ratoeira.",
    "NSCameraUsageDescription": "Pra tirar foto e mandar pra Ratoeira.",
    "NSPhotoLibraryUsageDescription": "Pra escolher fotos e vídeos e mandar pra Ratoeira.",
    "NSPhotoLibraryAddUsageDescription": "Pra salvar fotos e vídeos da Ratoeira no teu iPhone.",
    "NSFaceIDUsageDescription": "Pra destravar o Rats com o Face ID.",
}

fonte = {
    "name": "Rats",
    "identifier": "app.rats.fonte",
    "subtitle": "A Ratoeira como app de iPhone",
    "description": "App de iPhone que abre a tua Ratoeira com a Mesa inteira.",
    "iconURL": icone,
    "website": f"https://github.com/{repo}",
    "apps": [
        {
            "name": "Rats",
            "bundleIdentifier": "app.rats.mesa",
            "developerName": "Rats",
            "subtitle": "A Ratoeira como app",
            "localizedDescription": "Abre a tua Ratoeira com a Mesa inteira: espaços abertos por trás, volta onde parou, "
                                    "vídeo em picture-in-picture e Compartilhar › Rats.",
            "iconURL": icone,
            "tintColor": "#7A7A7A",
            "category": "productivity",
            "versions": [
                {
                    "version": versao,
                    "buildVersion": build,
                    "date": data,
                    "localizedDescription": novidades,
                    "downloadURL": url,
                    "size": int(tamanho),
                    "sha256": sha,
                    "minOSVersion": "16.0",
                }
            ],
            "appPermissions": {
                "entitlements": ["com.apple.security.application-groups"],
                "privacy": privacidade,
            },
        }
    ],
    "news": [],
}
print(json.dumps(fonte, ensure_ascii=False, indent=2))
