import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:privacy_firewall/domain/activity/observation_snapshot.dart';
import 'package:privacy_firewall/domain/activity/session_insights.dart';
import 'package:privacy_firewall/features/activity/activity_dashboard_screen.dart';

import 'support/observation_fixtures.dart';

void main() {
  test('duplicate matching rules count once per service and interval', () {
    final flag = {
      ...flagFixture(),
      'category': 'Analytics',
      'name': 'Analytics service',
    };
    final row = ObservedConnection.fromMap({
      ...connectionFixture(),
      'source': 'dnsProxy',
      'state': 'Refused locally',
      'flags': [
        flag,
        {...flag, 'id': 'alias'},
      ],
    });
    final insights = SessionInsights([row]);
    expect(insights.services.values.single, [row]);
    final blockedOnly = ObservedConnection.fromMap({
      ...connectionFixture(),
      'state': 'Connection blocked locally',
      'flags': [],
    });
    final ordinary = ObservedConnection.fromMap({
      ...connectionFixture(),
      'flags': [],
    });
    expect(
      SessionInsights([
        row,
        blockedOnly,
        ordinary,
      ]).flaggedOrBlockedApps.values.single,
      [row, blockedOnly],
    );
    expect(RecordFilter.blocked.includes(row), isTrue);
    final intervals = timelineIntervals(row.lastSeen, 30, 15);
    expect(intervals.where((i) => i.includes(row)), hasLength(1));
    expect(RecordFilter.connections.includes(row), isFalse);
  });

  testWidgets(
    'service drill-down keeps catalog and personal labels separate and reveals the contributing process',
    (tester) async {
      tester.view.physicalSize = const Size(1160, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const channel = MethodChannel('com.privacyfirewall/desktop');
      final flags = [
        for (final origin in ['providerDocumentation', 'user'])
          {
            ...flagFixture(),
            'id': origin,
            'origin': origin,
            'category': 'Analytics',
            'name': 'Example Analytics',
          },
      ];
      final payload = {
        ...observationFixture(sampled: true),
        'rules': flags,
        'connections': [
          for (final (i, flag) in flags.indexed)
            {
              ...connectionFixture(),
              'id': 'r$i',
              'hostname': 'host$i.example',
              'appIdentifier': 'app$i',
              'appName': 'Contributor $i',
              'flags': [flag],
            },
        ],
      };
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => payload);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(
        const MaterialApp(home: ActivityDashboardScreen()),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Destinations').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Flag matches'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Data broker'));
      await tester.pump();
      expect(find.textContaining('No data broker rules'), findsOneWidget);
      await tester.tap(find.text('Analytics'));
      await tester.pump();
      expect(find.text('Example Analytics'), findsNWidgets(2));
      await tester.tap(find.text('Example Analytics').first);
      await tester.pumpAndSettle();
      expect(find.text('1 matching record'), findsOneWidget);
      expect(find.textContaining(' → host'), findsOneWidget);
      await tester.tap(find.textContaining(' → host'));
      await tester.pumpAndSettle();
      expect(find.text('1 matching record'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
