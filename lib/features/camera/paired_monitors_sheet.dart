import 'package:material_ui/material_ui.dart';

import '../../core/pairing/camera_pairings.dart';
import '../pairing/forget_dialog.dart';

/// Lists the monitors paired with this camera, each with "Esquecer".
///
/// [onForget] runs after a monitor is forgotten, e.g. to drop it if it is
/// connected right now.
Future<void> showPairedMonitorsSheet(
  BuildContext context, {
  required CameraPairings pairings,
  required void Function(PairedMonitor monitor) onForget,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (context) => StatefulBuilder(
      builder: (context, setSheetState) {
        final textTheme = Theme.of(context).textTheme;
        final monitors = pairings.monitors;
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.only(bottom: 16),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text('Monitores pareados', style: textTheme.titleLarge),
              ),
              const SizedBox(height: 8),
              if (monitors.isEmpty)
                const ListTile(
                  title: Text('Nenhum monitor pareado ainda.'),
                  subtitle: Text(
                    'No monitor, leia o QR code ou digite o PIN desta tela.',
                  ),
                ),
              for (final monitor in monitors)
                ListTile(
                  leading: const Icon(Icons.phone_iphone),
                  title: Text(monitor.name),
                  subtitle: Text('Pareado em ${_date(monitor.pairedAt)}'),
                  trailing: TextButton(
                    key: Key('forget-monitor-${monitor.id}'),
                    onPressed: () async {
                      final confirmed = await confirmForget(
                        context,
                        name: monitor.name,
                        otherSide: 'monitor',
                      );
                      if (!confirmed) return;
                      await pairings.forget(monitor.id);
                      onForget(monitor);
                      setSheetState(() {});
                    },
                    child: const Text('Esquecer'),
                  ),
                ),
            ],
          ),
        );
      },
    ),
  );
}

String _date(DateTime at) {
  final local = at.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(local.day)}/${two(local.month)}/${local.year}';
}
