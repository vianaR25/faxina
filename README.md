# Faxina

App nativo para macOS que mostra o que ocupa o seu disco e ajuda a limpar. Feito em SwiftUI, em português e inglês, gratuito e de código aberto.

*Native macOS app that shows what fills your disk and helps you clean it. SwiftUI, Portuguese and English, free and open source.*

![Visão geral do Faxina](docs/visao-geral.png)

**Aceito sugestões.** [Abra uma issue](https://github.com/vianaR25/faxina/issues/new/choose) com a sua ideia ou com o que não funcionou aí.

## O que ele faz

| Seção | Para quê |
|---|---|
| Visão geral | Quanto dá para limpar, e uso de processador, memória e disco |
| Arquivos inúteis | Caches, logs, pacotes de desenvolvimento, artefatos de projeto, instaladores |
| Sobras de apps | Arquivos de programas que você já removeu |
| iCloud | Apaga do iCloud Drive, ou libera só a cópia que está no Mac |
| Discos externos | Remove arquivos auxiliares do macOS e ejeta |
| Lixeira | Mostra o conteúdo e esvazia |
| Mapa do disco | Gráfico em anéis para achar as pastas pesadas |
| Arquivos grandes | De 100 MB para cima, com filtro por tipo e idade |
| Duplicados | Arquivos idênticos e fotos parecidas |
| Desinstalar | Remove o app junto com os arquivos dele |
| Atualizações | Confere App Store, Sparkle e Homebrew |
| Início automático | Liga e desliga o que abre com o Mac |
| Manutenção | Reparos do sistema e dados de navegadores |

Enquanto o Faxina está aberto, um ícone fica na barra de menus com os números do Mac, os apps que mais usam memória e atalhos: limpar, manter a tela acordada e apagar a tela para passar um pano.

| | |
|---|---|
| ![Arquivos inúteis](docs/arquivos-inuteis.png) | ![Mapa do disco](docs/mapa-do-disco.png) |

As imagens usam dados inventados.

## Instalar

Você precisa do macOS 14 ou mais novo e do Xcode.

```sh
git clone https://github.com/vianaR25/faxina.git
cd faxina
scripts/montar.sh
```

O script compila e coloca o app em `/Applications`, no lugar da versão anterior. Ainda não há versão pronta para baixar.

Para o resultado completo, ligue o Faxina em **Ajustes do Sistema › Privacidade e Segurança › Acesso Total ao Disco**. Como a assinatura é local, essa permissão precisa ser dada de novo toda vez que você montar o app.

## Segurança

Um app que apaga arquivos precisa errar para o lado de não apagar.

- Procurar só lê. Arquivos que estão só na nuvem não são baixados.
- O padrão é a Lixeira. Para apagar direto, você escolhe isso nos Ajustes e segura o botão.
- Todo caminho passa por [`Guarda.swift`](Sources/FaxinaCore/Guarda.swift) na hora de remover. Cada seção tem a lista do que pode tocar, e o resto é recusado.
- Pastas do macOS, senhas, e-mails, mensagens e fotos são bloqueadas no código.
- Não há cadastro, telemetria nem servidor. A internet só é usada para conferir e baixar atualizações de apps.

Mesmo assim, confira a lista antes de limpar e tenha backup. O software é oferecido sem garantia.

## O que ainda falta testar

Foi testado em um Mac só: Apple Silicon com macOS 26. Faltam testes reais de:

- instalar atualizações pelo app;
- tarefas que pedem senha de administrador;
- ligar e desligar itens de início;
- varredura agendada;
- Macs com Intel.

Se você testar algum desses, me conte.

## Código

| Pasta | Conteúdo |
|---|---|
| `Sources/FaxinaCore` | Varredura, guarda e remoção, sem interface |
| `Sources/Faxina` | Interface |
| `Sources/faxina-cli` | Os mesmos números no terminal, só leitura |
| `Sources/CScan` | Leitura rápida de pastas, em C |

```sh
swift test                    # roda numa pasta pessoal falsa
scripts/testar-disco.sh       # limpeza num disco exFAT simulado
swift run faxina-cli          # o que a varredura acha, no terminal
```

Quer contribuir? Veja [CONTRIBUTING.md](CONTRIBUTING.md).

## Inspiração

O conjunto de funções foi inspirado no [CleanUai](https://clean.oprimo.dev), um limpador pago. O Faxina é um projeto independente, escrito do zero: não tem ligação com o CleanUai e não usa código nem imagens dele.

## Licença

[MIT](LICENSE)
