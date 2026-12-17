import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:material_ui/material_ui.dart';

import 'app/app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Must run before the first peer connection: the audio setup is global.
  //
  // Bypass the platform's voice processing (on iOS the VPIO unit, with its
  // own gain control and noise suppression). It is made for calls: it lowers
  // the microphone gain after a loud sound, which hid the next cries from the
  // sound detector, and it softens quiet sounds the parents want to hear.
  // There is no talkback in v1, so echo cancellation is not needed.
  try {
    await WebRTC.initialize(options: {'bypassVoiceProcessing': true});
  } on Object {
    // Without it WebRTC still works, with the default audio processing.
  }
  runApp(const LullCamApp());
}
