import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ssh_client/data/screen_store.dart';
import 'package:ssh_client/models/host.dart';
import 'package:ssh_client/screen/mac_screen.dart';
import 'package:ssh_client/screen/screen_warmup.dart';

const host = Host(
  id: 'sample',
  label: 'Mac',
  hostname: '100.64.0.8',
  username: '',
);

class _DelayedStore extends ScreenStore {
  final login = Completer<ScreenLogin?>();
  @override
  Future<ScreenLogin?> read(Host host) => login.future;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('only the unchanged, last saved tailnet IP is eligible', () async {
    final calls = <String>[];
    Future<void> start(Host h) => ScreenWarmup(
      dial: (ip, port) async {
        calls.add('${ip.address}:$port');
        throw const SocketException('offline');
      },
    ).start([h]);

    await start(host);
    for (final name in [
      '100.63.255.255',
      '100.128.0.0',
      '192.168.1.1',
      'example.ts.net',
      '203.0.113.8',
      '127.0.0.1',
      '::1',
    ]) {
      final h = host.copyWith(hostname: name);
      await ScreenWarmup.remember(h);
      await start(h);
    }
    await ScreenWarmup.remember(host);
    await start(host.copyWith(hostname: '100.64.0.9'));
    await start(Host.fromJson({...host.toJson(), 'id': 'replacement'}));
    expect(calls, isEmpty);
    await start(host);
    await ScreenWarmup.forget(host.id);
    await start(host);
    expect(calls, ['100.64.0.8:5900']);
  });

  test(
    'warmup closes TCP without sending any data and ignores rapid resumes',
    () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);
      var attempts = 0;
      final warmup = ScreenWarmup(
        dial: (ip, port) {
          attempts++;
          return Socket.startConnect(server.address, server.port);
        },
      );
      final accepted = server.first;
      await ScreenWarmup.remember(host);
      await warmup.start([host]);
      final socket = await accepted;
      addTearDown(socket.destroy);
      expect(
        await socket.toList().timeout(const Duration(seconds: 3)),
        isEmpty,
      );
      await warmup.start([host]);
      expect(attempts, 1);
    },
  );

  for (final cancel in [true, false]) {
    testWidgets('pending socket closes on ${cancel ? "cancel" : "timeout"}', (
      t,
    ) async {
      final pending = Completer<Socket>();
      var cancellations = 0;
      final warmup = ScreenWarmup(
        dial: (ip, port) async => ConnectionTask.fromSocket(pending.future, () {
          cancellations++;
          pending.completeError(const SocketException('cancelled'));
        }),
      );
      await ScreenWarmup.remember(host);
      final done = warmup.start([host]);
      await t.pump();
      expect(cancellations, 0);
      if (cancel) warmup.cancel();
      await t.pump(const Duration(seconds: 2));
      await done;
      expect(cancellations, 1);
    });
  }

  for (final saved in [true, false]) {
    testWidgets('canvas can start before Keychain, saved login: $saved', (
      t,
    ) async {
      final store = _DelayedStore();
      final messenger = t.binding.defaultBinaryMessenger;
      final calls = <String>[];
      MethodChannel? screen;
      messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
        call,
      ) async {
        if (call.method == 'create') {
          screen = MethodChannel('ssh_client/screen/${call.arguments["id"]}');
          messenger.setMockMethodCallHandler(screen!, (call) async {
            calls.add(call.method);
            return null;
          });
        }
        return null;
      });
      await t.pumpWidget(
        MaterialApp(
          home: MacScreen(host: host, screenStore: store),
        ),
      );
      await t.pump();
      expect(screen, isNotNull);
      expect(calls, isEmpty);
      store.login.complete(
        saved ? (username: 'tester', password: 'fixture') : null,
      );
      await t.pump();
      await t.pump();
      expect(calls, saved ? ['connect'] : isEmpty);
      if (saved) {
        final response = Completer<void>();
        await messenger.handlePlatformMessage(
          screen!.name,
          const StandardMethodCodec().encodeMethodCall(
            const MethodCall('status', 'ready'),
          ),
          (_) => response.complete(),
        );
        await t.pump();
        await response.future;
        await t.tap(find.byType(PopupMenuButton<String>));
        await t.pumpAndSettle();
        await t.tap(find.text('Controls'));
        await t.pumpAndSettle();
        expect(find.textContaining('First frame in '), findsOneWidget);
        expect(calls, ['connect']);
        var attempts = 0;
        await ScreenWarmup(
          dial: (ip, port) async {
            attempts++;
            throw const SocketException('offline');
          },
        ).start([host]);
        expect(attempts, 1);
      } else {
        expect(find.text('Sign in'), findsOneWidget);
      }
      await t.pumpWidget(const SizedBox());
    });
  }
}
