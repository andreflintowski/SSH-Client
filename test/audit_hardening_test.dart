import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ssh_client/data/host_repository.dart';
import 'package:ssh_client/data/screen_store.dart';
import 'package:ssh_client/data/secret_store.dart';
import 'package:ssh_client/models/host.dart';
import 'package:ssh_client/screen/mac_screen.dart';
import 'package:ssh_client/screens/host_edit_screen.dart';
import 'package:ssh_client/screens/terminal_screen.dart';
import 'package:ssh_client/ssh/ssh_session.dart';
import 'package:ssh_client/widgets/extra_keys_bar.dart';

class _MemorySecrets extends SecretStore {
  final Map<String, HostSecrets> values = {};

  @override
  Future<HostSecrets> read(String hostId) async =>
      values[hostId] ?? const HostSecrets();

  @override
  Future<void> write(String hostId, HostSecrets secrets) async {
    values[hostId] = secrets;
  }

  @override
  Future<void> delete(String hostId) async {
    values.remove(hostId);
  }
}

class _MemoryScreenStore extends ScreenStore {
  final Map<String, ScreenLogin> values = {};

  @override
  Future<ScreenLogin?> read(Host host) async => values[host.id];

  @override
  Future<void> save(Host host, ScreenLogin login) async {
    values[host.id] = login;
  }

  @override
  Future<void> forget(String id) async {
    values.remove(id);
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('HostEditScreen validates PEM key and resets trusted fingerprint',
      (t) async {
    final repo = HostRepository(
      secrets: _MemorySecrets(),
      screenStore: _MemoryScreenStore(),
    );
    const existing = Host(
      id: 'h1',
      label: 'Prod',
      hostname: '10.0.0.5',
      username: 'root',
      auth: AuthMethod.key,
      knownFingerprint: 'SHA256:existing-pin',
    );
    await repo.save(existing);

    await t.pumpWidget(
      MaterialApp(home: HostEditScreen(repo: repo, host: existing)),
    );
    await t.pumpAndSettle();

    expect(find.text('SHA256:existing-pin'), findsOneWidget);

    final usernameField = t.widget<TextField>(
      find.descendant(
        of: find.widgetWithText(TextFormField, 'Username'),
        matching: find.byType(TextField),
      ),
    );
    expect(usernameField.autofillHints, contains(AutofillHints.username));

    await t.enterText(
      find.widgetWithText(TextFormField, 'Private key (PEM / OpenSSH)'),
      'not a valid key',
    );
    await t.tap(find.widgetWithIcon(IconButton, Icons.check));
    await t.pump();
    expect(find.text('Enter a valid PEM or OpenSSH private key'), findsOneWidget);

    await t.enterText(
      find.widgetWithText(TextFormField, 'Private key (PEM / OpenSSH)'),
      '-----BEGIN OPENSSH PRIVATE KEY-----\nabc\n-----END OPENSSH PRIVATE KEY-----',
    );
    await t.ensureVisible(find.text('Reset'));
    await t.tap(find.text('Reset'));
    await t.pump();
    expect(find.text('Will be cleared on save'), findsOneWidget);

    await t.tap(find.widgetWithIcon(IconButton, Icons.check));
    await t.pumpAndSettle();

    expect(repo.hosts.single.knownFingerprint, isNull);
  });

  testWidgets('TerminalScreen renders white error text when host was deleted',
      (t) async {
    final repo = HostRepository(
      secrets: _MemorySecrets(),
      screenStore: _MemoryScreenStore(),
    );
    await repo.load();
    const deleted = Host(
      id: 'missing',
      label: 'Gone',
      hostname: '10.0.0.9',
      username: 'tester',
    );

    await t.pumpWidget(
      MaterialApp(home: TerminalScreen(repo: repo, host: deleted)),
    );
    await t.pump();

    final errorFinder = find.text('This host was deleted.');
    expect(errorFinder, findsOneWidget);
    final text = t.widget<Text>(errorFinder);
    expect(text.style?.color, Colors.white);
  });

  testWidgets('ExtraKeysBar toggles sticky Ctrl and shows extra symbols',
      (t) async {
    final session = SshSession(
      host: const Host(
        id: 'x',
        label: 'Test',
        hostname: '127.0.0.1',
        username: 'u',
      ),
      secrets: const HostSecrets(),
      onHostKey: (_, _, _) async => false,
      onFingerprintAccepted: (_) async {},
    );
    addTearDown(session.dispose);

    await t.pumpWidget(
      MaterialApp(home: Scaffold(body: ExtraKeysBar(session: session))),
    );

    expect(find.text(r'\'), findsOneWidget);
    expect(find.text('_'), findsOneWidget);
    expect(find.text(r'$'), findsOneWidget);

    expect(session.ctrlArmed, isFalse);
    await t.tap(find.text('Ctrl'));
    await t.pump();
    expect(session.ctrlArmed, isTrue);
  });

  testWidgets('MacScreen warns and asks confirmation for public hosts',
      (t) async {
    final store = _MemoryScreenStore();
    const publicHost = Host(
      id: 'pub',
      label: 'Public Mac',
      hostname: '8.8.8.8',
      username: 'tester',
    );

    await store.save(publicHost, (username: 'tester', password: 'saved'));
    await t.pumpWidget(
      MaterialApp(home: MacScreen(host: publicHost, screenStore: store)),
    );
    await t.pumpAndSettle();

    expect(
      find.textContaining('VNC screen and keyboard traffic is unencrypted'),
      findsOneWidget,
    );

    await t.enterText(
      find.widgetWithText(TextField, 'Mac password'),
      'secret',
    );
    await t.tap(find.text('Sign in'));
    await t.pumpAndSettle();

    expect(find.text('Unencrypted VNC connection'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();

    expect(find.text('Sign in'), findsOneWidget);
  });
}
