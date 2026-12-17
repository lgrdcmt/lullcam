import 'package:material_ui/material_ui.dart';

import '../../core/signaling/pin.dart';
import 'camera_address.dart';

/// Asks for the PIN shown on the camera [cameraName]. Null if cancelled.
Future<String?> askPin(BuildContext context, {required String cameraName}) {
  return showDialog<String>(
    context: context,
    builder: (context) => _PinDialog(cameraName: cameraName),
  );
}

class _PinDialog extends StatefulWidget {
  const _PinDialog({required this.cameraName});

  final String cameraName;

  @override
  State<_PinDialog> createState() => _PinDialogState();
}

class _PinDialogState extends State<_PinDialog> {
  final _formKey = GlobalKey<FormState>();
  final _pin = TextEditingController();

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  void _submit() {
    if (_formKey.currentState?.validate() ?? false) {
      Navigator.of(context).pop(_pin.text.trim());
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Parear com "${widget.cameraName}"'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Digite o PIN que aparece na tela da câmera.'),
            const SizedBox(height: 16),
            TextFormField(
              key: const Key('pair-pin'),
              controller: _pin,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'PIN',
                border: OutlineInputBorder(),
              ),
              keyboardType: TextInputType.number,
              maxLength: pinLength,
              onFieldSubmitted: (_) => _submit(),
              validator: _validatePin,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const Key('pair-submit'),
          onPressed: _submit,
          child: const Text('Parear'),
        ),
      ],
    );
  }
}

/// Address and PIN typed by hand.
typedef ManualPairing = ({CameraAddress address, String pin});

/// Asks for the camera's address and PIN, for when neither mDNS nor the QR
/// code work. Null if cancelled.
Future<ManualPairing?> askAddressAndPin(BuildContext context) {
  return showDialog<ManualPairing>(
    context: context,
    builder: (context) => const _ManualDialog(),
  );
}

class _ManualDialog extends StatefulWidget {
  const _ManualDialog();

  @override
  State<_ManualDialog> createState() => _ManualDialogState();
}

class _ManualDialogState extends State<_ManualDialog> {
  final _formKey = GlobalKey<FormState>();
  final _address = TextEditingController();
  final _pin = TextEditingController();

  @override
  void dispose() {
    _address.dispose();
    _pin.dispose();
    super.dispose();
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final address = parseCameraAddress(_address.text);
    if (address == null) return;
    Navigator.of(context).pop((address: address, pin: _pin.text.trim()));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Digitar endereço'),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Digite o endereço e o PIN que aparecem na tela da câmera. '
                'Só é preciso na primeira vez.',
              ),
              const SizedBox(height: 16),
              TextFormField(
                key: const Key('monitor-address'),
                controller: _address,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Endereço',
                  hintText: '192.168.0.10:54321',
                  border: OutlineInputBorder(),
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                autocorrect: false,
                validator: (value) => parseCameraAddress(value ?? '') == null
                    ? 'Use o formato 192.168.0.10:54321'
                    : null,
              ),
              const SizedBox(height: 16),
              TextFormField(
                key: const Key('monitor-pin'),
                controller: _pin,
                decoration: const InputDecoration(
                  labelText: 'PIN',
                  border: OutlineInputBorder(),
                ),
                keyboardType: TextInputType.number,
                maxLength: pinLength,
                onFieldSubmitted: (_) => _submit(),
                validator: _validatePin,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const Key('monitor-connect'),
          onPressed: _submit,
          child: const Text('Parear'),
        ),
      ],
    );
  }
}

String? _validatePin(String? value) => isValidPinFormat(value?.trim() ?? '')
    ? null
    : 'O PIN tem $pinLength dígitos';
