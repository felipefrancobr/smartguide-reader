# Guia: instalar o SmartGuide Reader no iPhone sem Mac

Você vai precisar de:
- uma conta no **GitHub** (gratuita);
- um **PC com Windows 10 ou 11**;
- o **cabo** do iPhone;
- seu **Apple ID** (o mesmo do iPhone serve).

Tempo da primeira vez: uns 40 minutos. Reinstalações: uns 5 minutos.

---

## Parte 1 — Compilar o app na nuvem (GitHub)

Faça isto uma vez. Depois, só repita se o código mudar.

1. Entre em github.com e crie um repositório novo (**New repository**).
   - Nome: `smartguide-reader`.
   - Deixe **Public**: em repositório público, os minutos de Mac na nuvem são ilimitados e gratuitos.
     O código não tem nenhum dado seu.
     (Num repositório privado também funciona, mas o plano grátis tem poucos minutos de Mac por mês.)
2. Envie os arquivos do zip para o repositório, mantendo as pastas. O mais simples:
   ```bash
   git clone https://github.com/SEU_USUARIO/smartguide-reader.git
   # copie para dentro dela o conteúdo da pasta SmartGuideReader do zip
   # (inclusive a pasta oculta .github)
   cd smartguide-reader
   git add -A && git commit -m "SmartGuide Reader" && git push
   ```
   > Atenção à pasta **`.github`**: ela fica oculta no Windows Explorer e é ela que manda compilar.
   > Confira no site do GitHub se existe `.github/workflows/build-ipa.yml`.
3. Abra a aba **Actions** do repositório. O workflow **Build IPA** começa sozinho depois do push
   (ou clique em **Run workflow**). Leva uns 10 minutos.
   - ✅ Verde: deu certo.
   - ❌ Vermelho: clique no passo que falhou, copie o erro e me mande.
4. Clique na execução verde, role até **Artifacts** e baixe **SmartGuideReader-ipa**.
   Vem um `.zip`: extraia e você terá o **`SmartGuideReader.ipa`**.

---

## Parte 2 — Preparar o Windows (uma vez)

1. Instale o **iTunes** e o **iCloud** baixados do **site da Apple**, não da Microsoft Store.
   A versão da Microsoft Store não funciona com o Sideloadly.
   - iTunes: https://www.apple.com/itunes/download/win64
   - iCloud: procure "iCloud para Windows download" no site da Apple.
2. Instale o **Sideloadly**: https://sideloadly.io
3. Ligue o iPhone no PC pelo cabo. No iPhone, toque em **Confiar** e digite o código de bloqueio.

---

## Parte 3 — Instalar o app no iPhone

1. Abra o Sideloadly. Ele deve mostrar o seu iPhone no campo **iDevice**.
2. Arraste o `SmartGuideReader.ipa` para o ícone de IPA do Sideloadly.
3. Em **Apple account**, digite seu Apple ID e clique em **Start**.
   - Digite a senha e o código de verificação de 2 fatores que chegar no iPhone.
   - A senha vai só para a Apple. Se preferir, crie um Apple ID separado só para isso.
4. Espere aparecer **Done**.
5. No iPhone, autorize o app:
   - **Ajustes > Geral > VPN e Gerenciamento de Dispositivos** → toque no seu Apple ID → **Confiar**.
   - **Ajustes > Privacidade e Segurança > Modo de Desenvolvedor** → ative. O iPhone reinicia;
     depois confirme **Ativar**.
     (Essa opção só aparece depois que você instala o primeiro app pelo Sideloadly.)
6. Abra o **SmartGuide** e permita **Bluetooth** e **Notificações**.

### Renovação semanal

Com Apple ID gratuito, o app **para de abrir 7 dias** depois da instalação.

- O app mostra **"Reinstalar até …"** na tela e manda notificações **24 h e 3 h antes**.
- Para renovar, repita só a **Parte 3, passos 1 a 4**, com o mesmo `.ipa` e o mesmo Apple ID.
- **Não apague o app antes.** Reinstalando por cima, as leituras e o pareamento são mantidos.
- Se você renovar com mais frequência (2 vezes por semana, por exemplo), o prazo recomeça a cada vez.
- Limite do Apple ID gratuito: até 3 apps instalados assim ao mesmo tempo.

---

## Parte 4 — Passar o sensor do celular da sua esposa para o seu

O sensor aceita **um celular por vez**. Enquanto ele estiver conectado no iPhone dela, ele não aparece para o seu.

1. Aplique e ative o sensor pelo **mySugr no iPhone dela**. Espere aparecer a primeira glicose.
2. **Guarde a tampa do aplicador**: o PIN impresso nela é necessário para parear de novo.
3. No iPhone **dela**:
   - **Ajustes > Bluetooth** → toque no ⓘ do **AC-…** → **Esquecer este dispositivo**.
   - Feche o mySugr. Se ele continuar tentando conectar, desligue o Bluetooth dela por alguns minutos.
4. No **seu** iPhone, perto do sensor, abra o SmartGuide → **Parear sensor novo**.
5. Quando o iOS pedir o código de pareamento, digite o **PIN da tampa**.
6. Em até 5 minutos deve aparecer a glicose. O app também baixa as últimas ~8 h guardadas no sensor.
7. Compare com o que o mySugr mostrou e com o glicosímetro.

A partir daí, o mySugr dela vai mostrar sensor desconectado. Isso é esperado.
Se depois vocês quiserem voltar ao mySugr, faça o caminho inverso: esqueça o AC-… no seu iPhone e pareie no dela.

### Se não aparecer leitura

- Abra **Diagnóstico (log BLE)** no app e toque em compartilhar. Mande o texto para mim.
- O log mostra se o sensor foi encontrado, se o PIN foi aceito e o que o sensor está respondendo.

---

## Uso no dia a dia

- Deixe o app aberto ou em segundo plano. **Não o feche deslizando para cima** no app switcher:
  o iOS não reabre apps fechados pelo usuário, e as leituras param.
- Se o sistema fechar o app sozinho, o iOS o reabre quando chega uma leitura do sensor.
- Se as leituras pararem por 20 minutos (ajustável), chega a notificação **"Sem leituras do sensor"**.
- Os alarmes **não tocam com o iPhone no Silencioso ou no Foco**.
  Não use o app como único alarme de hipoglicemia, principalmente à noite.
- **Confirme com o glicosímetro antes de qualquer decisão de tratamento.**

---

## Parte 5 — Atualizar para uma versão nova do app

1. No GitHub, na página inicial do repositório: **Add file → Upload files** e arraste
   os arquivos/pastas novos (mesmos nomes substituem os antigos) → **Commit changes**.
2. Se o arquivo `.github/workflows/build-ipa.yml` mudou: abra-o no GitHub, clique no
   lápis ✏️, apague tudo, cole o conteúdo novo e **Commit changes**.
3. Em **Actions**, espere o build ficar verde.
4. Baixe o `.ipa` em **Releases** (coluna da direita da página inicial do repositório).
   Cada versão fica guardada lá com o nome `SmartGuideReader-<versão>-b<build>.ipa`.
5. No Sideloadly, instale **por cima** (sem apagar o app). Leituras e pareamento são mantidos.
6. Confira a versão em **Ajustes > Sobre** no app.
