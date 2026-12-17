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
- Desligando o Wi-Fi do iPad, o iPhone mostra **"Conexão perdida"**? (Pode levar alguns
  segundos; o heartbeat próprio vem depois.) Ele tenta reconectar sozinho em 5 s, 10 s e
  depois a cada 30 s. Religando o Wi-Fi do iPad, o vídeo deve voltar sem tocar em nada.
- Se a câmera for reaberta (PIN novo), o monitor reconecta sozinho, sem pedir o PIN.
- Se a câmera esquecer o monitor, o monitor para de tentar e pede para parear de novo.
- A tela do iPad fica acesa enquanto está no modo câmera?

## Se algo der errado

| Sintoma | O que verificar |
| --- | --- |
| "Câmera não encontrada" | Os dois no mesmo Wi-Fi? Rede de convidados costuma isolar os aparelhos. |
| A câmera não aparece na lista | O roteador pode bloquear mDNS. Use o QR code ou o endereço; depois de pareado, o monitor tenta o último endereço que funcionou. |
| Conecta mas o vídeo não aparece | Anote se o iPad chega a mostrar "Transmitindo". Copie os logs dos dois terminais. |
| "Não foi possível abrir a câmera" | *Ajustes > LullCam*: libere câmera e microfone. |
| iPhone não pede acesso à rede local | *Ajustes > Privacidade > Rede Local*: libere o LullCam. |
