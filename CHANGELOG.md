# Histórico de versões

Formato: cada versão tem uma seção `## [X.Y.Z] - data`. O GitHub Actions copia a
seção da versão atual para as notas da Release.

Regra de numeração (X.Y.Z):
- **Z** (1.1.**1**): correção pequena, sem mudança visível.
- **Y** (1.**2**.0): função nova ou mudança de tela.
- **X** (**2**.0.0): mudança grande.

Para lançar uma versão nova: mude `MARKETING_VERSION` no `project.yml`, escreva a
seção aqui e envie os arquivos. O número do build é automático.

## [1.1.0] - 2026-12-03

### Novo
- Abas: **Início**, **Histórico** e **Ajustes**.
- Início: leitura atual com cor por faixa, seta, variação em relação à leitura anterior,
  cartão de conexão com status, sinal e botão **Reconectar**, avisos do sensor
  (aquecendo, calibração necessária, não ativado) e resumo do dia (média, mín, máx, % no alvo).
- Histórico: gráfico de 24 h, 3, 7 ou 14 dias e lista de todas as leituras por dia.
- Gráfico tocável: toque e arraste para ver o valor e a hora de cada leitura.
- Tema **Automático / Claro / Escuro** em Ajustes.
- Ícone do app.
- Versão e build exibidos em Ajustes > Sobre; Releases no GitHub com o .ipa de cada versão.

### Mudou
- O app é só leitura: ativação e calibração sempre pelo mySugr.
- Sensor não ativado: as leituras ficam guardadas até a ativação, em vez de ganharem data errada.
- "Falha do sensor" durante o aquecimento aparece como "Aquecendo".

## [1.0.0] - 2026-12-03

- Primeira versão: pareamento com PIN, leitura a cada 5 min, histórico do sensor (8 h),
  gráfico, alarmes de baixa/alta/sem sinal, exportação CSV e lembrete de reinstalação.
