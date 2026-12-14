# Como contribuir

Sugestões, relatos de defeito e código são bem-vindos, em português ou inglês.

## Sugestão ou defeito

Abra uma [issue](https://github.com/vianaR25/faxina/issues/new/choose). Para defeitos, o texto do **Diagnóstico**, nos Ajustes, ajuda muito: ele não inclui nomes de arquivos.

## Código

1. Para mudanças grandes, abra uma issue antes, para combinarmos o caminho.
2. Rode `swift test`.
3. Formate com `swift format -i -r --configuration .swift-format Sources Tests`.
4. Mande o pull request explicando o que muda para quem usa.

## Duas regras

- **Toda remoção passa pela `Guarda`.** Para uma seção alcançar uma pasta nova, libere só aquela pasta e escreva um teste do que continua recusado.
- **Na dúvida, não marca.** Se apagar um item pode custar tempo ou dados a alguém, ele aparece desmarcado e com o motivo.

Os textos da interface têm sempre as duas línguas: `T("português", "English")`.
