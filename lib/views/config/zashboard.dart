import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/plugins/app.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class ZashboardEntry extends ConsumerWidget {
  const ZashboardEntry({super.key});

  Future<void> _open(BuildContext context, WidgetRef ref) async {
    final l = context.appLocalizations;
    final config = ref.read(patchClashConfigProvider);
    if (config.externalController == ExternalControllerStatus.open &&
        config.secret.isNotEmpty) {
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 2);
      try {
        final request = await client.getUrl(
          Uri.http(ExternalControllerStatus.open.value, '/version'),
        );
        request.headers.set(
          HttpHeaders.authorizationHeader,
          'Bearer ${config.secret}',
        );
        final response = await request.close().timeout(
          const Duration(seconds: 2),
        );
        final body = await response
            .transform(utf8.decoder)
            .join()
            .timeout(const Duration(seconds: 2));
        if (response.statusCode == HttpStatus.ok &&
            (jsonDecode(body) as Map)['version'] is String) {
          if (context.mounted) {
            await app!.methodChannel.invokeMethod<void>(
              'openZashboard',
              config.secret,
            );
          }
          return;
        }
      } on Exception {
        // The controller can close between reading its settings and connecting.
      } finally {
        client.close(force: true);
      }
    }
    if (context.mounted) {
      await dialogs.showAlert(
        title: 'Zashboard',
        message: TextSpan(text: l.zashboardControllerUnavailable),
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
