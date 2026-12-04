import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:privacy_firewall/domain/activity/observation_snapshot.dart';
import 'package:privacy_firewall/features/activity/activity_controller.dart';
import 'package:privacy_firewall/features/activity/activity_dashboard_screen.dart';
import 'package:privacy_firewall/platform/desktop/native_desktop_service.dart';

import 'support/observation_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.privacyfirewall/desktop');
  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null),
  );

  test('native snapshot keeps records, flags, and app groups distinct', () {
    final snapshot = ObservationSnapshot.fromMap(
      observationFixture(sampled: true),
    );
    expect(snapshot.connections.length, 1);
    expect(snapshot.flagged.length, 1);
    expect(snapshot.applications.keys, ['test.application']);
    expect(snapshot.knownHostnames, 0);
    expect(snapshot.connections.single.hostname, isNull);
    expect(snapshot.connections.single.destination, '192.0.2.1');
  });

  test('missing data is not decoded as zero measured activity', () {
    for (final payload in [
      <String, Object?>{},
      {...observationFixture(), 'schemaVersion': 2},
      {...observationFixture(), 'running': 'false'},
      {...observationFixture(), 'connections': null},
      {...observationFixture(), 'evictedRecords': -1},
      {...observationFixture(), 'lastSampleAt': double.nan},
    ]) {
      expect(() => ObservationSnapshot.fromMap(payload), throwsFormatException);
    }
  });

  test('rejects unsupported sources, malformed ports and flag rules', () {
    for (final row in [
      {...connectionFixture(), 'source': 'rulePreview'},
      {...connectionFixture(), 'remotePort': 65536},
      {...connectionFixture(), 'pid': '42'},
      {
        ...connectionFixture(),
        'flags': [
          {...flagFixture(), 'kind': 'guessedCompany'},
        ],
      },
    ]) {
      expect(() => ObservedConnection.fromMap(row), throwsFormatException);
    }
  });

  test(
    'controller recovers from a failed read without losing historical records',
    () async {
      var fail = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async {
            if (fail) throw PlatformException(code: 'test-failure');
            return observationFixture(sampled: true);
          });
      final controller = ActivityController(const NativeDesktopService());
      addTearDown(controller.dispose);
      await controller.refresh();
      fail = true;
      await controller.refresh();
      expect(controller.snapshot!.connections.length, 1);
      expect(controller.readError, isNotNull);
      fail = false;
      await controller.refresh();
      expect(controller.readError, isNull);
    },
  );

  test('an old read cannot overwrite a newly started session', () async {
    final oldRead = Completer<Object?>();
    var reads = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'startObservation') return null;
          reads++;
          if (reads == 1) return oldRead.future;
          return observationFixture(running: true);
        });
    final controller = ActivityController(const NativeDesktopService());
    addTearDown(controller.dispose);
    final pending = controller.refresh();
    await pumpEventQueue(times: 2);
    await controller.start('nettopSnapshot');
    oldRead.complete(observationFixture());
    await pending;
    await pumpEventQueue(times: 5);
    expect(controller.snapshot?.running, isTrue);
  });

  testWidgets(
    'signed build starts domain observation and top apps open Applications',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final actions = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method != 'getObservationSnapshot') {
              actions.add(call);
              return null;
            }
            return {
              ...observationFixture(sampled: true),
              'extensionBundled': true,
              'dnsAvailable': true,
              'connections': [
                connectionFixture(),
                {
                  ...connectionFixture(),
                  'id': 'ordinary',
                  'remoteAddress': '192.0.2.2',
                  'flags': [],
                },
              ],
            };
          });
      await tester.pumpWidget(
        const MaterialApp(home: ActivityDashboardScreen()),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start observation'));
      await tester.pumpAndSettle();
      expect(actions.single.method, 'startObservation');
      expect(actions.single.arguments, {'mode': 'networkExtension'});
      final app = find.widgetWithText(ListTile, 'Test application');
      await tester.scrollUntilVisible(
        app,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(app);
      await tester.pumpAndSettle();
      expect(
        find.text('2 destinations · 1 flagged · 0 blocked'),
        findsOneWidget,
      );
      await tester.tap(find.text('Overview').first);
      await tester.pumpAndSettle();
      final heading = find.text('Top applications');
      await tester.scrollUntilVisible(
        heading,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(heading);
      await tester.pumpAndSettle();
      expect(
        find.text('2 destinations · 1 flagged · 0 blocked'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final width in [600.0, 1200.0]) {
    testWidgets('built-in rule expands to fit its evidence at width $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 850);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final rule = {
        ...flagFixture(),
        'origin': 'providerDocumentation',
        'sourceURL':
            'https://developers.google.com/analytics/devguides/collection/protocol/ga4/reference',
      };
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            channel,
            (_) async => {
              ...observationFixture(),
              'rules': [rule],
            },
          );
      await tester.pumpWidget(
        const MaterialApp(home: ActivityDashboardScreen()),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(width < 900 ? 'Flags' : 'Flags & sources'));
      await tester.pumpAndSettle();
      final tile = find.widgetWithText(ExpansionTile, 'Test endpoint');
      await tester.scrollUntilVisible(
        tile,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Test endpoint'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('See matching records'), findsOneWidget);
      expect(tester.getSize(tile).height, lessThan(350));
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets(
    'dashboard exposes activity, application groups, sources and provenance',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            channel,
            (_) async => observationFixture(sampled: true),
          );
      await tester.pumpWidget(
        const MaterialApp(home: ActivityDashboardScreen()),
      );
      await tester.pumpAndSettle();
      expect(find.text('Blocking off · Observation only'), findsOneWidget);
      expect(find.text('Unavailable'), findsNothing);
      await tester.tap(find.text('Activity'));
      await tester.pumpAndSettle();
      expect(find.text('192.0.2.1:443'), findsOneWidget);
      await tester.tap(find.text('192.0.2.1:443'));
      await tester.pumpAndSettle();
      expect(find.text('Observed connection'), findsOneWidget);
      expect(
        find.textContaining('Unavailable for this record'),
        findsOneWidget,
      );
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Applications'));
      await tester.pumpAndSettle();
      expect(find.text('Test application'), findsOneWidget);
      await tester.tap(find.text('Flags & sources'));
      await tester.pumpAndSettle();
      expect(find.text('Save flag locally'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'DNS test requires an explicit start and reports refusals separately',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var starts = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'startDNSTrial') {
              starts++;
              return null;
            }
            return {
              ...observationFixture(sampled: true),
              'dnsAvailable': true,
              'dnsReady': starts > 0,
              'dnsDeadline': starts > 0 ? 1793750520 : null,
              'connections': [
                {
                  ...connectionFixture(),
                  'source': 'dnsProxy',
                  'hostname': 'blocked.privacy-firewall.test',
                  'remotePort': 53,
                  'state': 'Refused locally',
                  'hostnameSource': 'DNS question',
                  'flags': [],
                },
              ],
            };
          });
      await tester.pumpWidget(
        const MaterialApp(home: ActivityDashboardScreen()),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Test DNS blocking'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(starts, 0);
      await tester.tap(find.text('Test DNS blocking'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start two-minute test'));
      await tester.pumpAndSettle();
      expect(starts, 1);
      expect(find.text('DNS blocking test active'), findsOneWidget);
      await tester.tap(find.text('Activity'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('blocked.privacy-firewall.test · DNS'));
      await tester.pumpAndSettle();
      expect(find.text('DNS query · Refused locally'), findsOneWidget);
      expect(find.textContaining('DNS question'), findsWidgets);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'stopped collector shows unavailable metrics and works in a narrow window',
    (tester) async {
      tester.view.physicalSize = const Size(640, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async => observationFixture());
      await tester.pumpWidget(
        const MaterialApp(home: ActivityDashboardScreen()),
      );
      await tester.pumpAndSettle();
      expect(find.text('Stopped'), findsOneWidget);
      expect(find.text('Unavailable'), findsWidgets);
      expect(find.text('0'), findsNothing);
      await tester.tap(find.text('Flags'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
