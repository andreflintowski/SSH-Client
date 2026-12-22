import 'package:flutter/foundation.dart';

import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/screen_store.dart';
import '../models/host.dart';

class MacScreen extends StatefulWidget {
  final Host host;
  const MacScreen({super.key, required this.host});
  @override
  State<MacScreen> createState() => _MacScreenState();
}

class _MacScreenState extends State<MacScreen> with WidgetsBindingObserver {
  final _user = TextEditingController();
  final _password = TextEditingController();
  MethodChannel? _channel;
  ScreenLogin? _login;
  bool _remember = false;
  bool _paused = false;
  bool _loading = true;
  String _status = 'login';
  String? _error;
  Future<void> _writes = Future.value();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _user.text = widget.host.username;
    _load();
  }

  Future<void> _load() async {
    try {
      final login = await ScreenStore.read(widget.host);
      if (!mounted) return;
      if (login != null) {
        _user.text = login.username;
        _login = login;
        _status = 'connecting';
      }
    } catch (_) {
      _error = 'Не удалось прочитать Связку ключей.';
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _channel?.setMethodCallHandler(null);
    _channel?.invokeMethod<void>('stop');
    _user.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _paused) {
      setState(() => _paused = false);
      if (_login != null && _status != 'error') _connect();
    } else if (state != AppLifecycleState.resumed && !_paused) {
      setState(() => _paused = true);
      _channel?.invokeMethod<void>('stop');
    }
  }

  void _save(ScreenLogin? login) {
    final host = widget.host;
    _writes = _writes
        .then((_) async {
          if (login == null) {
            await ScreenStore.forget(host.id);
          } else {
            await ScreenStore.save(host, login);
          }
        })
        .catchError((Object _) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Не удалось обновить Связку ключей.'),
              ),
            );
          }
        });
  }

  void _created(int id) {
    if (!mounted) return;
    final channel = MethodChannel('ssh_client/screen/$id');
    _channel = channel;
    channel.setMethodCallHandler((call) async {
      if (!mounted ||
          _paused ||
          channel != _channel ||
          call.method != 'status') {
        return;
      }
      final status = call.arguments as String;
      if (status == 'ready') {
        if (_remember) _save(_login);
        _remember = false;
        setState(() => _status = 'ready');
      } else if (status == 'authentication') {
        _reset('Mac отклонил вход. Проверьте имя, пароль и право доступа.');
      } else {
        setState(() {
          _status = 'error';
          _error = switch (status) {
            'unreachable' =>
              'Mac недоступен. Проверьте Tailscale и «Общий экран».',
            'unsupported' =>
              'Сервер не поддерживает вход с учётной записью Mac.',
            'timeout' => 'Mac не прислал изображение вовремя.',
            _ => 'Соединение с Mac прервано.',
          };
        });
      }
    });
    _connect();
  }

  void _reset(String? error) {
    _channel?.setMethodCallHandler(null);
    _channel?.invokeMethod<void>('stop');
    _channel = null;
    _save(null);
    setState(() {
      _login = null;
      _status = 'login';
      _error = error;
      _remember = false;
    });
  }

  Future<void> _connect() async {
    final login = _login;
    final channel = _channel;
    if (_paused || login == null || channel == null) return;
    setState(() => _status = 'connecting');
    try {
      await channel.invokeMethod<void>('connect', {
        'hostname': widget.host.hostname,
        'username': login.username,
        'password': login.password,
      });
    } catch (_) {
      if (mounted && channel == _channel) {
        setState(() {
          _status = 'error';
          _error = 'Не удалось открыть экран.';
        });
      }
    }
  }

  void _submit() {
    if (_user.text.trim().isEmpty || _password.text.isEmpty) {
      setState(() => _error = 'Введите имя и пароль Mac.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _login = (username: _user.text.trim(), password: _password.text);
      _password.clear();
      _status = 'connecting';
      _error = null;
    });
  }

  Widget _form() => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Общий экран',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            Text(widget.host.hostname),
            const SizedBox(height: 16),
            TextField(
              controller: _user,
              autocorrect: false,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Имя пользователя Mac',
              ),
            ),
            TextField(
              controller: _password,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              onSubmitted: (_) => _submit(),
              decoration: const InputDecoration(labelText: 'Пароль Mac'),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _remember,
              title: const Text('Сохранить в Связке ключей'),
              onChanged: (v) => setState(() => _remember = v ?? false),
            ),
            if (_error != null)
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            const SizedBox(height: 16),
            FilledButton(onPressed: _submit, child: const Text('Войти')),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.host.displayName),
      actions: [
        if (_status == 'ready')
          IconButton(
            tooltip: 'Клавиатура',
            icon: const Icon(Icons.keyboard),
            onPressed: () => _channel?.invokeMethod<void>('keyboard'),
          ),
        if (_login != null)
          PopupMenuButton<String>(
            onSelected: (action) {
              if (action == 'retry') _connect();
              if (action == 'forget') _reset(null);
              if (action == 'help') {
                showDialog<void>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('Управление'),
                    content: const Text(
                      'Тап — клик. Удерживайте и ведите, чтобы перетащить. Два пальца — прокрутка. Щипок — масштаб. Один палец — сдвиг увеличенного экрана.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Понятно'),
                      ),
                    ],
                  ),
                );
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'help', child: Text('Управление')),
              PopupMenuItem(value: 'retry', child: Text('Переподключиться')),
              PopupMenuItem(
                value: 'forget',
                child: Text('Забыть пароль экрана'),
              ),
            ],
          ),
      ],
    ),
    body: Stack(
      fit: StackFit.expand,
      children: [
        if (_loading)
          const Center(child: CircularProgressIndicator())
        else if (_login == null)
          _form()
        else ...[
          UiKitView(
            viewType: 'ssh_client/screen',
            onPlatformViewCreated: _created,
            gestureRecognizers: {
              Factory<EagerGestureRecognizer>(EagerGestureRecognizer.new),
            },
          ),
          if (_status != 'ready')
            ColoredBox(
              color: Theme.of(context).colorScheme.surface,
              child: Center(
                child: _status == 'connecting'
                    ? const CircularProgressIndicator()
                    : Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(_error ?? '', textAlign: TextAlign.center),
                            FilledButton(
                              onPressed: _connect,
                              child: const Text('Повторить'),
                            ),
                          ],
                        ),
                      ),
              ),
            ),
        ],
        if (_paused) const ColoredBox(color: Colors.black),
      ],
    ),
  );
}
