# Testando nos aparelhos / Testing on devices

Primeiro teste real: **iPad como câmera** e **iPhone como monitor**, na mesma rede Wi-Fi.

*First real test: iPad as the camera and iPhone as the monitor, on the same Wi-Fi.*

## 1. Instalar nos dois aparelhos

Ligue o iPad no Mac com o cabo e rode:

```bash
flutter pub get
flutter devices                 # anote o id do iPad
flutter run -d <id-do-ipad>
```

Na primeira vez:

- O Xcode precisa de uma *Team* para assinar o app: abra `ios/Runner.xcworkspace`, vá em
  *Runner > Signing & Capabilities* e escolha seu Apple ID.
- No iPad, confie no certificado em *Ajustes > Geral > VPN e Gerenciamento de Dispositivos*.
- Com Apple ID gratuito o app expira em 7 dias; é só rodar `flutter run` de novo.

Repita com o iPhone, em outro terminal, para os dois rodarem ao mesmo tempo.

## 2. Parear (só na primeira vez)

1. **iPad:** toque em **Câmera** e permita câmera, microfone e rede local.
   A tela mostra o preview, um **QR code**, o **PIN** e o **endereço**.
2. **iPhone:** toque em **Monitor** e permita o acesso à rede local. Escolha um dos
   caminhos:
   - **Lista:** o iPad aparece em *Parear com a câmera* como "Quarto do bebê". Toque e
     digite o PIN.
   - **QR code:** toque em **Ler QR code da câmera** e aponte para a tela do iPad.
     (O Simulador não tem câmera: use a lista ou o endereço.)
   - **Endereço:** toque em **Digitar endereço e PIN**, para quando a lista não mostra
     a câmera e o QR code não dá.
3. O vídeo e o áudio do iPad aparecem no iPhone, e o iPad mostra "Transmitindo para …".

## 3. Reconectar sem digitar

- Toque em **Desconectar** no iPhone: a câmera aparece em **Minhas câmeras**. Toque nela
  para voltar, sem PIN.
- Feche e reabra a câmera no iPad (o PIN muda): o iPhone mostra "A câmera encerrou a
  transmissão", tenta de novo e volta sozinho assim que o iPad reaparece na rede.
- No iPad, o botão de aparelhos (canto superior) lista os **monitores pareados**, com
  **Esquecer**. No iPhone, a lixeira ao lado da câmera faz o mesmo.

## O que observar

- O preview aparece no iPad? O botão de trocar câmera funciona?
- O iPhone conecta? Quanto tempo leva até aparecer o vídeo?
- O áudio chega? Com que atraso?
- Fechando a câmera no iPad, o iPhone mostra "A câmera encerrou a transmissão"?
- Desligando o Wi-Fi do iPad (ou ativando o modo avião), o iPhone mostra **"Conexão
  perdida"** em até ~6 s, vibra e toca três bipes. O alarme repete a cada 30 s até a
  conexão voltar ou você tocar em **Silenciar alarme**. Ele tenta reconectar sozinho em
  5 s, 10 s e depois a cada 30 s. Religando o Wi-Fi do iPad, o vídeo deve voltar sem tocar
  em nada, e o alarme para.
- Faça barulho perto do iPad (fale alto ou bata palmas por 1 a 2 s): o iPhone vibra, toca
  um "plim-plom" e mostra **Barulho no quarto** com a hora. Depois de um alerta, o próximo
  só vem 5 s depois, mesmo com barulho contínuo.
- No iPhone, o botão de ajustes (ícone de controles) abre **Alerta de barulho**:
  *Sensibilidade* de 1 a 10 e quanto tempo de barulho antes de avisar. Teste com a
  sensibilidade no máximo (resmungos já avisam) e no mínimo (só barulho forte). O ajuste
  fica salvo no iPhone e vale também depois de reconectar. A barra mostra o som do quarto
  ao vivo; a linha é o ponto em que o alerta dispara.
- O Simulador vibra? Não: a vibração só aparece no iPhone de verdade. O som toca no
  Simulador.
- Se a câmera for reaberta (PIN novo), o monitor reconecta sozinho, sem pedir o PIN.
- Se a câmera esquecer o monitor, o monitor para de tentar e pede para parear de novo.
- A tela do iPad fica acesa enquanto está no modo câmera?

## Segundo plano e tela bloqueada / Background and locked screen

Com o monitor conectado, bloqueie a tela do iPhone (ou do Simulador: *Device > Lock*, ou
vá para a tela inicial com ⇧⌘H):

- O áudio do bebê continua tocando.
- Barulho perto do iPad toca o "plim-plom" e vibra, com a tela bloqueada.
- Desligando o Wi-Fi do iPad, os três bipes de **"Conexão perdida"** tocam em até ~6 s e
  repetem a cada 30 s. Religando, o monitor reconecta sozinho, ainda bloqueado, e o
  alarme para.
- Com a **chave de silêncio ligada** no iPhone, os alertas também tocam (antes só
  vibravam). O volume é o de mídia.
- Tocando música em outro app, o áudio do bebê e os alertas continuam por cima.
- Uma ligação interrompe o áudio; ao desligar, o monitor volta sozinho.
- Ao tocar em **Desconectar** ou **Voltar**, o app deixa de rodar em segundo plano.

No Android, enquanto o monitor está conectado aparece a notificação **"Monitor ligado"**
(no Android 13 ou mais novo o app pede permissão para notificações na primeira vez). Com a
tela apagada, o áudio e os alertas continuam. Fechar o app pela lista de recentes encerra o
monitor e a notificação.

*With the monitor connected, lock the screen: the baby's audio, the noise alert and the
"connection lost" alarm keep working, also with the silent switch on. On Android a
"Monitor ligado" notification shows while connected.*

### Android: otimização de bateria / battery optimization

Alguns fabricantes (Samsung, Xiaomi, Huawei, Motorola...) encerram apps em segundo plano
mesmo com a notificação. Se o monitor parar com a tela apagada:

1. *Configurações > Apps > LullCam > Bateria*: escolha **Sem restrições** (ou "Não
   otimizar").
2. Samsung: *Configurações > Bateria > Limites de uso em segundo plano*: tire o LullCam de
   "Apps em suspensão" e "Apps em suspensão profunda".
3. Xiaomi: *Segurança > Bateria > Economia de bateria do app > LullCam > Sem restrições*,
   e ative **Início automático**.

O site [dontkillmyapp.com](https://dontkillmyapp.com) tem o passo a passo de cada marca.

*Some vendors kill background apps even with a foreground service. If the monitor stops with
the screen off, set LullCam's battery usage to "Unrestricted". See dontkillmyapp.com for
each brand.*

## Se algo der errado

| Sintoma | O que verificar |
| --- | --- |
| "Câmera não encontrada" | Os dois no mesmo Wi-Fi? Rede de convidados costuma isolar os aparelhos. |
| A câmera não aparece na lista | O roteador pode bloquear mDNS. Use o QR code ou o endereço; depois de pareado, o monitor tenta o último endereço que funcionou. |
| Conecta mas o vídeo não aparece | Anote se o iPad chega a mostrar "Transmitindo". Copie os logs dos dois terminais. |
| "Não foi possível abrir a câmera" | *Ajustes > LullCam*: libere câmera e microfone. |
| Alerta de barulho não dispara | Aumente a *Sensibilidade*. Se nem no 10 funcionar, anote e copie os logs do iPad. |
| O alarme não toca com o iPhone no silencioso | Confira o volume de mídia do iPhone (botões laterais com o LullCam aberto): o alarme segue esse volume, não o da campainha. |
| Android para de ouvir com a tela apagada | Desative a otimização de bateria para o LullCam (veja abaixo). |
| iPhone não pede acesso à rede local | *Ajustes > Privacidade > Rede Local*: libere o LullCam. |
