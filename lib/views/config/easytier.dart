import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
      final settings = await ref
          .read(systemActionProvider.notifier)
          .getEasyTier();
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

  Future<void> _acceptRoutes(bool value) async {
    try {
      await ref
          .read(systemActionProvider.notifier)
          .acceptEasyTierSubnets(value);
      if (mounted) await _refresh();
    } on PlatformException {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _toggle(bool enabled) async {
    final settings = _settings!;
    if (enabled && (settings['network'] as String).isEmpty) {
      await _edit(enabled: true);
      return;
    }
    try {
      await ref
          .read(systemActionProvider.notifier)
          .saveEasyTier(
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

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final settings = _settings;
    final enabled = settings?['enabled'] == true;
    final status = switch (settings?['status']) {
      'connected' => l.connected,
      'waiting' => l.tailnetEmpty,
      'vpn' => l.easyTierVpn,
      'starting' => l.connecting,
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
                  title: Text(l.acceptSubnetRoutes),
                  subtitle: const Text(
                    '10.0.0.0/8 · 172.16.0.0/12 · 192.168.0.0/16',
                  ),
                  trailing: Switch(
                    value: settings['acceptRoutes'] == true,
                    onChanged: _acceptRoutes,
                  ),
                ),
              ],
            ),
          if (settings?['address'] case final String address
              when enabled && address.isNotEmpty)
            generateSection(
              title: l.tailnetThisDevice,
              items: [
                ListItem(
                  title: Text(l.ipAddress),
                  subtitle: Text(address),
                  onTap: () => dialogs.copy(address),
                ),
              ],
            ),
          if (settings?['peers'] case final List<Object?> peers
              when enabled && peers.isNotEmpty)
            generateSection(
              title: l.peerInfo,
              items: [
                for (final peer in peers.whereType<Map<Object?, Object?>>())
                  if (peer case {
                    'name': final String name,
                    'address': final String ip,
                  })
                    ListItem(
                      title: Text(name.isEmpty ? 'EasyTier' : name),
                      subtitle: Text(
                        [
                          ip,
                          if (peer['routes'] case final String routes
                              when routes.isNotEmpty)
                            routes,
                        ].join('\n'),
                      ),
                      onTap: () => dialogs.copy(ip),
                    ),
              ],
            ),
        ],
      ),
    );
  }
}

class _EasyTierForm extends ConsumerStatefulWidget {
  const _EasyTierForm({required this.enabled, required this.settings});

  final bool enabled;
  final Map<String, Object?> settings;

  @override
  ConsumerState<_EasyTierForm> createState() => _EasyTierFormState();
}

class _EasyTierFormState extends ConsumerState<_EasyTierForm> {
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
      await ref
          .read(systemActionProvider.notifier)
          .saveEasyTier(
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
