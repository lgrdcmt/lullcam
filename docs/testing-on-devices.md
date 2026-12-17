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

## 2. Conectar

1. **iPad:** toque em **Câmera** e permita câmera, microfone e rede local.
   A tela mostra o preview, o **PIN** e o **endereço** (ex.: `192.168.0.10:54321`).
2. **iPhone:** toque em **Monitor**, digite o endereço e o PIN e toque em **Conectar**.
   Permita o acesso à rede local quando o iOS pedir.
3. O vídeo e o áudio do iPad devem aparecer no iPhone, e o iPad passa a mostrar
   "Transmitindo para …".

Digitar o endereço é provisório: a descoberta automática (mDNS) e o QR code vêm nos
próximos passos.

## O que observar

- O preview aparece no iPad? O botão de trocar câmera funciona?
- O iPhone conecta? Quanto tempo leva até aparecer o vídeo?
- O áudio chega? Com que atraso?
- Fechando a câmera no iPad, o iPhone mostra "A câmera encerrou a transmissão"?
- Desligando o Wi-Fi do iPad, o iPhone mostra **"Conexão perdida"**? (Pode levar alguns
  segundos; o heartbeat próprio vem depois.) Ele tenta reconectar sozinho em 5 s, 10 s e
  depois a cada 30 s. Religando o Wi-Fi do iPad, o vídeo deve voltar sem tocar em nada.
- Se a câmera for reaberta (PIN novo), o monitor para de tentar e pede para conferir o PIN.
- A tela do iPad fica acesa enquanto está no modo câmera?

## Se algo der errado

| Sintoma | O que verificar |
| --- | --- |
| "Câmera não encontrada" | Os dois no mesmo Wi-Fi? Rede de convidados costuma isolar os aparelhos. |
| Conecta mas o vídeo não aparece | Anote se o iPad chega a mostrar "Transmitindo". Copie os logs dos dois terminais. |
| "Não foi possível abrir a câmera" | *Ajustes > LullCam*: libere câmera e microfone. |
| iPhone não pede acesso à rede local | *Ajustes > Privacidade > Rede Local*: libere o LullCam. |
