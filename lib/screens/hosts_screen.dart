import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/host_repository.dart';
import '../models/host.dart';
import '../screen/mac_screen.dart';
import '../screen/screen_warmup.dart';
import '../widgets/finish.dart';
import '../widgets/host_action.dart';
import 'host_edit_screen.dart';
import 'terminal_screen.dart';

class HostsScreen extends StatefulWidget {
  final HostRepository repo;
  const HostsScreen({super.key, required this.repo});
  @override
  State<HostsScreen> createState() => _HostsScreenState();
}

class _HostsScreenState extends State<HostsScreen> with WidgetsBindingObserver {
  HostRepository get repo => widget.repo;
  final search = TextEditingController();
  String query = '';
  final _warmup = ScreenWarmup();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    repo.addListener(_hostsChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _prepareScreen());
  }

  void _hostsChanged() {
    _warmup.cancel();
    _prepareScreen();
  }

  void _prepareScreen() {
    if (!mounted ||
        repo.isLoading ||
        repo.loadError != null ||
        repo.hosts.isEmpty ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
        Theme.of(context).platform != TargetPlatform.iOS ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    unawaited(_warmup.start(repo.hosts));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _prepareScreen();
    } else {
      _warmup.cancel();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    repo.removeListener(_hostsChanged);
    _warmup.cancel();
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ios = theme.platform == TargetPlatform.iOS;
    return Scaffold(
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1024),
            child: ListenableBuilder(
              listenable: repo,
              builder: (context, _) {
                final blocked = repo.isLoading || repo.loadError != null;
                final hosts = repo.hosts
                    .where(
                      (h) => [
                        h.displayName,
                        h.hostname,
                        h.username,
                      ].any((v) => v.toLowerCase().contains(query)),
                    )
                    .toList();
                return CustomScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(18, 24, 18, 18),
                      sliver: SliverToBoxAdapter(
                        child: Column(
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    copy('Hosts', 'Хосты'),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 34,
                                      letterSpacing: -1,
                                    ),
                                  ),
                                ),
                                if (ios) ...[
                                  IconButton.filledTonal(
                                    tooltip: copy('Import', 'Импорт'),
                                    icon: const Icon(
                                      Icons.file_download_outlined,
                                    ),
                                    style: IconButton.styleFrom(
                                      backgroundColor: theme
                                          .colorScheme
                                          .surfaceContainerHighest,
                                      minimumSize: const Size.square(46),
                                    ),
                                    onPressed: blocked
                                        ? null
                                        : () => _import(context),
                                  ),
                                  const SizedBox(width: 10),
                                ],
                                SizedBox.square(
                                  dimension: 46,
                                  child: FloatingActionButton.small(
                                    tooltip: copy('New host', 'Новый хост'),
                                    onPressed: blocked
                                        ? null
                                        : () => _edit(context, null),
                                    child: const Icon(Icons.add, size: 27),
                                  ),
                                ),
                              ],
                            ),
                            if (!blocked && repo.hosts.isNotEmpty) ...[
                              const SizedBox(height: 18),
                              TextField(
                                controller: search,
                                onChanged: (v) => setState(
                                  () => query = v.trim().toLowerCase(),
                                ),
                                decoration: InputDecoration(
                                  hintText: copy('Search', 'Поиск'),
                                  isDense: true,
                                  prefixIcon: const Icon(Icons.search),
                                  suffixIcon: query.isEmpty
                                      ? null
                                      : IconButton(
                                          icon: const Icon(
                                            Icons.cancel_outlined,
                                          ),
                                          tooltip: copy('Clear', 'Очистить'),
                                          onPressed: () {
                                            search.clear();
                                            setState(() => query = '');
                                          },
                                        ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    if (blocked || hosts.isEmpty)
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: repo.isLoading
                                ? const CircularProgressIndicator()
                                : Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        blocked
                                            ? Icons.error_outline
                                            : query.isEmpty
                                            ? Icons.dns_outlined
                                            : Icons.search_off,
                                        size: 44,
                                      ),
                                      const SizedBox(height: 16),
                                      Text(
                                        repo.loadError ??
                                            (query.isEmpty
                                                ? copy(
                                                    'Add your first host',
                                                    'Добавьте первый хост',
                                                  )
                                                : copy(
                                                    'No hosts found',
                                                    'Хосты не найдены',
                                                  )),
                                        textAlign: TextAlign.center,
                                        style: theme.textTheme.titleMedium,
                                      ),
                                      const SizedBox(height: 16),
                                      if (blocked)
                                        FilledButton(
                                          onPressed: repo.load,
                                          child: Text(
                                            copy('Retry', 'Повторить'),
                                          ),
                                        )
                                      else if (query.isEmpty) ...[
                                        HostAction(
                                          label: copy('New host', 'Новый хост'),
                                          icon: Icons.add,
                                          onPressed: () => _edit(context, null),
                                        ),
                                        if (ios)
                                          TextButton(
                                            onPressed: () => _import(context),
                                            child: Text(
                                              copy(
                                                'Import profiles',
                                                'Импорт профилей',
                                              ),
                                            ),
                                          ),
                                      ],
                                    ],
                                  ),
                          ),
                        ),
                      )
                    else
                      SliverPadding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        sliver: SliverLayoutBuilder(
                          builder: (context, constraints) {
                            final columns = constraints.crossAxisExtent >= 730
                                ? 2
                                : 1;
                            return SliverList.builder(
                              itemCount: (hosts.length / columns).ceil(),
                              itemBuilder: (context, row) => Padding(
                                padding: const EdgeInsets.only(bottom: 14),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    for (int col = 0; col < columns; col++) ...[
                                      if (col > 0) const SizedBox(width: 14),
                                      Expanded(
                                        child:
                                            row * columns + col >= hosts.length
                                            ? const SizedBox()
                                            : _card(
                                                hosts[row * columns + col],
                                                ios,
                                                row,
                                                theme,
                                              ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _card(Host h, bool ios, int row, ThemeData theme) {
    void terminal() {
      _warmup.cancel();
      if (h.username.isEmpty) {
        _edit(context, h);
        return;
      }
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => TerminalScreen(repo: repo, host: h),
        ),
      );
    }

    final name = h.displayName.toLowerCase().replaceAll(RegExp(r'[ _-]'), '');
    final laptop = name.contains('macbook');
    final mini = name.contains('macmini');
    final reduce = MediaQuery.disableAnimationsOf(context);
    return TweenAnimationBuilder<double>(
      key: ValueKey(h.id),
      duration: reduce
          ? Duration.zero
          : Duration(milliseconds: 280 + row.clamp(0, 4) * 45),
      tween: Tween(begin: reduce ? 1 : 0, end: 1),
      curve: Curves.easeOutCubic,
      builder: (_, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, 14 * (1 - value)),
          child: child,
        ),
      ),
      child: Material(
        color: theme.colorScheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              child: Row(
                children: [
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: terminal,
                      child: Row(
                        children: [
                          SizedBox(
                            width: (MediaQuery.sizeOf(context).width * .26)
                                .clamp(72, 114),
                            height: 94,
                            child: laptop || mini
                                ? ClipRect(
                                    child: Align(
                                      alignment: laptop
                                          ? Alignment.centerRight
                                          : Alignment.centerLeft,
                                      child: FractionallySizedBox(
                                        widthFactor: 2,
                                        alignment: laptop
                                            ? Alignment.centerRight
                                            : Alignment.centerLeft,
                                        child: Image.asset(
                                          'assets/devices.png',
                                          fit: BoxFit.fitWidth,
                                          excludeFromSemantics: true,
                                        ),
                                      ),
                                    ),
                                  )
                                : Icon(
                                    Icons.dns_outlined,
                                    size: 46,
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  h.displayName,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 19,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -.5,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  h.username.isEmpty
                                      ? h.hostname
                                      : '${h.username}@${h.hostname}${h.port == 22 ? "" : ":${h.port}"}',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 13,
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  PopupMenuButton<String>(
                    icon: const Icon(Icons.more_horiz),
                    onSelected: (v) {
                      if (v == 'edit') _edit(context, h);
                      if (v == 'delete') _confirmDelete(context, h);
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'edit',
                        child: Text(copy('Edit', 'Изменить')),
                      ),
                      PopupMenuItem(
                        value: 'delete',
                        child: Text(
                          copy('Delete', 'Удалить'),
                          style: TextStyle(color: theme.colorScheme.error),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: theme.colorScheme.outlineVariant),
            LayoutBuilder(
              builder: (ctx, c) {
                final vertical =
                    c.maxWidth < 280 ||
                    MediaQuery.textScalerOf(ctx).scale(15) > 18;
                final actions = [
                  HostAction(
                    label: copy('Terminal', 'Терминал'),
                    icon: Icons.terminal,
                    inline: true,
                    onPressed: terminal,
                  ),
                  if (ios)
                    HostAction(
                      label: copy('Screen', 'Экран'),
                      icon: Icons.desktop_mac_outlined,
                      inline: true,
                      onPressed: () {
                        _warmup.cancel();
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => MacScreen(
                              host: h,
                              screenStore: repo.screenStore,
                            ),
                          ),
                        );
                      },
                    ),
                ];
                if (!ios) return actions.first;
                final color = theme.colorScheme.outlineVariant;
                if (vertical) {
                  return Column(
                    children: [
                      actions.first,
                      Divider(height: 1, color: color),
                      actions.last,
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: actions.first),
                    Container(width: 1, height: 23, color: color),
                    Expanded(child: actions.last),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _import(BuildContext context) async {
    String message;
    try {
      final source = await const MethodChannel('ssh_client/profiles')
          .invokeMethod<String>('pick');
      if (source == null) return;
      await repo.importMacs(source);
      message = copy(
        'Mac profiles imported. Existing connections were preserved.',
        'Профили импортированы. Существующие подключения сохранены.',
      );
    } catch (_) {
      message = copy(
        'Could not import profiles. Check the file format and host names.',
        'Не удалось импортировать. Проверьте формат файла и имена хостов.',
      );
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  void _edit(BuildContext context, Host? host) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => HostEditScreen(repo: repo, host: host),
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, Host host) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          copy('Delete ${host.displayName}?', 'Удалить ${host.displayName}?'),
        ),
        content: Text(
          copy(
            'Saved password and key will be removed too.',
            'Сохранённые пароли и ключ тоже будут удалены.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(copy('Cancel', 'Отмена')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(copy('Delete', 'Удалить')),
          ),
        ],
      ),
    );
    if (ok == true) {
      try {
        await repo.delete(host.id);
      } catch (_) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                copy(
                  'Could not delete the host. Please try again.',
                  'Не удалось удалить хост. Попробуйте ещё раз.',
                ),
              ),
            ),
          );
        }
      }
    }
  }
}
