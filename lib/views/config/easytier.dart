import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/plugins/app.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

Future<void> _saveEasyTier({
  required bool enabled,
  required String network,
  required String secret,
  required String peer,
}) => app!.methodChannel.invokeMethod<void>('saveEasyTier', {
  'enabled': enabled,
  'network': network,
  'secret': secret,
  'peer': peer,
});

class EasyTierView extends ConsumerStatefulWidget {
  const EasyTierView({super.key});

  @override
  ConsumerState<EasyTierView> createState() => _EasyTierViewState();
}

class _EasyTierViewState extends ConsumerState<EasyTierView> {
  Map<String, Object?>? _settings;
  Timer? _poll;
  bool _loading = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
    _poll = Timer.periodic(const Duration(seconds: 2), (_) => _refresh());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_loading) return;
    _loading = true;
    try {
      final settings = await app!.methodChannel
          .invokeMapMethod<String, Object?>('getEasyTier');
      if (mounted) {
        setState(() {
          _settings = settings;
          _failed = false;
        });
      }
    } on PlatformException {
      if (mounted) setState(() => _failed = true);
    } finally {
      _loading = false;
    }
  }

  Future<void> _edit({required bool enabled}) async {
    final settings = _settings!;
    await showFormSheet<void>(
      context: context,
      builder: (_) => _EasyTierForm(enabled: enabled, settings: settings),
    );
    if (mounted) await _refresh();
  }

  Future<void> _toggle(bool enabled) async {
    final settings = _settings!;
    if (enabled && (settings['network'] as String).isEmpty) {
      await _edit(enabled: true);
      return;
    }
    try {
      await _saveEasyTier(
        enabled: enabled,
        network: settings['network'] as String,
        secret: settings['secret'] as String,
        peer: settings['peer'] as String,
      );
      await _refresh();
    } on PlatformException {
      if (mounted) {
        await dialogs.showAlert(
          message: TextSpan(text: context.appLocalizations.easyTierInvalid),
        );
      }
    }
  }

  Future<void> _addProxy(Map<Object?, Object?> definition) async {
    final l = context.appLocalizations;
    final proxies = await ref.read(customProxiesProvider.future);
    if (!mounted) return;
    final existing = proxies.where((proxy) => proxy.name == 'EasyTier');
    if (existing.isNotEmpty) {
      await dialogs.showAlert(message: TextSpan(text: l.existsTip('EasyTier')));
      return;
    }
    ref
        .read(customProxiesProvider.notifier)
        .put(CustomProxy.fromDefinition(definition));
    unawaited(
      ref.read(clashProvidersActionProvider.notifier).applyIfProxiesNamed({
        'EasyTier',
      }),
    );
    await app!.tip(l.addedToLocalProxies('EasyTier'));
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final settings = _settings;
    final enabled = settings?['enabled'] == true;
    final status = switch (settings?['status']) {
      'running' => l.running,
      'starting' => l.coreStarting,
      'failed' => l.initFailed,
      _ => l.notRunning,
    };
    return Scaffold(
      title: 'EasyTier',
      isLoading: settings == null && !_failed,
      body: ListView(
        padding: context.listInsets.page().copyWith(
          top: context.sectionsTopPadding,
        ),
        children: [
          if (_failed)
            generateSection(
              items: [ListItem(title: Text(l.retry), onTap: _refresh)],
            )
          else if (settings != null)
            generateSection(
              footer: l.easyTierRouting,
              items: [
                ListItem(
                  title: Text(l.enabled),
                  subtitle: Text(enabled ? status : l.disabled),
                  trailing: Switch(value: enabled, onChanged: _toggle),
                ),
                ListItem(
                  title: Text(l.network),
                  subtitle: Text(settings['network'] as String),
                  onTap: () => _edit(enabled: enabled),
                ),
                ListItem(
                  title: Text(l.addToLocalProxies),
                  onTap: () =>
                      _addProxy(settings['proxy'] as Map<Object?, Object?>),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _EasyTierForm extends StatefulWidget {
  const _EasyTierForm({required this.enabled, required this.settings});

  final bool enabled;
  final Map<String, Object?> settings;

  @override
  State<_EasyTierForm> createState() => _EasyTierFormState();
}

class _EasyTierFormState extends State<_EasyTierForm> {
  late final _network = TextEditingController(
    text: widget.settings['network'] as String,
  );
  late final _secret = TextEditingController(
    text: widget.settings['secret'] as String,
  );
  late final _peer = TextEditingController(
    text: widget.settings['peer'] as String,
  );
  bool _invalid = false;
  bool _saving = false;

  Future<void> _save() async {
    if (_saving) return;
    final network = _network.text.trim();
    final peer = _peer.text.trim();
    final uri = Uri.tryParse(peer);
    if (network.isEmpty ||
        _secret.text.isEmpty ||
        uri == null ||
        uri.host.isEmpty ||
        !const {'tcp', 'udp', 'quic', 'ws', 'wss'}.contains(uri.scheme)) {
      setState(() => _invalid = true);
      return;
    }
    _saving = true;
    try {
      await _saveEasyTier(
        enabled: widget.enabled,
        network: network,
        secret: _secret.text,
        peer: peer,
      );
      if (mounted) Navigator.of(context).pop();
    } on PlatformException {
      if (mounted) setState(() => _invalid = true);
    } finally {
      _saving = false;
    }
  }

  @override
  void dispose() {
    _network.dispose();
    _secret.dispose();
    _peer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    return FormPage(
      title: 'EasyTier',
      onSave: _save,
      error: _invalid ? l.easyTierInvalid : null,
      children: [
        generateSection(
          items: [
            FormRow(
              title: l.networkName,
              trailing: FormRowTextField(controller: _network),
            ),
            FormRow(
              title: l.networkSecret,
              trailing: FormRowSecretTextField(controller: _secret),
            ),
            FormRow(
              title: l.server,
              trailing: FormRowTextField(
                controller: _peer,
                keyboardType: TextInputType.url,
                hintText: 'tcp://host:11010',
                autocorrect: false,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
