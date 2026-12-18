# LullCam

> Nome: *lullaby* (canção de ninar) + *cam*.

Babá eletrônica open source: um aparelho vira **câmera** (fica no quarto do bebê) e outro vira **monitor** (fica com os pais). Vídeo e áudio ao vivo, alerta quando o bebê faz barulho. Simples, privado, sem nuvem.

## Princípios

- **Simplicidade acima de tudo.** Se uma funcionalidade não ajuda um pai cansado às 3h da manhã, não entra na v1.
- **Privacidade.** Nenhum dado sai da rede local na v1. Sem contas, sem analytics, sem servidores de terceiros.
- **Confiabilidade.** Perder a conexão sem avisar é o pior bug possível. O monitor sempre deve deixar claro se está conectado ou não.
- **Android e iOS são cidadãos de primeira classe**, incluindo conexão entre plataformas diferentes (Android ↔ iOS).

## Stack

- **Flutter** (Dart), um código para Android e iOS. O template atual do Flutter traz os widgets Material no pacote `material_ui` (`package:material_ui/material_ui.dart`); use esse import na UI
- **flutter_webrtc**: vídeo, áudio e data channel P2P (DTLS-SRTP já criptografa a mídia)
- **bonsoir**: descoberta na rede local via mDNS/Bonjour
- **qr_flutter** e **mobile_scanner**: pareamento por QR code
- **flutter_secure_storage**: guarda os segredos de pareamento no Keychain (iOS) e no Keystore (Android)
- **crypto** (equipe do Dart): HMAC-SHA256 para provar o segredo de pareamento sem enviá-lo
- **wakelock_plus**: impedir o bloqueio de tela no aparelho câmera
- **just_audio**: toca os alertas do monitor (barulho e conexão perdida), a partir dos WAVs em `assets/sounds/` (gerados por `tool/generate_alert_sounds.dart`). Escolhido porque, com a gestão automática de sessão desligada, não mexe na sessão de áudio do iOS, que é do WebRTC. O `audioplayers` foi descartado porque ativa e desativa a sessão sozinho e cortaria o áudio do bebê

Antes de adicionar qualquer outra dependência, justifique a escolha.

## Arquitetura (v1: só rede local)

```
[Câmera]                                   [Monitor]
 - captura câmera + microfone               - descobre câmeras via mDNS
 - servidor de sinalização local            - conecta na sinalização com o PIN
   (WebSocket em dart:io)                   - recebe vídeo + áudio
 - anuncia _lullcam._tcp via mDNS           - toca alerta ao receber evento de som
 - mede nível de áudio e envia
   eventos pelo data channel
            \_______ WebRTC P2P (mesmo Wi-Fi) _______/
```

### Pareamento

1. A câmera inicia um servidor WebSocket numa porta livre e anuncia o serviço `_lullcam._tcp` via mDNS, com o nome do aparelho (ex.: "Quarto do bebê").
2. A câmera exibe um **PIN de 6 dígitos** e um **QR code** com `lullcam://<ip>:<porta>?pin=<pin>&id=<cameraId>`.
3. O monitor encontra a câmera de duas formas:
   - **Padrão:** lista de câmeras encontradas via mDNS e, em seguida, digitação do PIN
   - **Alternativa:** leitura do QR code (útil quando o roteador bloqueia mDNS ou isola clientes)
4. Com o PIN validado, os dois trocam offer, answer e ICE candidates pelo WebSocket, e a mídia passa a trafegar direto via WebRTC.
5. Sem STUN e sem TURN na v1: só candidatos de host na rede local.
6. **Pareamento único:** o PIN só é usado na primeira vez. A câmera entrega um segredo que os dois guardam; depois disso o monitor reconecta com uma prova HMAC, mesmo com PIN, IP ou porta novos (detalhes em `docs/signaling.md`).

### Detecção de som

- A câmera mede o nível de áudio do microfone local (por exemplo, `audioLevel` do `getStats` do WebRTC ou o RMS do PCM).
- Quando o nível passa do limiar ajustável por mais de N ms, a câmera envia `{"type":"sound","level":x}` pelo data channel.
- O monitor vibra ou toca um alerta, mesmo com o vídeo desligado.
- O limiar e o tempo mínimo são configuráveis no monitor e enviados para a câmera.

### Heartbeat

- Ping/pong pelo data channel a cada 2 s. Sem resposta por 6 s, o monitor mostra **"Conexão perdida"** em destaque, toca um alerta e tenta reconectar automaticamente.

## Escopo da v1

- [x] Tela inicial: escolher "Câmera" ou "Monitor"
- [x] Permissões de câmera, microfone e rede local
- [x] Preview local da câmera
- [x] Descoberta via mDNS + PIN
- [x] Pareamento por QR code (ainda não testado em aparelho)
- [x] Pareamento único: segredo guardado nos dois lados, reconexão sem PIN e "Esquecer" nos dois lados
- [x] Stream de vídeo + áudio via WebRTC
- [x] Reconexão automática depois de "Conexão perdida"
- [ ] Botão para desligar o vídeo e manter só o áudio (economiza bateria)
- [x] Detecção de som com alerta no monitor (som, vibração e sensibilidade ajustável)
- [x] Heartbeat e aviso de conexão perdida (com alarme que repete até reconectar ou silenciar)
- [ ] Câmera com tela escurecida e sem bloqueio automático
- [x] Monitor ouvindo o áudio em segundo plano, com alertas tocando com a tela bloqueada e no silencioso (ainda não testado em aparelho)
- [x] Tema escuro como padrão

**Fora da v1:** acesso pela internet/4G, servidor, contas, gravação, áudio do monitor para a câmera (talkback), vários monitores ao mesmo tempo.

## Notas de plataforma

### iOS

- `Info.plist` precisa de:
  - `NSCameraUsageDescription`
  - `NSMicrophoneUsageDescription`
  - `NSLocalNetworkUsageDescription`
  - `NSBonjourServices` contendo `_lullcam._tcp`. **Sem isso a descoberta mDNS falha em silêncio.**
  - `UIBackgroundModes` com `audio` (para o monitor continuar tocando o áudio com a tela bloqueada)
- O iOS **não permite usar a câmera em segundo plano**. O aparelho câmera fica com o app aberto, a tela escurecida e o bloqueio automático desativado (`wakelock_plus`).
- A sessão de áudio do monitor precisa continuar ativa para tocar em segundo plano e com o modo silencioso ativado. Ela usa `playAndRecord` (a categoria que o WebRTC espera, e que também ignora a chave de silêncio) com `defaultToSpeaker`, e não `playback`, para não arriscar que o áudio do WebRTC falhe ao iniciar; o microfone não é usado no monitor.
- O monitor em segundo plano fica em `AppDelegate.swift` (`MonitorBackground`, canal `io.github.lgrdcmt.lullcam/monitor_background`): enquanto o monitor está ligado, a sessão fica ativa com `defaultToSpeaker` e `mixWithOthers`, um loop silencioso mantém o app acordado mesmo sem o áudio do WebRTC (por exemplo em "Conexão perdida") e o flutter_webrtc deixa de gerenciar a sessão, porque ele a desativa quando a peer connection fecha. Ao sair, a configuração padrão do WebRTC (modo `voiceChat`) volta, para o modo câmera.
- Durante o desenvolvimento a assinatura usa Apple ID gratuito, então o app expira a cada 7 dias e precisa ser reinstalado.

### Android

- Permissões: `CAMERA`, `RECORD_AUDIO`, `INTERNET`, `ACCESS_NETWORK_STATE`, `ACCESS_WIFI_STATE`, `CHANGE_WIFI_MULTICAST_STATE` (mDNS), `POST_NOTIFICATIONS`, `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_CAMERA`, `FOREGROUND_SERVICE_MICROPHONE`, `FOREGROUND_SERVICE_MEDIA_PLAYBACK`
- A câmera roda como *foreground service* do tipo `camera|microphone`, com notificação persistente.
- O monitor roda como *foreground service* do tipo `mediaPlayback` para manter o áudio em segundo plano (`MonitorService.kt`, com notificação "Monitor ligado", wake lock parcial e trava de Wi-Fi). Ele liga na primeira tentativa de conexão e desliga em Desconectar, Voltar ou ao sair do monitor.
- Alguns fabricantes matam apps em segundo plano de forma agressiva. Como desativar a otimização de bateria para o LullCam: `docs/testing-on-devices.md`.

### Mídia

- Padrão: 640x480 (ou 480p) a 15 fps. Isso basta para um bebê dormindo e evita aquecimento.
- O áudio tem prioridade sobre o vídeo. Se a rede piorar, reduza o vídeo antes do áudio.

## Aparelhos de teste

- **iPad**: câmera
- **iPhone**: monitor
- **Tablet Android**: entra depois, para testar Android ↔ iOS
- O emulador Android pode usar a webcam do Mac como câmera. O simulador do iOS não tem câmera e só serve como monitor.

## Comandos

```bash
flutter devices                 # lista os aparelhos conectados
flutter run -d <device-id>      # roda em um aparelho específico
flutter analyze                 # análise estática (deve passar sem avisos)
flutter test                    # testes
dart format .                   # formatação
```

Para testar a conexão, rode o app nos dois aparelhos ao mesmo tempo, em terminais separados.

## Convenções

- Código, identificadores e commits em **inglês**. Documentação voltada ao usuário em **português e inglês**.
- Commits no formato Conventional Commits (`feat:`, `fix:`, `docs:`...).
- Estrutura sugerida:
  ```
  lib/
    main.dart
    app/            # tema, rotas
    features/
      camera/       # modo câmera
      monitor/      # modo monitor
      pairing/      # mDNS, PIN, QR
    core/
      signaling/    # servidor e cliente WebSocket
      webrtc/       # criação de peer connection, tracks, data channel
      audio/        # detecção de som
  ```
- Lógica de sinalização e de detecção de som separada da UI, para poder ser testada sem aparelho.
- `flutter analyze` sem avisos antes de cada commit.

## Roadmap

- **v1:** P2P na rede local, Android + iOS, sem servidor
- **v2:** servidor opcional em Docker e app para o **Umbrel** (também roda em CasaOS, Start9 ou Raspberry Pi). Sinalização + repasse de mídia (MediaMTX, go2rtc ou LiveKit), vários monitores ao mesmo tempo, visualizador web e acesso remoto via Tailscale. Se o servidor não responder, o app cai de volta para P2P local.
- **v3:** gravação de eventos de som, histórico de sono e integração com Home Assistant

## Decisões tomadas

- Licença: **GPLv3**
- Identificador do app (bundle id / applicationId): `io.github.lgrdcmt.lullcam`
