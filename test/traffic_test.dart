import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:privacy_firewall/domain/activity/traffic.dart';
import 'package:privacy_firewall/domain/activity/observation_snapshot.dart';
import 'package:privacy_firewall/features/activity/activity_dashboard_screen.dart';

import 'support/observation_fixtures.dart';

void main() {
  final socket = {
    ...connectionFixture(),
    'source': 'networkExtension',
    'hostname': 'shop.example',
    'bytesIn': 2048,
    'bytesOut': 1024,
  };
  test('Transfer counts exclude DNS and missing measurements', () {
    final summary = TrafficSummary([
      ObservedConnection.fromMap(socket),
      ObservedConnection.fromMap(connectionFixture()),
      ObservedConnection.fromMap({...socket, 'source': 'dnsProxy'}),
    ]);
    expect(summary.sockets, 2);
    expect(summary.totals.reports, 1);
    expect(summary.totals.total, 3072);
    expect(summary.apps['test.application']!.sent, 1024);
    expect(summary.pairs.values.single.received, 2048);
    expect(ObservedConnection.fromMap(connectionFixture()).blockTarget, isNull);
    expect(
      ObservedConnection.fromMap({
        ...socket,
        'appIdentifier': null,
      }).blockTarget,
      isNull,
    );
    expect(
      () => ObservedConnection.fromMap({...socket, 'bytesOut': -1}),
      throwsFormatException,
    );
  });

  test('Traffic intervals never overlap or count future reports', () {
    final now = DateTime.utc(2026, 1, 1, 12, 30);
    final bins = trafficBins(
      [
        for (final age in [0, 1, 2, 29, 30, -1])
          (time: now.subtract(Duration(minutes: age)), received: 10, sent: 20),
      ],
      now,
      minutes: 30,
      count: 15,
    );
    expect(bins.last.total, 60);
    expect(bins.first.total, 30);
    expect(bins.fold(0, (n, b) => n + b.reports), 4);
  });

  testWidgets('View transfer totals and confirm a reversible app-only rule', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const channel = MethodChannel('com.privacyfirewall/desktop');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final rules = <Map<String, String>>[];
    final changes = <bool>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'setAppBlock') {
        changes.add(call.arguments['enabled'] as bool);
        rules.clear();
        if (changes.last) {
          rules.add({
            'app': call.arguments['app'] as String,
            'destination': call.arguments['destination'] as String,
          });
        }
        return null;
      }
      return {
        ...observationFixture(sampled: true),
        'mode': 'networkExtension',
        'extensionBundled': true,
        'dnsAvailable': true,
        'appBlocks': rules,
        'connections': [socket],
        'traffic': [
          {'time': 1793750400, 'received': 2048, 'sent': 1024},
        ],
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: ActivityDashboardScreen()));
    await tester.pumpAndSettle();
    Future<void> tap(String text) async {
      final item = find.text(text).last;
      await tester.ensureVisible(item);
      await tester.pumpAndSettle();
      await tester.tap(item);
      await tester.pumpAndSettle();
    }

    await tap('Applications');
    expect(find.text('↓ 2.0 KiB received'), findsOneWidget);
    expect(find.text('Transfer changes over time'), findsOneWidget);
    await tap('Most data');
    await tap('Test application');
    await tap('shop.example:443');
    await tap('Block for this app');
    expect(changes, isEmpty);
    await tap('Save app block');
    expect(rules.single, {
      'app': 'test.application',
      'destination': 'shop.example',
    });
    await tap('Protection');
    await tap('App blocks · 1');
    await tester.tap(
      find.byTooltip('Remove block for test.application → shop.example'),
    );
    await tester.pumpAndSettle();
    await tap('Remove block');
    expect(changes, [true, false]);
    expect(rules, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });
}
