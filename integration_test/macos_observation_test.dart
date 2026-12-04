import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:privacy_firewall/app/privacy_firewall_app.dart';
import 'package:privacy_firewall/domain/activity/observation_snapshot.dart';
import 'package:privacy_firewall/platform/desktop/native_desktop_service.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'real loopback socket is observed and flagged locally without DNS or interception',
    (tester) async {
      const service = NativeDesktopService();
      final listener = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final accepted = Completer<Socket>();
      final subscription = listener.listen((socket) {
        if (!accepted.isCompleted) accepted.complete(socket);
      });
      Socket? client;
      Socket? server;
      String? flagId;
      try {
        client = await Socket.connect(
          InternetAddress.loopbackIPv4,
          listener.port,
        );
        server = await accepted.future.timeout(const Duration(seconds: 5));
        client.write('local-test-only');
        await client.flush();
        flagId = await service.addFlag(
          pattern: '127.0.0.1',
          name: 'Local integration probe',
        );
        expect(flagId, isNotNull);
        await service.startObservation('nettopSnapshot');

        ObservedConnection? captured;
        for (var attempt = 0; attempt < 16; attempt++) {
          await Future<void>.delayed(const Duration(milliseconds: 750));
          final snapshot = await service.getObservationSnapshot();
          final matches = snapshot.connections.where(
            (row) =>
                row.pid == pid &&
                row.remoteAddress == '127.0.0.1' &&
                row.remotePort == listener.port &&
                row.flags.any((flag) => flag.id == flagId),
          );
          if (matches.isNotEmpty) {
            captured = matches.first;
            break;
          }
        }
        expect(
          captured,
          isNotNull,
          reason:
              'The real native nettop collector must observe the held loopback socket.',
        );
        expect(captured!.source, 'nettopSnapshot');
        expect(
          captured.hostname,
          isNull,
          reason: 'IP snapshots must not fabricate domains.',
        );
        expect(captured.flags.where((flag) => flag.kind == 'domain'), isEmpty);

        await tester.pumpWidget(const PrivacyFirewallApp());
        await tester.pumpAndSettle();
        expect(find.text('Blocking off · Observation only'), findsOneWidget);
        expect(find.text('Collecting locally'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      } finally {
        await service.stopObservation();
        if (flagId != null) await service.removeFlag(flagId);
        client?.destroy();
        server?.destroy();
        await subscription.cancel();
        await listener.close();
      }
    },
  );
}
