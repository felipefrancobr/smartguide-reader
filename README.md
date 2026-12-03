# SmartGuide Reader (iOS)

App iOS mínimo que lê o sensor **Accu-Chek SmartGuide** direto pelo Bluetooth, sem o mySugr.
Funciona em iOS 17+ (testado em projeto para iPhone XR com iOS 18).

> **Experimental. Não é dispositivo médico.** Confirme com o glicosímetro antes de qualquer
> decisão de tratamento (insulina, correção de hipo). Os alarmes não furam o modo Silencioso.

## Como funciona

O SmartGuide usa o serviço padrão **Bluetooth SIG CGM Service (0x181F)**. O PIN impresso na
tampa do aplicador é a senha de pareamento Bluetooth. Não há criptografia proprietária na
camada de aplicação: os valores vêm em mg/dL (SFLOAT IEEE-11073), com E2E-CRC (CRC-16/MCRF4XX).

| Característica | UUID | Uso |
|---|---|---|
| CGM Measurement | 2AA7 | notify a cada 5 min: glicose, minutos desde o início, tendência, qualidade |
| CGM Feature | 2AA8 | capacidades (E2E-CRC, sem múltiplos pareamentos) |
| CGM Status | 2AA9 | status/alertas do sensor |
| Session Start Time | 2AAA | início da sessão (UTC) |
| Session Run Time | 2AAB | 336 h = 14 dias |
| RACP | 2A52 | histórico guardado no sensor (~8 h / 96 leituras) |
| SOCP | 2AAC | o app só envia um comando de leitura (intervalo), nunca calibração |

Fontes usadas como referência: o código do **Juggluco** (Android, GPL-3.0,
`Common/src/dex/java/tk/glucodata/AccuGattCallback.java`) e as capturas reais do projeto
**cgm-probe**. Os testes (`SmartGuideReaderTests`) usam esses bytes reais.

## Compilar e instalar (sem Mac)

Siga o **GUIA.md**: o GitHub Actions compila o app num Mac da nuvem
(`.github/workflows/build-ipa.yml` + `project.yml` do XcodeGen) e gera um `.ipa` sem assinatura.
No Windows, o Sideloadly instala esse `.ipa` com o seu Apple ID gratuito (validade de 7 dias;
o app avisa antes de expirar).

Os testes do protocolo rodam no simulador a cada build, com bytes reais do sensor.

## Uso

1. Aplique o sensor. Abra o app e toque em **Parear sensor novo** com o iPhone perto do sensor.
2. O iOS mostra o pedido de pareamento: digite o **PIN da tampa do aplicador**.
3. A primeira leitura pode demorar (aquecimento). O log (Diagnóstico) mostra tudo o que chega.
4. Mantenha o app aberto ou em segundo plano. **Não o feche deslizando** no app switcher:
   o iOS não relança apps encerrados pelo usuário. Se o sistema encerrar o app, a restauração de
   estado do CoreBluetooth o reabre quando chega uma leitura.
5. Ao terminar os 14 dias: toque em **Parear sensor novo** e, se der erro de pareamento, apague o
   `AC-…` antigo em Ajustes > Bluetooth.

## Limitações e riscos conhecidos

- **Um pareamento por vez**: parear aqui desvincula o sensor de qualquer outro app/celular.
- **Início de sensor novo não testado neste código.** O Juggluco lê sensores novos sem enviar
  comando de início nem calibração (o sensor informa "Calibração não permitida", ou seja, vem
  calibrado de fábrica). Este app segue a mesma abordagem e **não escreve nada no SOCP além de
  uma leitura**. Se o sensor não mandar valores, exporte o log e compare com o Juggluco.
- Pacotes sem valor (glicose NaN) são tratados como aquecimento/erro e ignorados. "LO" é salvo e
  dispara o alarme de baixa.
- Alarmes são notificações locais comuns; sem o entitlement de Critical Alerts (só para apps
  médicos aprovados pela Apple), elas respeitam o modo Silencioso e o Foco.

## Próximos passos possíveis

- Gravar no **Apple Saúde** (HealthKit, `bloodGlucose`).
- Enviar para um **Nightscout** (`POST /api/v1/entries`) para compartilhar com outras pessoas.
- Widget / Live Activity na tela bloqueada.
