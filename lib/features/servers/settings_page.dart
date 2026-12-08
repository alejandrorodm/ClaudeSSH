import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../core/storage/server_repository.dart';
import '../../core/theme/app_theme.dart';
import '../../core/updates/release_feed.dart';
import '../updates/updates_page.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.repository});

  final ServerRepository repository;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _auth = LocalAuthentication();
  late bool _enabled = widget.repository.biometricLockEnabled();
  bool? _supported;
  bool _busy = false;
  String? _version;

  @override
  void initState() {
    super.initState();
    _auth.isDeviceSupported().then((supported) {
      if (mounted) setState(() => _supported = supported);
    });
    PackageInfo.fromPlatform().then((info) {
      if (mounted) {
        final commit = InstalledBuild.stampedCommit;
        setState(
          () => _version = [
            '${info.version} (${info.buildNumber})',
            if (commit.isNotEmpty)
              commit.substring(0, commit.length.clamp(0, 7)),
          ].join(' · '),
        );
      }
    });
  }

  Future<void> _toggle(bool next) async {
    if (!next) {
      setState(() => _enabled = false);
      await widget.repository.setBiometricLockEnabled(false);
      return;
    }

    // Turning it on must prove it actually works first, so the toggle can
    // never leave the user locked out of their own app.
    setState(() => _busy = true);
    try {
      final ok = await _auth.authenticate(
        localizedReason: 'Confirm to require this on app launch',
      );
      if (!mounted) return;
      if (ok) {
        setState(() => _enabled = true);
        await widget.repository.setBiometricLockEnabled(true);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Not enabled: authentication failed')),
        );
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Not enabled: $error')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final supported = _supported;
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.sm,
          AppSpacing.lg,
          AppSpacing.xl,
        ),
        children: [
          const _GroupLabel('Security'),
          Card(
            child: SwitchListTile(
              secondary: const Icon(Icons.fingerprint_rounded),
              title: const Text('Require unlock on launch'),
              subtitle: Text(
                supported == false
                    ? 'Not available: set up a screen lock on this device first'
                    : 'Biometrics or your device PIN/pattern, asked once on cold start',
              ),
              value: _enabled,
              onChanged: (supported == false || _busy) ? null : _toggle,
            ),
          ),
          const _GroupLabel('About'),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.system_update_outlined),
                  title: const Text('Updates'),
                  subtitle: const Text('Latest APKs from GitHub'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const UpdatesPage(),
                    ),
                  ),
                ),
                const Divider(indent: 56),
                ListTile(
                  leading: const Icon(Icons.info_outline_rounded),
                  title: const Text('Version'),
                  subtitle: Text(
                    _version ?? '…',
                    style:
                        AppTypography.mono(
                          Theme.of(context).textTheme.bodyMedium,
                        )?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _GroupLabel extends StatelessWidget {
  const _GroupLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xs,
        AppSpacing.xl,
        AppSpacing.xs,
        AppSpacing.sm,
      ),
      child: Text(
        label,
        style: theme.textTheme.labelMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
