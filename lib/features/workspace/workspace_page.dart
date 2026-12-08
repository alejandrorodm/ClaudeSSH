import 'dart:async';
import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:xterm/xterm.dart';

import '../../core/background/foreground_service.dart';
import '../../core/claude/claude_command.dart';
import '../../core/notifications/agent_notifier.dart';
import '../../core/ssh/ssh_gateway.dart';
import '../../core/storage/server_repository.dart';
import '../../core/theme/app_theme.dart';
import '../../main.dart';
import '../servers/server_profile.dart';
import '../files/file_browser_page.dart';
import 'folder_browser_page.dart';
import 'terminal_log.dart';
import 'terminal_session.dart';

/// Tabs of live Claude Code sessions on one server.
class WorkspacePage extends StatefulWidget {
  const WorkspacePage({
    super.key,
    required this.profile,
    required this.repository,
    required this.gateway,
    this.initialDirectory,
  });

  final ServerProfile profile;
  final ServerRepository repository;
  final SshGateway gateway;

  /// When set (for example from the "resume last session" launcher
  /// shortcut), a session opens here immediately instead of showing the
  /// folder browser.
  final String? initialDirectory;

  @override
  State<WorkspacePage> createState() => _WorkspacePageState();
}

class _WorkspacePageState extends State<WorkspacePage>
    with WidgetsBindingObserver {
  final List<TerminalSession> _sessions = [];
  int _active = 0;
  final _compose = TextEditingController();
  late double _fontSize = widget.repository.terminalFontSize();
  late List<String> _quickCommands = widget.repository.quickCommands();
  bool? _wakelockOn;
  late ForegroundServiceController _foregroundService;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;
  bool _online = true;

  /// Which row the accessory bar shows: terminal keys or quick commands.
  bool _showCommands = false;

  TerminalSession? get _current =>
      _sessions.isEmpty ? null : _sessions[_active];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final initialDirectory = widget.initialDirectory;
    if (initialDirectory != null) {
      // Resumes the conversation already in that folder, same as any other
      // restored tab below — a launcher shortcut is not a brand new chat.
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _openSession(initialDirectory, continueConversation: true),
      );
    } else {
      _restoreTabs();
    }
    _connectivitySubscription = Connectivity().onConnectivityChanged.listen(
      _onConnectivityChanged,
    );
  }

  /// Retries every dropped session the moment connectivity comes back,
  /// instead of waiting for its queued reconnect delay (or for the user to
  /// notice and tap "Resume" once every queued attempt already gave up).
  void _onConnectivityChanged(List<ConnectivityResult> results) {
    final online = results.any((r) => r != ConnectivityResult.none);
    if (online && !_online) {
      for (final session in _sessions) {
        session.retryNow();
      }
    }
    _online = online;
  }

  /// Reopens whatever tabs were still open last time this server's workspace
  /// closed — including Android killing the app's process while it was
  /// backgrounded, which drops every in-memory session with it.
  void _restoreTabs() {
    final restored = widget.repository.openTabs(widget.profile.id);
    if (restored.isEmpty) return;
    final activeIndex = widget.repository.openTabsActiveIndex(
      widget.profile.id,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final tab in restored) {
        if (!mounted) return;
        _openSession(
          tab.directory,
          mode: ClaudeMode.values.firstWhere(
            (m) => m.name == tab.mode,
            orElse: () => ClaudeMode.bypass,
          ),
          continueConversation: true,
        );
      }
      if (mounted) {
        setState(() => _active = activeIndex.clamp(0, _sessions.length - 1));
        // The loop above persisted "active" as whichever tab opened last;
        // overwrite it now with the index actually restored above, so a
        // second process kill resumes on the right tab too.
        _persistTabs();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Cached here, not read from context in dispose(): InheritedWidget
    // lookups are not allowed once a State starts unmounting.
    _foregroundService = AppServices.of(context).foregroundService;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _connectivitySubscription?.cancel();
    for (final session in _sessions) {
      session.dispose();
    }
    _compose.dispose();
    WakelockPlus.disable();
    _foregroundService.stop();
    super.dispose();
  }

  /// While backgrounded with a live session, a foreground service keeps the
  /// process (and the SSH connection) from being frozen or killed. Coming
  /// back to the foreground stops it — Flutter itself already keeps the app
  /// alive while it is visible.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      if (_sessions.any((s) => s.isRunning)) _foregroundService.start();
    } else if (state == AppLifecycleState.resumed) {
      _foregroundService.stop();
    }
  }

  /// Keeps the screen on while a Claude process is actively running in any
  /// tab, so a long task does not get interrupted by the phone locking.
  void _syncWakelock() {
    final shouldStayOn = _sessions.any((s) => s.isRunning);
    if (_wakelockOn == shouldStayOn) return;
    _wakelockOn = shouldStayOn;
    if (shouldStayOn) {
      WakelockPlus.enable();
    } else {
      WakelockPlus.disable();
    }
  }

  Future<void> _newSession() async {
    final path = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => FolderBrowserPage(
          profile: widget.profile,
          repository: widget.repository,
          gateway: widget.gateway,
        ),
      ),
    );
    if (path == null || !mounted) return;
    _openSession(path);
  }

  void _openSession(
    String path, {
    ClaudeMode mode = ClaudeMode.bypass,
    bool continueConversation = false,
  }) {
    final session = TerminalSession(
      profile: widget.profile,
      gateway: widget.gateway,
      loadCredentials: () =>
          widget.repository.credentialsFor(widget.profile.id),
      directory: path,
      mode: mode,
    );
    session.onEvent = (event) => _notify(session, event);
    setState(() {
      _sessions.add(session);
      _active = _sessions.length - 1;
    });
    session.start(continueConversation: continueConversation);
    AppServices.of(context).launcherShortcuts.remember(widget.profile, path);
    widget.repository.rememberRecentFolder(widget.profile.id, path);
    _persistTabs();
  }

  /// Saves every open tab (folder + mode) and which one is active, so
  /// [_restoreTabs] can bring them all back later.
  void _persistTabs() {
    widget.repository.setOpenTabs(
      widget.profile.id,
      _sessions
          .map((s) => OpenTab(directory: s.directory, mode: s.mode.name))
          .toList(),
      active: _active,
    );
  }

  /// Notifies only while the app is in the background: if the user is
  /// looking at the app, the terminal already shows what happened.
  void _notify(TerminalSession session, AgentEvent event) {
    if (!mounted) return;
    final state = WidgetsBinding.instance.lifecycleState;
    if (state == AppLifecycleState.resumed) return;

    final body = switch (event) {
      AgentEvent.finished => 'Claude finished.',
      AgentEvent.failed => 'Claude stopped with an error.',
      AgentEvent.needsYou => 'Claude needs your input.',
    };
    AppServices.of(context).notifier.show(
      id: identityHashCode(session) & 0x7fffffff,
      event: event,
      title: '${widget.profile.name} · ${session.title}',
      body: body,
      // Parsed back in main.dart to jump straight to this session's folder.
      payload: encodeSessionPayload(widget.profile.id, session.directory),
    );
  }

  void _closeSession(int index) {
    final session = _sessions[index];
    setState(() {
      _sessions.removeAt(index);
      if (_active >= _sessions.length) _active = _sessions.length - 1;
      if (_active < 0) _active = 0;
    });
    // Closing a tab on purpose ends Claude remotely too (otherwise it would
    // keep running detached in tmux, same as a dropped connection does).
    session.closeRemote();
    session.dispose();
    _persistTabs();
  }

  void _selectTab(int index) {
    setState(() => _active = index);
    _persistTabs();
  }

  /// Resizing the font changes the column count, and the terminal reports the
  /// new size to the VPS so Claude redraws its panels (for example /usage).
  void _changeFontSize(double delta) {
    setState(() => _fontSize += delta);
    widget.repository.setTerminalFontSize(_fontSize);
  }

  Future<void> _openTextSize() async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) {
          void change(double delta) {
            _changeFontSize(delta);
            setSheetState(() {});
          }

          final theme = Theme.of(context);
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.xl,
                0,
                AppSpacing.xl,
                AppSpacing.xl,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Text size', style: theme.textTheme.titleLarge),
                  const SizedBox(height: AppSpacing.lg),
                  Row(
                    children: [
                      IconButton.filledTonal(
                        tooltip: 'Smaller text',
                        icon: const Icon(Icons.remove_rounded),
                        onPressed:
                            _fontSize <= ServerRepository.minTerminalFontSize
                            ? null
                            : () => change(-1),
                      ),
                      Expanded(
                        child: Text(
                          '${_fontSize.round()} pt',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.headlineSmall,
                        ),
                      ),
                      IconButton.filledTonal(
                        tooltip: 'Larger text',
                        icon: const Icon(Icons.add_rounded),
                        onPressed:
                            _fontSize >= ServerRepository.maxTerminalFontSize
                            ? null
                            : () => change(1),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _openFiles() {
    final session = _current;
    final start = session?.directory ?? widget.profile.workingDirectory;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FileBrowserPage(
          profile: widget.profile,
          repository: widget.repository,
          gateway: widget.gateway,
          startPath: start,
        ),
      ),
    );
  }

  void _sendMessage() {
    final text = _compose.text;
    final session = _current;
    if (session == null || text.trim().isEmpty) return;
    session.sendMessage(text);
    _compose.clear();
  }

  void _sendQuickCommand(String command) => _current?.sendMessage(command);

  Future<void> _editQuickCommands() async {
    final updated = await showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      builder: (context) => _QuickCommandsEditorSheet(commands: _quickCommands),
    );
    if (updated == null || !mounted) return;
    setState(() => _quickCommands = updated);
    widget.repository.setQuickCommands(updated);
  }

  Future<void> _openSearch() async {
    final session = _current;
    if (session == null) return;
    final buffer = session.terminal.buffer;
    final text = buffer.getText(
      BufferRangeLine(
        const CellOffset(0, 0),
        CellOffset(session.terminal.viewWidth, buffer.height - 1),
      ),
    );
    final lines = text.split('\n');
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) =>
          _SearchSheet(lines: lines, sessionTitle: session.title),
    );
  }

  Future<void> _pickMode() async {
    final session = _current;
    if (session == null) return;
    final chosen = await showModalBottomSheet<ClaudeMode>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final mode in ClaudeMode.values)
              ListTile(
                selected: mode == session.mode,
                leading: Icon(
                  mode == session.mode
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                ),
                title: Text(mode.label),
                subtitle: Text(mode.hint),
                onTap: () => Navigator.pop(context, mode),
              ),
          ],
        ),
      ),
    );
    if (chosen != null) {
      await session.setMode(chosen);
      if (mounted) _persistTabs();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: ListenableBuilder(
          listenable: Listenable.merge(_sessions),
          builder: (context, _) => _WorkspaceTitle(
            server: widget.profile.name,
            folder: _current?.title,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Files',
            icon: const Icon(Icons.folder_open_rounded),
            onPressed: _openFiles,
          ),
          IconButton(
            tooltip: 'New session',
            icon: const Icon(Icons.add_rounded),
            onPressed: _newSession,
          ),
          PopupMenuButton<_WorkspaceAction>(
            tooltip: 'More',
            icon: const Icon(Icons.more_vert_rounded),
            onSelected: (action) => switch (action) {
              _WorkspaceAction.search => _openSearch(),
              _WorkspaceAction.textSize => _openTextSize(),
              _WorkspaceAction.close => _closeSession(_active),
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: _WorkspaceAction.search,
                enabled: _current != null,
                child: const ListTile(
                  leading: Icon(Icons.search_rounded),
                  title: Text('Search & copy'),
                ),
              ),
              const PopupMenuItem(
                value: _WorkspaceAction.textSize,
                child: ListTile(
                  leading: Icon(Icons.format_size_rounded),
                  title: Text('Text size'),
                ),
              ),
              PopupMenuItem(
                value: _WorkspaceAction.close,
                enabled: _current != null,
                child: const ListTile(
                  leading: Icon(Icons.close_rounded),
                  title: Text('Close session'),
                ),
              ),
            ],
          ),
          const SizedBox(width: AppSpacing.xs),
        ],
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge(_sessions),
        builder: (context, _) {
          _syncWakelock();
          final current = _current;
          return Column(
            children: [
              // One session needs no tabs: its folder is already in the
              // title, and "Close session" lives in the menu.
              if (_sessions.length > 1) ...[
                _TabStrip(
                  sessions: _sessions,
                  active: _active,
                  onSelect: _selectTab,
                  onClose: _closeSession,
                ),
                const Divider(height: 1),
              ],
              Expanded(child: _buildTerminal()),
              if (current != null) ...[
                if (current.promptOptions.isNotEmpty)
                  _PromptReplyBar(
                    options: current.promptOptions,
                    onAnswer: current.answerPrompt,
                  ),
                _AccessoryBar(
                  showCommands: _showCommands,
                  onToggle: () =>
                      setState(() => _showCommands = !_showCommands),
                  keys: _KeyBar(onKey: (sequence) => current.sendKey(sequence)),
                  commands: _QuickCommandsBar(
                    commands: _quickCommands,
                    onCommand: _sendQuickCommand,
                    onEdit: _editQuickCommands,
                  ),
                ),
                _Composer(
                  controller: _compose,
                  mode: current.mode,
                  onModeTap: _pickMode,
                  onSend: _sendMessage,
                  // Anything typed while the session isn't running (still
                  // connecting, or dropped and waiting on "Resume") would
                  // otherwise be sent to _sendBytes and silently discarded.
                  enabled: current.status == SessionStatus.running,
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _buildTerminal() {
    final session = _current;
    if (session == null) {
      return Center(
        child: FilledButton.icon(
          icon: const Icon(Icons.create_new_folder_outlined),
          label: const Text('Choose a folder to start'),
          onPressed: _newSession,
        ),
      );
    }
    return Stack(
      children: [
        Positioned.fill(
          child: Listener(
            // xterm's own gesture handling doesn't reliably scroll the
            // terminal from a touch drag in this widget tree (it either
            // reports the swipe as wheel/arrow input to the remote process
            // while Claude owns the alternate screen buffer, which Claude
            // ignores, or some other recognizer further down — selection,
            // the on-screen keyboard's text field — claims the gesture
            // first). Drive the scroll position directly from the raw
            // pointer stream instead, unconditionally: Listener always sees
            // every pointer move regardless of which gesture recognizer
            // ends up "winning" it.
            //
            // The terminal itself is display-only (IgnorePointer below):
            // xterm turns every touch drag into a word selection, which
            // fought with scrolling. Input goes through the composer, the
            // key bar and the prompt reply buttons instead.
            behavior: HitTestBehavior.opaque,
            onPointerMove: (event) {
              if (!session.scrollController.hasClients) return;
              final position = session.scrollController.position;
              session.scrollController.jumpTo(
                (position.pixels - event.delta.dy).clamp(
                  position.minScrollExtent,
                  position.maxScrollExtent,
                ),
              );
            },
            child: IgnorePointer(
              child: TerminalView(
                session.terminal,
                key: ValueKey(session),
                autofocus: true,
                textStyle: TerminalStyle(fontSize: _fontSize),
                scrollController: session.scrollController,
                simulateScroll: false,
              ),
            ),
          ),
        ),
        if (session.status != SessionStatus.running)
          Positioned(
            left: 12,
            right: 12,
            top: 12,
            child: _StatusBanner(
              session: session,
              onRestart: () => session.start(continueConversation: true),
            ),
          ),
      ],
    );
  }
}

enum _WorkspaceAction { search, textSize, close }

/// Server name with the active session's folder underneath, so a single
/// session needs no tab strip to say where it is.
class _WorkspaceTitle extends StatelessWidget {
  const _WorkspaceTitle({required this.server, required this.folder});

  final String server;
  final String? folder;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final folder = this.folder;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          folder ?? server,
          style: theme.textTheme.titleMedium,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        if (folder != null)
          Text(
            server,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
      ],
    );
  }
}

class _TabStrip extends StatelessWidget {
  const _TabStrip({
    required this.sessions,
    required this.active,
    required this.onSelect,
    required this.onClose,
  });

  final List<TerminalSession> sessions;
  final int active;
  final ValueChanged<int> onSelect;
  final ValueChanged<int> onClose;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: 48,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.xs + 2,
        ),
        itemCount: sessions.length,
        separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.sm),
        itemBuilder: (context, index) {
          final session = sessions[index];
          final selected = index == active;
          return InputChip(
            selected: selected,
            avatar: _StatusDot(status: session.status),
            label: Text(session.title),
            onPressed: () => onSelect(index),
            onDeleted: () => onClose(index),
            deleteIcon: const Icon(Icons.close_rounded, size: 16),
            deleteIconColor: scheme.onSurfaceVariant,
          );
        },
      ),
    );
  }
}

class _StatusDot extends StatelessWidget {
  const _StatusDot({required this.status});

  final SessionStatus status;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = switch (status) {
      SessionStatus.connecting => scheme.tertiary,
      SessionStatus.running => AppTheme.live,
      SessionStatus.exited => scheme.outline,
      SessionStatus.failed => scheme.error,
    };
    return Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({required this.session, required this.onRestart});

  final TerminalSession session;
  final VoidCallback onRestart;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    var (text, canRestart) = switch (session.status) {
      SessionStatus.connecting => ('Connecting…', false),
      SessionStatus.exited => (
        'Claude exited (code ${session.exitCode ?? '?'}).',
        true,
      ),
      SessionStatus.failed => (
        'Connection failed: ${session.errorMessage ?? 'unknown error'}',
        true,
      ),
      SessionStatus.running => ('', false),
    };
    var busy = session.status == SessionStatus.connecting;
    if (session.autoReconnecting) {
      text =
          'Connection dropped — reconnecting '
          '(attempt ${session.reconnectAttempt}/$maxAutoReconnectAttempts)…';
      canRestart = true;
      busy = true;
    }
    final failed = session.status == SessionStatus.failed && !busy;
    return Material(
      color: failed ? scheme.errorContainer : scheme.surfaceContainerHigh,
      elevation: 2,
      shadowColor: Colors.black26,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.all(AppRadius.lg),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.sm,
          AppSpacing.sm,
          AppSpacing.sm,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            children: [
              if (busy)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                Icon(
                  failed ? Icons.wifi_off_rounded : Icons.info_outline_rounded,
                  size: 20,
                  color: failed
                      ? scheme.onErrorContainer
                      : scheme.onSurfaceVariant,
                ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Text(
                  text,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: failed ? scheme.onErrorContainer : null,
                  ),
                ),
              ),
              if (canRestart) ...[
                const SizedBox(width: AppSpacing.sm),
                FilledButton(onPressed: onRestart, child: const Text('Resume')),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// One row above the composer that swaps between terminal keys and quick
/// commands, instead of stacking both and eating the terminal's height.
class _AccessoryBar extends StatelessWidget {
  const _AccessoryBar({
    required this.showCommands,
    required this.onToggle,
    required this.keys,
    required this.commands,
  });

  final bool showCommands;
  final VoidCallback onToggle;
  final Widget keys;
  final Widget commands;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      height: 52,
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(
          top: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)),
        ),
      ),
      child: Row(
        children: [
          Padding(
            padding: const EdgeInsets.only(left: AppSpacing.xs),
            child: IconButton(
              tooltip: showCommands ? 'Show keys' : 'Show quick commands',
              isSelected: showCommands,
              icon: const Icon(Icons.keyboard_alt_outlined),
              selectedIcon: const Icon(Icons.bolt_rounded),
              color: scheme.primary,
              onPressed: onToggle,
            ),
          ),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              child: KeyedSubtree(
                key: ValueKey(showCommands),
                child: showCommands ? commands : keys,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Keys a phone keyboard does not have, one tap each.
class _KeyBar extends StatelessWidget {
  const _KeyBar({required this.onKey});

  final ValueChanged<String> onKey;

  static const _keys = <(String, String)>[
    ('Esc', '\x1b'),
    ('Tab', '\t'),
    ('⇧Tab', '\x1b[Z'),
    ('↑', '\x1b[A'),
    ('↓', '\x1b[B'),
    ('←', '\x1b[D'),
    ('→', '\x1b[C'),
    ('/', '/'),
    ('Ctrl-C', '\x03'),
    ('Ctrl-D', '\x04'),
    ('Ctrl-L', '\x0c'),
    ('Enter', '\r'),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.only(right: AppSpacing.md),
      itemCount: _keys.length,
      separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.xs + 2),
      itemBuilder: (context, index) {
        final (label, sequence) = _keys[index];
        return Center(
          child: Material(
            color: scheme.surfaceContainerHighest,
            borderRadius: const BorderRadius.all(AppRadius.sm),
            child: InkWell(
              borderRadius: const BorderRadius.all(AppRadius.sm),
              onTap: () {
                HapticFeedback.selectionClick();
                onKey(sequence);
              },
              child: Container(
                height: 38,
                constraints: const BoxConstraints(minWidth: 44),
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                alignment: Alignment.center,
                child: Text(
                  label,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: scheme.onSurface,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// One-tap replies to a detected Claude permission prompt ("1. Yes", …),
/// so answering does not need the phone's number row.
class _PromptReplyBar extends StatelessWidget {
  const _PromptReplyBar({required this.options, required this.onAnswer});

  final List<int> options;
  final ValueChanged<int> onAnswer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.sm,
        AppSpacing.sm,
        AppSpacing.sm,
        0,
      ),
      child: Material(
        color: scheme.surfaceContainerHigh,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.all(AppRadius.lg),
          side: BorderSide(color: scheme.outline),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.sm,
            AppSpacing.sm,
            AppSpacing.sm,
          ),
          child: Row(
            children: [
              Icon(
                Icons.question_answer_outlined,
                size: 20,
                color: scheme.onSurface,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'Claude needs an answer',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: scheme.onSurface,
                  ),
                ),
              ),
              for (final n in options)
                Padding(
                  padding: const EdgeInsets.only(left: AppSpacing.xs + 2),
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(48, 44),
                      padding: EdgeInsets.zero,
                    ),
                    onPressed: () => onAnswer(n),
                    child: Text('$n'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Full Claude Code commands that are tedious to type on a phone keyboard.
/// Customizable: [onEdit] opens the editor for [commands].
class _QuickCommandsBar extends StatelessWidget {
  const _QuickCommandsBar({
    required this.commands,
    required this.onCommand,
    required this.onEdit,
  });

  final List<String> commands;
  final ValueChanged<String> onCommand;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.only(right: AppSpacing.md),
      itemCount: commands.length + 1,
      separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.xs + 2),
      itemBuilder: (context, index) {
        if (index == commands.length) {
          return Center(
            child: ActionChip(
              avatar: const Icon(Icons.edit_outlined, size: 16),
              label: const Text('Edit'),
              onPressed: onEdit,
            ),
          );
        }
        final command = commands[index];
        return Center(
          child: ActionChip(
            label: Text(command),
            onPressed: () => onCommand(command),
          ),
        );
      },
    );
  }
}

/// Add, remove, or keep the quick commands shown in [_QuickCommandsBar].
/// Pops with the final list once the user is done.
class _QuickCommandsEditorSheet extends StatefulWidget {
  const _QuickCommandsEditorSheet({required this.commands});

  final List<String> commands;

  @override
  State<_QuickCommandsEditorSheet> createState() =>
      _QuickCommandsEditorSheetState();
}

class _QuickCommandsEditorSheetState extends State<_QuickCommandsEditorSheet> {
  late final List<String> _commands = [...widget.commands];
  final _input = TextEditingController();

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _add() {
    final text = _input.text.trim();
    if (text.isEmpty || _commands.contains(text)) return;
    setState(() {
      _commands.add(text);
      _input.clear();
    });
  }

  void _remove(int index) => setState(() => _commands.removeAt(index));

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Quick commands',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            if (_commands.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text('No quick commands yet.'),
              ),
            for (var i = 0; i < _commands.length; i++)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(_commands[i]),
                trailing: IconButton(
                  tooltip: 'Remove',
                  icon: const Icon(Icons.close),
                  onPressed: () => _remove(i),
                ),
              ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _input,
                    decoration: const InputDecoration(
                      hintText: '/my-command',
                      isDense: true,
                    ),
                    onSubmitted: (_) => _add(),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(onPressed: _add, child: const Text('Add')),
              ],
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(_commands),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Searches the terminal's plain text and lets the user copy a line.
class _SearchSheet extends StatefulWidget {
  const _SearchSheet({required this.lines, required this.sessionTitle});

  final List<String> lines;
  final String sessionTitle;

  @override
  State<_SearchSheet> createState() => _SearchSheetState();
}

class _SearchSheetState extends State<_SearchSheet> {
  final _query = TextEditingController();
  List<int> _matches = const [];

  @override
  void initState() {
    super.initState();
    _query.addListener(() {
      setState(() => _matches = findMatchingLines(widget.lines, _query.text));
    });
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _copy(String text) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Copied'), duration: Duration(seconds: 1)),
    );
  }

  void _share() {
    SharePlus.instance.share(
      ShareParams(
        files: [
          XFile.fromData(
            utf8.encode(widget.lines.join('\n')),
            name: '${widget.sessionTitle}.log.txt',
            mimeType: 'text/plain',
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.6,
      minChildSize: 0.3,
      maxChildSize: 0.9,
      expand: false,
      builder: (context, scrollController) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _query,
                      autofocus: true,
                      decoration: const InputDecoration(
                        hintText: 'Search this session',
                        prefixIcon: Icon(Icons.search),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: 'Share log',
                    icon: const Icon(Icons.ios_share_outlined),
                    onPressed: _share,
                  ),
                  TextButton.icon(
                    icon: const Icon(Icons.copy_all_outlined),
                    label: const Text('Copy all'),
                    onPressed: () => _copy(widget.lines.join('\n')),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Expanded(
                child: _query.text.trim().isEmpty
                    ? const Center(child: Text('Type to search'))
                    : _matches.isEmpty
                    ? const Center(child: Text('No matches'))
                    : ListView.builder(
                        controller: scrollController,
                        itemCount: _matches.length,
                        itemBuilder: (context, index) {
                          final line = widget.lines[_matches[index]];
                          return ListTile(
                            dense: true,
                            title: Text(
                              line,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: const Icon(Icons.copy_outlined, size: 18),
                            onTap: () => _copy(line),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Composer extends StatefulWidget {
  const _Composer({
    required this.controller,
    required this.mode,
    required this.onModeTap,
    required this.onSend,
    required this.enabled,
  });

  final TextEditingController controller;
  final ClaudeMode mode;
  final VoidCallback onModeTap;
  final VoidCallback onSend;

  /// Whether the session can currently receive input. When false, sending
  /// would be silently discarded, so the composer is disabled instead.
  final bool enabled;

  @override
  State<_Composer> createState() => _ComposerState();
}

class _ComposerState extends State<_Composer> {
  final _fieldScroll = ScrollController();

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_scrollToCaret);
  }

  @override
  void didUpdateWidget(_Composer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_scrollToCaret);
      widget.controller.addListener(_scrollToCaret);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_scrollToCaret);
    _fieldScroll.dispose();
    super.dispose();
  }

  // Keeps the line being typed on screen: the field scrolls internally once
  // the text grows past its visible height, but it doesn't always follow the
  // caret on its own, so jump to the bottom after every change.
  void _scrollToCaret() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_fieldScroll.hasClients) return;
      _fieldScroll.jumpTo(_fieldScroll.position.maxScrollExtent);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.sm,
          AppSpacing.xs,
          AppSpacing.sm,
          AppSpacing.sm,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Tooltip(
              message: 'Permission mode',
              child: Material(
                color: scheme.surfaceContainerHigh,
                borderRadius: const BorderRadius.all(AppRadius.lg),
                child: InkWell(
                  borderRadius: const BorderRadius.all(AppRadius.lg),
                  onTap: widget.onModeTap,
                  child: Container(
                    height: 48,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                    ),
                    alignment: Alignment.center,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.tune_rounded,
                          size: 18,
                          color: scheme.primary,
                        ),
                        const SizedBox(width: AppSpacing.xs + 2),
                        Text(
                          widget.mode.label,
                          style: theme.textTheme.labelLarge,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: TextField(
                controller: widget.controller,
                scrollController: _fieldScroll,
                enabled: widget.enabled,
                minLines: 1,
                maxLines: 5,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  hintText: widget.enabled
                      ? 'Message Claude'
                      : 'Session not connected…',
                  border: const OutlineInputBorder(
                    borderRadius: BorderRadius.all(AppRadius.lg),
                    borderSide: BorderSide.none,
                  ),
                  enabledBorder: const OutlineInputBorder(
                    borderRadius: BorderRadius.all(AppRadius.lg),
                    borderSide: BorderSide.none,
                  ),
                  disabledBorder: const OutlineInputBorder(
                    borderRadius: BorderRadius.all(AppRadius.lg),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: const BorderRadius.all(AppRadius.lg),
                    borderSide: BorderSide(color: scheme.primary, width: 1.5),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.lg,
                    vertical: 14,
                  ),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            SizedBox.square(
              dimension: 48,
              child: IconButton.filled(
                tooltip: 'Send',
                icon: const Icon(Icons.arrow_upward_rounded),
                onPressed: widget.enabled ? widget.onSend : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
