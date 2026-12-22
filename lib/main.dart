import 'dart:async';

import 'package:flutter/material.dart';

import 'data/host_repository.dart';
import 'screens/hosts_screen.dart';
import 'widgets/finish.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final repo = HostRepository();
  runApp(SshApp(repo: repo));
  unawaited(repo.load());
}

class SshApp extends StatelessWidget {
  final HostRepository repo;

  const SshApp({super.key, required this.repo});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SSH',
      debugShowCheckedModeBanner: false,
      theme: finish(Brightness.light),
      darkTheme: finish(Brightness.dark),
      home: HostsScreen(repo: repo),
    );
  }
}
