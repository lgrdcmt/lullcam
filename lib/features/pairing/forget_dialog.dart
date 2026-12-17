import 'package:material_ui/material_ui.dart';

/// Asks before forgetting a paired device. [otherSide] is "monitor" or
/// "câmera".
Future<bool> confirmForget(
  BuildContext context, {
  required String name,
  required String otherSide,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('Esquecer "$name"?'),
      content: Text(
        'Para conectar de novo, será preciso parear com o QR code ou o PIN. '
        'Se este $otherSide estiver conectado agora, ele será desconectado.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const Key('confirm-forget'),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Esquecer'),
        ),
      ],
    ),
  );
  return result ?? false;
}
