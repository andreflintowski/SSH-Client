import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/mac_profiles.dart';
import '../data/screen_store.dart';
import '../models/host.dart';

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
  final _user = TextEditingController();
  final _password = TextEditingController();
  MethodChannel? _channel;
  ScreenLogin? _login;
  bool _remember = false;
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
          _status = 'connecting';
        } else {
          // Do not auto-connect over unencrypted VNC to a non-private host.
          _password.text = login.password;
          _remember = true;
        }
      }
    } catch (_) {
      _error = 'Could not read Keychain.';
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
          }
        })
        .catchError((Object _) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Could not update Keychain.')),
            );
          }
        });
  }

  void _created(int id) {
    if (!mounted || _login == null) return;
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
        _reset('Mac rejected sign-in. Check username, password, and Screen Sharing permissions.');
      } else {
        setState(() {
          _status = 'error';
          _error = switch (status) {
            'unreachable' =>
              'Mac is unreachable. Check Tailscale and Screen Sharing.',
            'unsupported' =>
              'The server does not support Mac account sign-in (ARD).',
            'timeout' => 'Mac did not send a screen frame in time.',
            _ => 'Connection to Mac was closed.',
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
          _error = 'Could not open Screen Sharing.';
        });
      }
    }
  }

  Future<void> _submit() async {
    if (_confirmingInsecure) return;
    final username = _user.text.trim();
    final password = _password.text;
    if (username.isEmpty || password.isEmpty) {
      setState(() => _error = 'Enter Mac username and password.');
      return;
    }
    if (!_isPrivate) {
      _confirmingInsecure = true;
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Unencrypted VNC connection'),
          content: Text(
            '${widget.host.hostname} does not look like a Tailscale or private network address. '
            'VNC screen and keyboard traffic is unencrypted after login. Continue anyway?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Connect anyway'),
            ),
          ],
        ),
      );
      _confirmingInsecure = false;
      if (ok != true || !mounted) return;
    }
    if (!mounted) return;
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

  Widget _quickKeysBar() => SafeArea(
        top: false,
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
                    'Screen Sharing',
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
                        'Warning: VNC screen and keyboard traffic is unencrypted. '
                        'Only connect over Tailscale, VPN, or a trusted local network.',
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
                    decoration: const InputDecoration(labelText: 'Mac username'),
                  ),
                  TextField(
                    controller: _password,
                    obscureText: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    autofillHints: const [AutofillHints.password],
                    onSubmitted: (_) => _submit(),
                    decoration: const InputDecoration(labelText: 'Mac password'),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _remember,
                    title: const Text('Save in Keychain'),
                    onChanged: (v) => setState(() => _remember = v ?? false),
                  ),
                  if (_error != null)
                    Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: _submit,
                    child: const Text('Sign in'),
                  ),
                ],
              ),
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
                tooltip: 'Keyboard',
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
                        title: const Text('Controls'),
                        content: const Text(
                          'Tap to click. Two-finger tap for right-click. Hold and drag to move items. '
                          'Two fingers to scroll. Pinch to zoom. One finger pans when zoomed.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx),
                            child: const Text('Got it'),
                          ),
                        ],
                      ),
                    );
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'help', child: Text('Controls')),
                  PopupMenuItem(value: 'retry', child: Text('Reconnect')),
                  PopupMenuItem(
                    value: 'forget',
                    child: Text('Forget screen password'),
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
                              child: _status == 'connecting'
                                  ? const CircularProgressIndicator()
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
                                          FilledButton(
                                            onPressed: _connect,
                                            child: const Text('Retry'),
                                          ),
                                        ],
                                      ),
                                    ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (_status == 'ready') _quickKeysBar(),
                ],
              ),
            if (_paused) const ColoredBox(color: Colors.black),
          ],
        ),
      );
}
