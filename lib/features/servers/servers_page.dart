import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/remote/folder_label.dart';
import '../../core/theme/app_theme.dart';
import '../../main.dart';
import '../workspace/workspace_page.dart';
import 'server_form_page.dart';
import 'server_profile.dart';
import 'settings_page.dart';

/// One favorite folder shortcut on the home screen, resolved across every
/// saved server.
class _FavoriteEntry {
  const _FavoriteEntry(this.server, this.path);

  final ServerProfile server;
  final String path;
}

class ServersPage extends StatefulWidget {
  const ServersPage({super.key});

  @override
  State<ServersPage> createState() => _ServersPageState();
}

class _ServersPageState extends State<ServersPage> {
  Future<List<ServerProfile>>? _servers;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _servers ??= _load();
  }

  Future<List<ServerProfile>> _load() {
    return AppServices.of(context).repository.loadAll();
  }

  void _reload() => setState(() => _servers = _load());

  Future<void> _openForm({
    ServerProfile? existing,
    ServerProfile? template,
  }) async {
    final services = AppServices.of(context);
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ServerFormPage(
          existing: existing,
          template: template,
          repository: services.repository,
        ),
      ),
    );
    _reload();
  }

  void _openChat(ServerProfile profile, {String? initialDirectory}) {
    final services = AppServices.of(context);
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => WorkspacePage(
          profile: profile,
          repository: services.repository,
          gateway: services.gateway,
          initialDirectory: initialDirectory,
        ),
      ),
    );
  }

  List<_FavoriteEntry> _favoriteEntries(List<ServerProfile> servers) {
    final repository = AppServices.of(context).repository;
    return [
      for (final server in servers)
        for (final path in repository.favoriteFolders(server.id))
          _FavoriteEntry(server, path),
    ];
  }

  Future<void> _export() async {
    final repository = AppServices.of(context).repository;
    final json = await repository.exportProfilesJson();
    if (!mounted) return;
    await SharePlus.instance.share(
      ShareParams(
        files: [
          XFile.fromData(
            utf8.encode(json),
            name: 'claude-ssh-servers.json',
            mimeType: 'application/json',
          ),
        ],
        subject: 'Claude SSH servers',
      ),
    );
  }

  Future<void> _import() async {
    final repository = AppServices.of(context).repository;
    final picked = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    if (picked == null || !mounted) return;
    try {
      final json = await picked.xFile.readAsString();
      final count = await repository.importProfiles(json);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '$count server${count == 1 ? '' : 's'} imported. '
            'Passwords and keys were not included — add them again.',
          ),
        ),
      );
      _reload();
    } on FormatException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Import failed: $error')));
    }
  }

  void _openSettings() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            SettingsPage(repository: AppServices.of(context).repository),
      ),
    );
  }

  Future<void> _showServerActions(ServerProfile server) async {
    final action = await showModalBottomSheet<_ServerAction>(
      context: context,
      builder: (context) => _ServerActionsSheet(server: server),
    );
    switch (action) {
      case _ServerAction.connect:
        _openChat(server);
      case _ServerAction.edit:
        await _openForm(existing: server);
      case _ServerAction.duplicate:
        await _openForm(template: server);
      case null:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<ServerProfile>>(
      future: _servers,
      builder: (context, snapshot) {
        final servers = snapshot.data;
        final favorites = servers == null
            ? const <_FavoriteEntry>[]
            : _favoriteEntries(servers);
        return Scaffold(
          // The empty state carries its own call to action.
          floatingActionButton: (servers?.isEmpty ?? true)
              ? null
              : FloatingActionButton.extended(
                  onPressed: () => _openForm(),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Add server'),
                ),
          body: CustomScrollView(
            slivers: [
              SliverAppBar(
                pinned: true,
                toolbarHeight: 64,
                title: const Text('Servers'),
                actions: [
                  IconButton(
                    tooltip: 'Settings',
                    icon: const Icon(Icons.settings_outlined),
                    onPressed: _openSettings,
                  ),
                  PopupMenuButton<_MenuAction>(
                    tooltip: 'More',
                    icon: const Icon(Icons.more_vert_rounded),
                    onSelected: (action) => switch (action) {
                      _MenuAction.import => _import(),
                      _MenuAction.export => _export(),
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: _MenuAction.import,
                        child: ListTile(
                          leading: Icon(Icons.file_upload_outlined),
                          title: Text('Import servers'),
                        ),
                      ),
                      PopupMenuItem(
                        value: _MenuAction.export,
                        child: ListTile(
                          leading: Icon(Icons.file_download_outlined),
                          title: Text('Export servers'),
                          subtitle: Text('Without passwords or keys'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: AppSpacing.xs),
                ],
              ),
              if (servers == null)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (servers.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: _EmptyState(onAdd: () => _openForm()),
                )
              else ...[
                if (favorites.isNotEmpty) ...[
                  const _SectionHeader('Jump back in'),
                  SliverToBoxAdapter(
                    child: _FavoriteFoldersRow(
                      favorites: favorites,
                      onTap: (entry) =>
                          _openChat(entry.server, initialDirectory: entry.path),
                    ),
                  ),
                ],
                _SectionHeader('All servers', trailing: '${servers.length}'),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    0,
                    AppSpacing.lg,
                    112,
                  ),
                  sliver: SliverToBoxAdapter(
                    child: _ServerList(
                      servers: servers,
                      onOpen: (server) => _openChat(server),
                      onMore: _showServerActions,
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

enum _MenuAction { import, export }

enum _ServerAction { connect, edit, duplicate }

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.label, {this.trailing});

  final String label;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.labelMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xl,
        AppSpacing.xl,
        AppSpacing.xl,
        AppSpacing.sm,
      ),
      sliver: SliverToBoxAdapter(
        child: Row(
          children: [
            Expanded(child: Text(label, style: muted)),
            if (trailing != null) Text(trailing!, style: muted),
          ],
        ),
      ),
    );
  }
}

/// Every server in one bordered group, rows split by hairlines: reads as a
/// list of machines rather than a stack of floating cards.
class _ServerList extends StatelessWidget {
  const _ServerList({
    required this.servers,
    required this.onOpen,
    required this.onMore,
  });

  final List<ServerProfile> servers;
  final ValueChanged<ServerProfile> onOpen;
  final ValueChanged<ServerProfile> onMore;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Column(
        children: [
          for (var i = 0; i < servers.length; i++) ...[
            if (i > 0) const Divider(indent: 72),
            _ServerRow(
              server: servers[i],
              onTap: () => onOpen(servers[i]),
              onMore: () => onMore(servers[i]),
            ),
          ],
        ],
      ),
    );
  }
}

/// A server as one single-purpose tap target: tap connects, the trailing
/// button (or a long-press) opens the less common actions.
class _ServerRow extends StatelessWidget {
  const _ServerRow({
    required this.server,
    required this.onTap,
    required this.onMore,
  });

  final ServerProfile server;
  final VoidCallback onTap;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return InkWell(
      onTap: onTap,
      onLongPress: onMore,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.md,
          AppSpacing.xs,
          AppSpacing.md,
        ),
        child: Row(
          children: [
            _Monogram(name: server.name),
            const SizedBox(width: AppSpacing.lg),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    server.name,
                    style: theme.textTheme.titleMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${server.username}@${server.endpoint}',
                    style: AppTypography.mono(theme.textTheme.bodySmall)
                        ?.copyWith(color: scheme.onSurfaceVariant),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Server options',
              icon: const Icon(Icons.more_horiz_rounded),
              color: scheme.onSurfaceVariant,
              onPressed: onMore,
            ),
          ],
        ),
      ),
    );
  }
}

class _Monogram extends StatelessWidget {
  const _Monogram({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final trimmed = name.trim();
    final letter = trimmed.isEmpty ? '?' : trimmed.characters.first;
    return Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: const BorderRadius.all(AppRadius.md),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Text(
        letter.toUpperCase(),
        style: AppTypography.mono(theme.textTheme.titleMedium)
            ?.copyWith(color: scheme.onSurface, fontWeight: FontWeight.w600),
      ),
    );
  }
}

class _ServerActionsSheet extends StatelessWidget {
  const _ServerActionsSheet({required this.server});

  final ServerProfile server;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.sm,
          0,
          AppSpacing.sm,
          AppSpacing.sm,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                0,
                AppSpacing.lg,
                AppSpacing.md,
              ),
              child: Text(server.name, style: theme.textTheme.titleLarge),
            ),
            ListTile(
              leading: const Icon(Icons.terminal_rounded),
              title: const Text('Connect'),
              onTap: () => Navigator.pop(context, _ServerAction.connect),
            ),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Edit'),
              onTap: () => Navigator.pop(context, _ServerAction.edit),
            ),
            ListTile(
              leading: const Icon(Icons.copy_outlined),
              title: const Text('Duplicate'),
              onTap: () => Navigator.pop(context, _ServerAction.duplicate),
            ),
          ],
        ),
      ),
    );
  }
}

class _FavoriteFoldersRow extends StatelessWidget {
  const _FavoriteFoldersRow({required this.favorites, required this.onTap});

  final List<_FavoriteEntry> favorites;
  final ValueChanged<_FavoriteEntry> onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SizedBox(
      height: 76,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        itemCount: favorites.length,
        separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.sm),
        itemBuilder: (context, index) {
          final entry = favorites[index];
          return SizedBox(
            width: 184,
            child: Card(
              child: InkWell(
                onTap: () => onTap(entry),
                child: Tooltip(
                  message: entry.path,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.folder_outlined,
                          size: 20,
                          color: scheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                folderLabel(entry.path),
                                style: theme.textTheme.titleSmall,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                entry.server.name,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xxl,
        0,
        AppSpacing.xxl,
        120,
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: scheme.surfaceContainerLow,
              borderRadius: const BorderRadius.all(AppRadius.lg),
              border: Border.all(color: scheme.outlineVariant),
            ),
            child: Icon(
              Icons.terminal_rounded,
              size: 28,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          Text('No servers yet', style: theme.textTheme.titleLarge),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Add your VPS once, then open Claude Code on it with a single tap.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          FilledButton.icon(
            onPressed: onAdd,
            icon: const Icon(Icons.add_rounded),
            label: const Text('Add your first server'),
          ),
        ],
      ),
    );
  }
}
