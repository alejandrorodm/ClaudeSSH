import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/app_theme.dart';
import '../../core/updates/release_feed.dart';

/// Shows the installed build next to the newest APKs on GitHub Releases —
/// the rolling build CI makes from every push to main, and the latest
/// versioned release — and downloads either one through the browser, which
/// hands the APK to Android's installer.
class UpdatesPage extends StatefulWidget {
  const UpdatesPage({super.key, this.loadFeed, this.installed});

  /// Overrides the GitHub request (tests).
  final Future<ReleaseFeed> Function()? loadFeed;

  /// Overrides the running build's identity (tests).
  final InstalledBuild? installed;

  @override
  State<UpdatesPage> createState() => _UpdatesPageState();
}

class _UpdatesPageState extends State<UpdatesPage> {
  late Future<ReleaseFeed> _feed = _load();
  late final Future<InstalledBuild> _installed = widget.installed != null
      ? Future.value(widget.installed)
      : PackageInfo.fromPlatform().then(
          (info) => InstalledBuild(
            version: info.version,
            commit: InstalledBuild.stampedCommit,
          ),
        );

  Future<ReleaseFeed> _load() => (widget.loadFeed ?? ReleaseClient().fetch)();

  void _refresh() => setState(() => _feed = _load());

  Future<void> _open(Uri url) async {
    final opened = await launchUrl(url, mode: LaunchMode.externalApplication);
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No app on this phone can open the link')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Updates'),
        actions: [
          IconButton(
            tooltip: 'Check again',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _refresh,
          ),
          const SizedBox(width: AppSpacing.xs),
        ],
      ),
      body: FutureBuilder<InstalledBuild>(
        future: _installed,
        builder: (context, installedSnapshot) {
          final installed = installedSnapshot.data;
          return FutureBuilder<ReleaseFeed>(
            future: _feed,
            builder: (context, snapshot) {
              final waiting =
                  snapshot.connectionState != ConnectionState.done ||
                  installed == null;
              return ListView(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.lg,
                  AppSpacing.lg,
                  AppSpacing.xxl,
                ),
                children: [
                  if (installed != null) _InstalledCard(installed: installed),
                  if (waiting)
                    const Padding(
                      padding: EdgeInsets.only(top: AppSpacing.xxl),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (snapshot.hasError)
                    _ErrorState(error: snapshot.error!, onRetry: _refresh)
                  else ...[
                    const _GroupLabel('Main branch'),
                    _ReleaseCard(
                      release: snapshot.data!.latestBuild,
                      installed: installed,
                      emptyText: 'No build from main has been published yet.',
                      onDownload: _open,
                    ),
                    const _GroupLabel('Latest release'),
                    _ReleaseCard(
                      release: snapshot.data!.latestRelease,
                      installed: installed,
                      emptyText: 'No versioned release has been published.',
                      onDownload: _open,
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    Text(
                      'The APK downloads in your browser. Open it from the '
                      'notification to install; Android asks once to allow '
                      'installs from that browser.',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.sm,
                          ),
                        ),
                        onPressed: () => _open(
                          Uri.https(
                            'github.com',
                            '/$releaseRepository/releases',
                          ),
                        ),
                        icon: const Icon(Icons.open_in_new_rounded, size: 18),
                        label: const Text('All releases on GitHub'),
                      ),
                    ),
                  ],
                ],
              );
            },
          );
        },
      ),
    );
  }
}

class _InstalledCard extends StatelessWidget {
  const _InstalledCard({required this.installed});

  final InstalledBuild installed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final mono = AppTypography.mono(theme.textTheme.bodyMedium);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Installed',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'v${installed.version}',
                    style: AppTypography.mono(theme.textTheme.titleLarge),
                  ),
                ],
              ),
            ),
            Text(
              installed.shortCommit ?? 'local build',
              style: mono?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReleaseCard extends StatelessWidget {
  const _ReleaseCard({
    required this.release,
    required this.installed,
    required this.emptyText,
    required this.onDownload,
  });

  final AppRelease? release;
  final InstalledBuild installed;
  final String emptyText;
  final ValueChanged<Uri> onDownload;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final release = this.release;
    if (release == null) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Text(
            emptyText,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }

    final status = installed.statusOf(release);
    final title = release.isRollingBuild
        ? 'Build ${release.shortCommit ?? ''}'.trim()
        : release.tag;
    final details = [
      _relativeDate(release.builtAt),
      if (release.apkSize > 0) _megabytes(release.apkSize),
    ].join(' · ');
    final download = status == UpdateStatus.available
        ? FilledButton.icon(
            onPressed: () => onDownload(release.apkUrl),
            icon: const Icon(Icons.download_rounded, size: 20),
            label: const Text('Download APK'),
          )
        : OutlinedButton.icon(
            onPressed: () => onDownload(release.apkUrl),
            icon: const Icon(Icons.download_rounded, size: 20),
            label: Text(
              status == UpdateStatus.installed ? 'Reinstall' : 'Download APK',
            ),
          );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: AppTypography.mono(theme.textTheme.titleMedium)
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                _StatusTag(status: status),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              details,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            if (release.notes.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              Text(
                release.notes,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            download,
          ],
        ),
      ),
    );
  }
}

/// Small bordered label: "Installed", "New", "Older".
class _StatusTag extends StatelessWidget {
  const _StatusTag({required this.status});

  final UpdateStatus status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final (label, color) = switch (status) {
      UpdateStatus.available => ('New', AppTheme.live),
      UpdateStatus.installed => ('Installed', scheme.onSurfaceVariant),
      UpdateStatus.older => ('Older', scheme.onSurfaceVariant),
      UpdateStatus.unknown => (null, scheme.onSurfaceVariant),
    };
    if (label == null) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        borderRadius: const BorderRadius.all(AppRadius.sm),
        border: Border.all(color: color.withValues(alpha: 0.6)),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelMedium?.copyWith(color: color),
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final message = error is Exception || error is Error
        ? error.toString().replaceFirst(RegExp(r'^\w+Exception: '), '')
        : '$error';
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xxl),
      child: Column(
        children: [
          Icon(
            Icons.cloud_off_rounded,
            size: 28,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: AppSpacing.md),
          Text("Couldn't reach GitHub", style: theme.textTheme.titleMedium),
          const SizedBox(height: AppSpacing.xs),
          Text(
            message,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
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

String _megabytes(int bytes) =>
    '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String _relativeDate(DateTime at) {
  final local = at.toLocal();
  final age = DateTime.now().difference(local);
  if (age.inMinutes < 1) return 'Just now';
  if (age.inHours < 1) return '${age.inMinutes} min ago';
  if (age.inDays < 1) return '${age.inHours} h ago';
  if (age.inDays < 7) {
    return age.inDays == 1 ? 'Yesterday' : '${age.inDays} days ago';
  }
  return '${local.day} ${_months[local.month - 1]} ${local.year}';
}
