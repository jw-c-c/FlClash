import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class ZashboardEntry extends ConsumerWidget {
  const ZashboardEntry({super.key});

  Future<void> _open(BuildContext context, WidgetRef ref) async {
    final opened = await ref
        .read(systemActionProvider.notifier)
        .openZashboard();
    if (!opened && context.mounted) {
      await dialogs.showAlert(
        title: 'Zashboard',
        message: TextSpan(
          text: context.appLocalizations.zashboardControllerUnavailable,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ListItem(
      title: const Text('Zashboard'),
      leading: const GlyphIcon(AppGlyphs.computer),
      onTap: () => _open(context, ref),
    );
  }
}
