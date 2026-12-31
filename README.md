# Rats: a Ratoeira como app de iPhone

App de iPhone que abre a tua Ratoeira com a Mesa inteira, fora do PWA. Ele é instalado pelo AltStore com Apple ID
gratuito, sem a conta de desenvolvedor da Apple. Na primeira vez que abre, pergunta o endereço da tua Ratoeira; o app
não traz endereço nenhum embutido.

## O que ele faz a mais que o PWA

- Cada espaço fica aberto por trás (até 4). Trocar de espaço não recarrega a página.
- Volta onde a pessoa estava quando o app fecha: o espaço, a tela do portal e a tela do celular (Conversas, Abas ou
  a lista de arquivos).
- Com a memória do iPhone acabando, fecha os espaços de trás antes que o iOS feche o app inteiro.
- Sem a barrinha "‹ › OK" em cima do teclado (tocar fora da caixa de texto baixa o teclado).
- Se o iOS derruba a página por falta de memória, a página recarrega sozinha.
- Vídeo dentro da página, em picture-in-picture, com som no modo silencioso e o áudio seguindo com a tela bloqueada.
- Arquivo aberto "em outra aba" aparece por cima, com Fechar e Compartilhar. O Compartilhar baixa o arquivo e abre
  o compartilhar do iPhone: salvar no Fotos ou mandar no WhatsApp.
- Link de outro site abre no Safari.
- O "Recarregar a página" aparece no menu da conta, como no app instalado.
- **Atalhos no ícone:** segurando o ícone, Conversa nova, Mesa, Início e Albo.
- **Albo:** o atalho Albo abre o Albo (app de guardar links e ideias) por cima da Mesa. Fica até o app próprio do
  Albo (abaixo) estar em uso.
- **Sem extensão de Compartilhar** desde a 1.4: no Apple ID gratuito cada extensão gasta uma das 3 vagas do AltStore,
  e essa vaga foi pro app do Albo.
- **Endereço da Ratoeira** trocável em Ajustes › Rats.

## Albo (o segundo app)

O mesmo repositório compila também o **Albo** (`Albo/`): abre o Albo em tela cheia, sem barra de navegador, com o
login guardado, as áreas seguras do iPhone, câmera, fotos e microfone pra própria página, e volta na última tela.
Link de fora abre no app certo ou no Safari; puxar pra baixo recarrega. Atalhos no ícone: Caixa, Guardar e Buscar.
Na primeira vez pergunta o endereço do Albo (trocável em Ajustes › Albo); nada vem embutido. Não tem extensão.
Pra mandar coisa de outro app pro Albo, o caminho é um Atalho do iPhone no Compartilhar.

Os **avisos no celular** continuam no PWA: app instalado pelo AltStore não recebe notificação. Deixa o PWA instalado
pro sino.

## Como funciona

- Código em Swift (UIKit + WKWebView), em `Rats/` e `Albo/`. O projeto do Xcode é gerado pelo XcodeGen (`project.yml`).
- A cada push na `main`, o GitHub Actions (`.github/workflows/build.yml`) compila os dois `.ipa`, confere que nenhum tem
  extensão, publica uma versão nova em Releases e gera a fonte do AltStore com os dois apps (`tools/fonte.py`, com o
  texto de `NOVIDADES.md` e `NOVIDADES-ALBO.md`; as versões anteriores continuam na lista). Rodado à mão num ramo, só
  compila e abre o Albo no simulador, sem publicar. O `.ipa` leva só uma assinatura provisória; o AltStore assina de
  verdade.

## Instalar

1. AltServer no Mac (altstore.io), com o iPhone ligado por cabo uma vez e "Mostrar este iPhone quando estiver no Wi-Fi"
   marcado no Finder.
2. AltServer › Install AltStore no iPhone. No iPhone, ligar o Modo de Desenvolvedor e confiar no Apple ID em
   Ajustes › Geral › VPN e Gerenciamento de Dispositivo.
3. No AltStore, Fontes › + › colar a fonte abaixo, e instalar o Rats por ela. As versões novas aparecem lá com
   Atualizar.

```
https://github.com/adriekmaier/rats-app-iphone/releases/latest/download/source.json
```

O AltStore renova o app a cada 7 dias, sozinho, quando o iPhone está no mesmo Wi-Fi que o Mac com o AltServer. Mais
de 7 dias longe: o app não abre até renovar, sem perder dados.
