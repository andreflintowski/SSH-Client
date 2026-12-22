import '../widgets/finish.dart';

import 'dart:math';

import 'package:flutter/material.dart';

import '../data/host_repository.dart';
import '../models/host.dart';

class HostEditScreen extends StatefulWidget {
  final HostRepository repo;
  final Host? host;

  const HostEditScreen({super.key, required this.repo, this.host});

  @override
  State<HostEditScreen> createState() => _HostEditScreenState();
}

class _HostEditScreenState extends State<HostEditScreen> {
  final _form = GlobalKey<FormState>();
  late final _hostId = widget.host?.id ?? _newId();
  late final _label = TextEditingController(text: widget.host?.label);
  late final _hostname = TextEditingController(text: widget.host?.hostname);
  late final _port = TextEditingController(text: '${widget.host?.port ?? 22}');
  late final _username = TextEditingController(text: widget.host?.username);
  final _password = TextEditingController();
  final _privateKey = TextEditingController();
  final _passphrase = TextEditingController();
  late AuthMethod _auth = widget.host?.auth ?? AuthMethod.password;
  bool _obscure = true;
  bool _loadingSecrets = false;
  bool _saving = false;
  bool _resetFingerprint = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    if (widget.host != null) _loadSecrets();
  }

  Future<void> _loadSecrets() async {
    setState(() {
      _loadingSecrets = true;
      _loadError = null;
    });
    try {
      final secrets = await widget.repo.secrets
          .read(widget.host!.id)
          .timeout(widget.repo.storageTimeout);
      if (!mounted) return;
      setState(() {
        _password.text = secrets.password ?? '';
        _privateKey.text = secrets.privateKey ?? '';
        _passphrase.text = secrets.passphrase ?? '';
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => _loadError = copy(
            'Could not read saved credentials. Unlock your device and retry.',
            'Разблокируйте устройство и повторите попытку чтения пароля или ключа.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _loadingSecrets = false);
    }
  }

  @override
  void dispose() {
    for (final c in [
      _label,
      _hostname,
      _port,
      _username,
      _password,
      _privateKey,
      _passphrase,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving ||
        _loadingSecrets ||
        _loadError != null ||
        !_form.currentState!.validate()) {
      return;
    }
    final old = widget.host;
    final hostname = _hostname.text.trim();
    final port = int.parse(_port.text.trim());
    final host = Host(
      id: _hostId,
      label: _label.text.trim(),
      hostname: hostname,
      port: port,
      username: _username.text.trim(),
      auth: _auth,
      // A different server address means a different host key.
      knownFingerprint:
          (!_resetFingerprint &&
              old != null &&
              old.hostname == hostname &&
              old.port == port)
          ? old.knownFingerprint
          : null,
    );
    setState(() => _saving = true);
    try {
      await widget.repo.save(
        host,
        newSecrets: HostSecrets(
          password: _auth == AuthMethod.password ? _password.text : null,
          privateKey: _auth == AuthMethod.key ? _privateKey.text.trim() : null,
          passphrase: _auth == AuthMethod.key ? _passphrase.text : null,
        ),
      );
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              copy(
                'Could not save the host. Please try again.',
                'Не удалось сохранить хост. Попробуйте ещё раз.',
              ),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _newId() {
    final r = Random.secure();
    return List.generate(
      16,
      (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  String? _validatePrivateKey(String? v) {
    final trimmed = v?.trim() ?? '';
    if (trimmed.isEmpty) return copy('Required', 'Обязательное поле');
    if (!trimmed.contains('-----BEGIN ') ||
        !trimmed.contains('PRIVATE KEY-----')) {
      return copy(
        'Enter a valid PEM or OpenSSH private key',
        'Введите закрытый ключ PEM или OpenSSH',
      );
    }
    return null;
  }

  String? _required(String? v) => (v == null || v.trim().isEmpty)
      ? copy('Required', 'Обязательное поле')
      : null;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.host == null
              ? copy('New host', 'Новый хост')
              : copy('Edit host', 'Изменить хост'),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.check),
            tooltip: copy('Save', 'Сохранить'),
            onPressed: _loadingSecrets || _loadError != null || _saving
                ? null
                : _save,
          ),
        ],
      ),
      body: _loadingSecrets
          ? const Center(child: CircularProgressIndicator())
          : _loadError != null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_loadError!),
                  TextButton(
                    onPressed: _loadSecrets,
                    child: Text(copy('Retry', 'Повторить')),
                  ),
                ],
              ),
            )
          : Form(
              key: _form,
              child: AutofillGroup(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 580),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextFormField(
                            controller: _label,
                            decoration: InputDecoration(
                              labelText: copy(
                                'Label (optional)',
                                'Название (необязательно)',
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _hostname,
                            decoration: InputDecoration(
                              labelText: copy('Host or IP', 'Хост или IP'),
                            ),
                            keyboardType: TextInputType.url,
                            autocorrect: false,
                            validator: _required,
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _port,
                            decoration: InputDecoration(
                              labelText: copy('Port', 'Порт'),
                            ),
                            keyboardType: TextInputType.number,
                            validator: (v) {
                              final p = int.tryParse(v ?? '');
                              return (p == null || p < 1 || p > 65535)
                                  ? '1-65535'
                                  : null;
                            },
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _username,
                            decoration: InputDecoration(
                              labelText: copy('Username', 'Имя пользователя'),
                            ),
                            autocorrect: false,
                            autofillHints: const [AutofillHints.username],
                            validator: _required,
                          ),
                          const SizedBox(height: 16),
                          SegmentedButton<AuthMethod>(
                            segments: [
                              ButtonSegment(
                                value: AuthMethod.password,
                                label: Text(copy('Password', 'Пароль')),
                              ),
                              ButtonSegment(
                                value: AuthMethod.key,
                                label: Text(copy('SSH key', 'Ключ SSH')),
                              ),
                            ],
                            selected: {_auth},
                            onSelectionChanged: (s) =>
                                setState(() => _auth = s.first),
                          ),
                          const SizedBox(height: 8),
                          if (_auth == AuthMethod.password)
                            TextFormField(
                              controller: _password,
                              obscureText: _obscure,
                              autofillHints: const [AutofillHints.password],
                              decoration: InputDecoration(
                                labelText: copy('Password', 'Пароль'),
                                suffixIcon: IconButton(
                                  icon: Icon(
                                    _obscure
                                        ? Icons.visibility
                                        : Icons.visibility_off,
                                  ),
                                  onPressed: () =>
                                      setState(() => _obscure = !_obscure),
                                ),
                              ),
                            )
                          else ...[
                            TextFormField(
                              controller: _privateKey,
                              decoration: InputDecoration(
                                labelText: copy(
                                  'Private key (PEM / OpenSSH)',
                                  'Закрытый ключ (PEM / OpenSSH)',
                                ),
                                hintText: '-----BEGIN OPENSSH PRIVATE KEY-----',
                              ),
                              minLines: 4,
                              maxLines: 10,
                              autocorrect: false,
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 12,
                              ),
                              validator: _validatePrivateKey,
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              controller: _passphrase,
                              obscureText: true,
                              decoration: InputDecoration(
                                labelText: copy(
                                  'Key passphrase (optional)',
                                  'Пароль ключа (необязательно)',
                                ),
                              ),
                            ),
                          ],
                          if (widget.host?.knownFingerprint != null) ...[
                            const SizedBox(height: 16),
                            Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        copy(
                                          'Trusted host key',
                                          'Доверенный ключ сервера',
                                        ),
                                        style: Theme.of(context)
                                            .textTheme
                                            .labelMedium,
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        _resetFingerprint
                                            ? copy(
                                                'Will be cleared on save',
                                                'Сбросится при сохранении',
                                              )
                                            : widget.host!.knownFingerprint!,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall,
                                      ),
                                    ],
                                  ),
                                ),
                                TextButton(
                                  onPressed: _resetFingerprint
                                      ? null
                                      : () => setState(
                                          () => _resetFingerprint = true,
                                        ),
                                  child: Text(copy('Reset', 'Сбросить')),
                                ),
                              ],
                            ),
                          ],
                          const SizedBox(height: 16),
                          Text(
                            copy(
                              'Passwords and keys are stored in the iOS Keychain / Android Keystore.',
                              'Пароли и ключи защищены Связкой ключей iOS или хранилищем Android.',
                            ),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}
