import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:privacy_firewall/features/activity/activity_dashboard_screen.dart';

import 'support/observation_fixtures.dart';

void main() {
  testWidgets(
    'Strict defaults, Custom exceptions and registry opt-in at minimum width',
    (tester) async {
      tester.view.physicalSize = const Size(640, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const channel = MethodChannel('com.privacyfirewall/desktop');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final saves = <Map>[];
      var settings = <Object?, Object?>{
        'custom': false,
        'adguard': true,
        'pro': true,
        'analytics': true,
        'block': [],
        'allow': [],
      };
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'saveLists') {
          saves.add(call.arguments as Map);
          settings = call.arguments['settings'] as Map;
          return null;
        }
        return {
          ...observationFixture(),
          'extensionBundled': true,
          'dnsAvailable': true,
          'lists': {
            'settings': settings,
            'version': 1234,
            'proCount': 200000,
            'adguardCount': 180000,
            'brokerCount': 0,
            'status': '',
          },
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(
        const MaterialApp(home: ActivityDashboardScreen()),
      );
      await tester.pumpAndSettle();
      Future<void> tap(String label) async {
        final item = find.text(label).last;
        await tester.pumpAndSettle();
        await Scrollable.ensureVisible(tester.element(item), alignment: 0.5);
        await tester.pumpAndSettle();
        await tester.tap(item);
        await tester.pumpAndSettle();
      }

      expect(find.text('Blocklists · Strict'), findsOneWidget);
      await tap('Manage');
      await tap('Custom');
      await tap('HaGeZi Pro');
      await tap('My rules');
      await tester.enterText(find.byType(TextField).first, 'SAFE.Example.');
      await tester.enterText(find.byType(TextField).last, 'sub.safe.example');
      await tap('Save rules');
      expect(find.textContaining('conflicting rule'), findsOneWidget);
      expect(saves, isEmpty);
      await tester.enterText(find.byType(TextField).last, 'ads.example');
      await tap('Data brokers');
      await tap('Leave unchanged');
      await tap('Import registry');
      await tap('Save rules');
      expect(saves.single['registry'], 'download');
      expect(settings, {
        'custom': true,
        'pro': false,
        'adguard': true,
        'analytics': true,
        'allow': ['safe.example'],
        'block': ['ads.example'],
      });
      expect(find.text('Blocklists · Custom'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
