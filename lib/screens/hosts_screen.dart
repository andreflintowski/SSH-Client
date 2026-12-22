import 'dart:io';

import 'package:flutter/services.dart';

import '../screen/mac_screen.dart';

import 'package:flutter/material.dart';

import '../data/host_repository.dart';
import '../models/host.dart';
import 'host_edit_screen.dart';
import 'terminal_screen.dart';

class HostsScreen extends StatelessWidget {
  final HostRepository repo;

  const HostsScreen({super.key, required this.repo});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Hosts'),
        actions: [
          if (Platform.isIOS)
            TextButton.icon(
              onPressed: () => _import(context),
              icon: const Icon(Icons.file_open_outlined),
              label: const Text('Import'),
            ),
        ],
      ),
      floatingActionButton: ListenableBuilder(
        listenable: repo,
        builder: (_, _) => FloatingActionButton(
          onPressed: repo.isLoading || repo.loadError != null
              ? null
              : () => _edit(context, null),
          child: const Icon(Icons.add),
        ),
      ),
      body: ListenableBuilder(
        listenable: repo,
        builder: (context, _) {
          if (repo.isLoading) {
            return const Center(child: CircularProgressIndicator());
          }
          if (repo.loadError != null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(repo.loadError!),
                    TextButton(
                      onPressed: repo.load,
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            );
          }
          final hosts = repo.hosts;
          if (hosts.isEmpty) {
            return const Center(child: Text('No hosts yet. Tap + to add one.'));
          }
          return ListView.separated(
            itemCount: hosts.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final h = hosts[i];
              final tile = ListTile(
                leading: Icon(
                  h.auth == AuthMethod.key ? Icons.vpn_key : Icons.password,
                ),
                title: Text(h.displayName),
                subtitle: Text(
                  h.username.isEmpty
                      ? h.hostname
                      : '${h.username}@${h.hostname}:${h.port}',
                ),
                onTap: h.username.isEmpty
                    ? () => _edit(context, h)
                    : () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => TerminalScreen(repo: repo, host: h),
                        ),
                      ),
                trailing: PopupMenuButton<String>(
                  onSelected: (v) {
                    if (v == 'edit') _edit(context, h);
                    if (v == 'delete') _confirmDelete(context, h);
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'edit', child: Text('Edit')),
                    PopupMenuItem(value: 'delete', child: Text('Delete')),
                  ],
                ),
              );
              if (!Platform.isIOS) return tile;
              return Card(
                elevation: 0,
                margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: Column(
                  children: [
                    tile,
                    Padding(
                      padding: const EdgeInsets.only(
                        bottom: 12,
                        left: 8,
                        right: 8,
                      ),
                      child: Wrap(
                        spacing: 8,
                        children: [
                          FilledButton.tonalIcon(
                            onPressed: h.username.isEmpty
                                ? () => _edit(context, h)
                                : tile.onTap,
                            icon: const Icon(Icons.terminal),
                            label: const Text('Terminal'),
                          ),
                          FilledButton.icon(
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => MacScreen(
                                  host: h,
                                  screenStore: repo.screenStore,
                                ),
                              ),
                            ),
                            icon: const Icon(Icons.desktop_mac),
                            label: const Text('Screen'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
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
      message = 'Mac profiles imported. Existing connections were preserved.';
    } catch (_) {
      message = 'Could not import profiles. Check the file format and host names.';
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
        title: Text('Delete ${host.displayName}?'),
        content: const Text('Saved password and key will be removed too.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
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
            const SnackBar(
              content: Text('Could not delete the host. Please try again.'),
            ),
          );
        }
      }
    }
  }
}
