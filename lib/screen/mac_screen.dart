import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/mac_profiles.dart';
import '../widgets/host_action.dart';
import '../widgets/finish.dart';
import '../data/screen_store.dart';
import '../models/host.dart';
import 'screen_warmup.dart';

class MacScreen extends StatefulWidget {
  final Host host;
  final ScreenStore screenStore;

  const MacScreen({
    super.key,
    required this.host,
    this.screenStore = const ScreenStore(),
  });

  @override
  State<MacScreen> createState() => _MacScreenState();
}

class _MacScreenState extends State<MacScreen> with WidgetsBindingObserver {
  // Local only. Include canvas/Keychain preparation on automatic sign-in,
  // but never count time spent typing a password or waiting in background.
  final _firstFrame = Stopwatch()..start();
  final _user = TextEditingController();
  final _password = TextEditingController();
  MethodChannel? _channel;
  ScreenLogin? _login;
  bool _remember = false;
  bool _savedLogin = false;
  bool _paused = false;
  bool _loading = true;
  bool _confirmingInsecure = false;
  String _status = 'login';
  String? _error;
  Future<void> _writes = Future.value();

  bool get _isPrivate => isPrivateOrTailnetHost(widget.host.hostname);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _user.text = widget.host.username;
    _load();
  }

  Future<void> _load() async {
    try {
      final login = await widget.screenStore.read(widget.host);
      if (!mounted) return;
      if (login != null) {
        _user.text = login.username;
        if (_isPrivate) {
          _login = login;
          _savedLogin = true;
          _status = 'connecting';
        } else {
          // Do not auto-connect over unencrypted VNC to a non-private host.
          _password.text = login.password;
          _remember = true;
        }
      }
    } catch (_) {
      _error = copy(
        'Could not read Keychain.',
        'Не удалось прочитать Связку ключей.',
      );
    }
    if (!mounted) return;
    setState(() => _loading = false);
    if (_login != null) {
      unawaited(_connect());
    } else {
      _firstFrame.stop();
      _channel?.setMethodCallHandler(null);
      _channel = null;
    }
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
      _firstFrame.stop();
      setState(() => _paused = true);
      _channel?.invokeMethod<void>('stop');
      // Consent to unencrypted traffic covers only the foreground session.
      final login = _login;
      if (!_isPrivate && login != null) {
        _channel?.setMethodCallHandler(null);
        _channel = null;
        _password.text = login.password;
        _login = null;
        _status = 'login';
        _error = null;
      }
    }
  }

  void _save(ScreenLogin? login) {
    final host = widget.host;
    final store = widget.screenStore;
    _writes = _writes
        .then((_) async {
          if (login == null) {
            await store.forget(host.id);
          } else {
            await store.save(host, login);
            await ScreenWarmup.remember(host);
          }
        })
        .catchError((Object _) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  copy(
                    'Could not update Keychain.',
                    'Не удалось обновить Связку ключей.',
                  ),
                ),
              ),
            );
          }
        });
  }

  void _created(int id) {
    if (!mounted || (!_loading && _login == null)) return;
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
        _firstFrame.stop();
        if (_remember) {
          _save(_login);
        } else if (_savedLogin) {
          unawaited(ScreenWarmup.remember(widget.host));
        }
        _remember = false;
        setState(() => _status = 'ready');
      } else if (status == 'authentication') {
        _reset(
          copy(
            'Mac rejected sign-in. Check username, password, and Screen Sharing permissions.',
            'Mac отклонил вход. Проверьте имя, пароль и разрешение на общий экран.',
          ),
        );
      } else {
        setState(() {
          _status = 'error';
          _error = switch (status) {
            'unreachable' => copy(
              'Mac is unreachable. Check Tailscale and Screen Sharing.',
              'Mac недоступен. Проверьте Tailscale и «Общий экран».',
            ),
            'unsupported' => copy(
              'The server does not support Mac account sign-in (ARD).',
              'Сервер не поддерживает вход под учётной записью Mac.',
            ),
            'timeout' => copy(
              'Mac did not send a screen frame in time.',
              'Mac не прислал изображение вовремя.',
            ),
            _ => copy(
              'Connection to Mac was closed.',
              'Соединение с Mac закрыто.',
            ),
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
      _savedLogin = false;
      _status = 'login';
      _error = error;
      _remember = false;
    });
  }

  Future<void> _connect() async {
    final login = _login;
    final channel = _channel;
    if (_paused || login == null || channel == null) return;
    if (!_firstFrame.isRunning || _status != 'connecting') {
      _firstFrame
        ..reset()
        ..start();
    }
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
          _error = copy(
            'Could not open Screen Sharing.',
            'Не удалось открыть общий экран.',
          );
        });
      }
    }
  }

  Future<void> _submit() async {
    if (_confirmingInsecure) return;
    final username = _user.text.trim();
    final password = _password.text;
    if (username.isEmpty || password.isEmpty) {
      setState(
        () => _error = copy(
          'Enter Mac username and password.',
          'Введите имя пользователя и пароль Mac.',
        ),
      );
      return;
    }
    if (!_isPrivate) {
      _confirmingInsecure = true;
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(
            copy(
              'Unencrypted VNC connection',
              'Незашифрованное подключение VNC',
            ),
          ),
          content: Text(
            copy(
              '${widget.host.hostname} does not look like a Tailscale or private network address. '
                  'VNC screen and keyboard traffic is unencrypted after login. Continue anyway?',
              '${widget.host.hostname} за пределами частной сети или Tailscale. После входа VNC не шифрует изображение и нажатия клавиш. Продолжить?',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(copy('Cancel', 'Отмена')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(copy('Connect anyway', 'Всё равно подключиться')),
            ),
          ],
        ),
      );
      _confirmingInsecure = false;
      if (ok != true || !mounted) return;
    }
    if (!mounted) return;
    _firstFrame
      ..reset()
      ..start();
    FocusScope.of(context).unfocus();
    setState(() {
      _login = (username: username, password: password);
      _password.clear();
      _status = 'connecting';
      _error = null;
    });
  }

  Widget _sendKeyButton(String label, int keysym) => InkWell(
    onTap: () => _channel?.invokeMethod<void>('key', {'code': keysym}),
    child: Container(
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Text(
        label,
        style: const TextStyle(color: Colors.white, fontSize: 14),
      ),
    ),
  );

  bool _keys = false;
  Widget _controls(BuildContext context) => SafeArea(
    top: false,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedSize(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          child: _keys ? _quickKeysBar() : const SizedBox.shrink(),
        ),
        Padding(
          padding: const EdgeInsets.all(6),
          child: Material(
            borderRadius: BorderRadius.circular(32),
            color: const Color(0xff1d1e23),
            child: IconTheme(
              data: const IconThemeData(color: Colors.white),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    color: Colors.white,
                    tooltip: copy('Keyboard', 'Клавиатура'),
                    onPressed: () => _channel?.invokeMethod<void>('keyboard'),
                    icon: const Icon(Icons.keyboard_outlined),
                  ),
                  IconButton(
                    color: Colors.white,
                    tooltip: copy('Zoom', 'Масштаб'),
                    onPressed: () => _channel?.invokeMethod<void>('zoom'),
                    icon: const Icon(Icons.zoom_in),
                  ),
                  IconButton(
                    color: Colors.white,
                    tooltip: copy('Extra keys', 'Дополнительные клавиши'),
                    isSelected: _keys,
                    onPressed: () => setState(() => _keys = !_keys),
                    icon: Icon(
                      _keys ? Icons.expand_more : Icons.keyboard_command_key,
                    ),
                  ),
                  IconButton(
                    color: Colors.white,
                    tooltip: copy('Reconnect', 'Переподключиться'),
                    onPressed: _connect,
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _quickKeysBar() => SafeArea(
    top: false,
    bottom: false,
    child: Material(
      color: const Color(0xFF1E1E1E),
      child: SizedBox(
        height: 44,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: [
            _sendKeyButton('Esc', 0xFF1B),
            _sendKeyButton('Tab', 0xFF09),
            _sendKeyButton('Cmd', 0xFFEB),
            _sendKeyButton('Ctrl', 0xFFE3),
            _sendKeyButton('Opt', 0xFFE9),
            _sendKeyButton('↑', 0xFF52),
            _sendKeyButton('↓', 0xFF54),
            _sendKeyButton('←', 0xFF51),
            _sendKeyButton('→', 0xFF53),
          ],
        ),
      ),
    ),
  );

  Widget _form() => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: AutofillGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                copy('Screen Sharing', 'Общий экран'),
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 8),
              Text(widget.host.hostname),
              if (!_isPrivate) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    copy(
                      'Warning: VNC screen and keyboard traffic is unencrypted. '
                          'Only connect over Tailscale, VPN, or a trusted local network.',
                      'После входа VNC передаёт изображение и нажатия клавиш без шифрования. Используйте Tailscale, VPN или доверенную локальную сеть.',
                    ),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onErrorContainer,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              TextField(
                controller: _user,
                autocorrect: false,
                autofillHints: const [AutofillHints.username],
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText: copy('Mac username', 'Имя пользователя Mac'),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _password,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                autofillHints: const [AutofillHints.password],
                onSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                  labelText: copy('Mac password', 'Пароль Mac'),
                ),
              ),
              const SizedBox(height: 12),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _remember,
                title: Text(
                  copy('Save in Keychain', 'Сохранить в Связке ключей'),
                ),
                onChanged: (v) => setState(() => _remember = v ?? false),
              ),
              if (_error != null)
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              const SizedBox(height: 16),
              HostAction(
                onPressed: _submit,
                icon: Icons.desktop_mac_outlined,
                label: copy('Sign in', 'Войти'),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: _status == 'ready' ? Colors.black : null,
    appBar: AppBar(
      title: SessionTitle(widget.host.displayName, copy('Screen', 'Экран')),
      actions: [
        if (_login != null)
          PopupMenuButton<String>(
            onSelected: (action) {
              if (action == 'retry') _connect();
              if (action == 'forget') _reset(null);
              if (action == 'help') {
                final ms = _firstFrame.elapsedMilliseconds;
                final timing = _status == 'ready' && !_paused
                    ? '\n\n${copy("First frame in $ms ms", "Первый кадр за $ms мс")}'
                    : '';
                showDialog<void>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    scrollable: true,
                    title: Text(copy('Controls', 'Управление')),
                    content: Text(
                      copy(
                            'Tap to click. Two-finger tap for right-click. Hold and drag to move items. '
                                'Two fingers to scroll. Pinch to zoom. One finger pans when zoomed.',
                            'Касание — клик, двумя пальцами — правый клик. Удерживайте и ведите, чтобы перетащить. Два пальца — прокрутка, щипок — масштаб. Один палец сдвигает увеличенный экран.',
                          ) +
                          timing,
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: Text(copy('Got it', 'Понятно')),
                      ),
                    ],
                  ),
                );
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'help',
                child: Text(copy('Controls', 'Управление')),
              ),
              PopupMenuItem(
                value: 'retry',
                child: Text(copy('Reconnect', 'Переподключиться')),
              ),
              PopupMenuItem(
                value: 'forget',
                child: Text(
                  copy('Forget screen password', 'Забыть пароль экрана'),
                ),
              ),
            ],
          ),
      ],
    ),
    body: Stack(
      fit: StackFit.expand,
      children: [
        // Create the native canvas in parallel with the Keychain lookup.
        // No connection is sent until both the view and a login are ready.
        if (_loading && !_isPrivate)
          const Center(child: CircularProgressIndicator())
        else if (!_loading && _login == null)
          _form()
        else
          Column(
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    UiKitView(
                      viewType: 'ssh_client/screen',
                      onPlatformViewCreated: _created,
                      gestureRecognizers: {
                        Factory<EagerGestureRecognizer>(
                          EagerGestureRecognizer.new,
                        ),
                      },
                    ),
                    if (_status != 'ready')
                      ColoredBox(
                        color: Theme.of(context).colorScheme.surface,
                        child: Center(
                          child: _loading || _status == 'connecting'
                              ? const CircularProgressIndicator(strokeWidth: 2)
                              : Padding(
                                  padding: const EdgeInsets.all(24),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        _error ?? '',
                                        textAlign: TextAlign.center,
                                      ),
                                      const SizedBox(height: 12),
                                      ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          maxWidth: 300,
                                        ),
                                        child: HostAction(
                                          onPressed: _connect,
                                          icon: Icons.refresh,
                                          label: copy('Retry', 'Повторить'),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                        ),
                      ),
                  ],
                ),
              ),
              if (_status == 'ready') _controls(context),
            ],
          ),
        if (_paused) const ColoredBox(color: Colors.black),
      ],
    ),
  );
}
