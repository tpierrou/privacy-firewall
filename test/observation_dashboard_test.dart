import 'dart:async';
import 'dart:convert';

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

  test('recent snapshots accept the selected limit up to 60,000 records', () {
    final payload = observationFixture(sampled: true);
    final rows = List.filled(30000, connectionFixture(), growable: true);
    payload['connections'] = rows;
    expect(ObservationSnapshot.fromMap(payload).connections.length, 30000);
    rows.add(connectionFixture());
    expect(() => ObservationSnapshot.fromMap(payload), throwsFormatException);
    payload['capacity'] = 60000;
    rows.addAll(List.filled(29999, connectionFixture()));
    expect(ObservationSnapshot.fromMap(payload).connections.length, 60000);
    rows.add(connectionFixture());
    expect(() => ObservationSnapshot.fromMap(payload), throwsFormatException);
  });

  testWidgets('advanced settings warn before applying higher limits', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const applyMethod = 'setActivityRecordLimits';
    final applied = <Object?>[];
    var recent = 30000;
    var saved = 10000;
    var recentMinutes = 360;
    var savedDays = 30;
    var savedMiB = 32;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == applyMethod) {
            applied.add(call.arguments);
            recent = call.arguments['recent'] as int;
            saved = call.arguments['saved'] as int;
            recentMinutes = call.arguments['recentMinutes'] as int;
            savedDays = call.arguments['savedDays'] as int;
            savedMiB = call.arguments['savedMiB'] as int;
            return null;
          }
          return {
            ...observationFixture(),
            'capacity': recent,
            'archiveCapacity': saved,
            'retentionSeconds': recentMinutes * 60,
            'archiveDays': savedDays,
            'archiveMiB': savedMiB,
            'archiveAvailable': true,
          };
        });
    await tester.pumpWidget(const MaterialApp(home: ActivityDashboardScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Advanced settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('30,000 records (default)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('60,000 records').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('6 hours (default)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('12 hours').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('30 days (default)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('60 days').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('32 MiB (default)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('16 MiB').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('Higher limits use more RAM'), findsOneWidget);
    expect(applied, isEmpty);
    expect(find.textContaining('immediately removes'), findsOneWidget);
    await tester.tap(find.text('Apply and trim'));
    await tester.pumpAndSettle();
    expect(applied, [
      {
        'recent': 60000,
        'recentMinutes': 720,
        'saved': 10000,
        'savedDays': 60,
        'savedMiB': 16,
      },
    ]);
    await tester.tap(find.byTooltip('Advanced settings'));
    await tester.pumpAndSettle();
    expect(find.text('60,000 records'), findsOneWidget);
    expect(find.text('12 hours'), findsOneWidget);
    expect(find.text('60 days'), findsOneWidget);
    expect(find.text('16 MiB'), findsOneWidget);
    await tester.tap(find.text('Restore defaults'));
    await tester.pumpAndSettle();
    for (final value in ['30,000 records', '6 hours', '30 days', '32 MiB']) {
      expect(find.text('$value (default)'), findsOneWidget);
    }
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(applied, hasLength(1));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'find a host, reset the activity scope and flag a record in place',
    (tester) async {
      tester.view.physicalSize = const Size(640, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final writes = <Object?>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'addFlag') {
              writes.add(call.arguments);
              return 'test-rule';
            }
            return {
              ...observationFixture(sampled: true),
              'extensionBundled': true,
              'dnsAvailable': true,
              'filterConfigured': true,
              'rules': [],
              'connections': [
                {...connectionFixture(), 'flags': []},
              ],
            };
          });
      await tester.pumpWidget(
        const MaterialApp(home: ActivityDashboardScreen()),
      );
      await tester.pumpAndSettle();
      expect(find.text('Enabled in macOS'), findsOneWidget);
      expect(find.text('Set up again'), findsNothing);

      Future<void> tap(String label) async {
        final target = find.text(label);
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tap('Hosts');
      await tester.enterText(find.byType(TextField), 'example.invalid');
      await tester.pumpAndSettle();
      expect(find.text('No matching domains or IPs.'), findsOneWidget);
      await tester.tap(find.byTooltip('Clear search'));
      await tester.pumpAndSettle();
      await tap('192.0.2.1');
      expect(find.byType(InputChip), findsOneWidget);
      await tap('Activity');
      expect(find.byType(InputChip), findsNothing);
      await tap('192.0.2.1:443');
      await tap('Flag this destination');
      expect(find.text('192.0.2.1'), findsOneWidget);
      await tap('Save flag');
      expect(find.text('Enter a destination and a label.'), findsOneWidget);
      expect(writes, isEmpty);
      await tester.enterText(find.byType(TextField).last, 'My host');
      await tap('Save flag');
      expect(writes, [
        {'pattern': '192.0.2.1', 'name': 'My host', 'category': 'User-defined'},
      ]);
      expect(find.text('192.0.2.1:443'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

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
    'top app rows open matching records and the heading opens Applications',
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
      await tester.tap(find.text('Start'));
      await tester.pumpAndSettle();
      expect(actions.single.method, 'startObservation');
      expect(actions.single.arguments, {'mode': 'networkExtension'});
      await tester.tap(find.text('Overview'));
      await tester.pumpAndSettle();
      final app = find.widgetWithText(ListTile, 'Test application');
      await tester.scrollUntilVisible(
        app,
        300,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.tap(app);
      await tester.pumpAndSettle();
      expect(find.text('1 matching record'), findsOneWidget);
      expect(find.text('192.0.2.2:443'), findsNothing);
      await tester.tap(find.text('Back to Overview'));
      await tester.pumpAndSettle();
      expect(find.text('Top applications'), findsOneWidget);

      await tester.pumpAndSettle();
      final heading = find.text('Top applications');
      await tester.scrollUntilVisible(
        heading,
        250,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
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
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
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
      expect(find.text('Stopped'), findsOneWidget);
      await tester.tap(find.text('Overview'));
      await tester.pumpAndSettle();
      expect(find.text('Unavailable'), findsNothing);
      await tester.tap(find.text('Activity'));
      await tester.pumpAndSettle();
      expect(find.text('192.0.2.1:443'), findsOneWidget);
      await tester.tap(find.text('192.0.2.1:443'));
      await tester.pumpAndSettle();
      expect(find.text('Observed connection'), findsOneWidget);
      expect(find.textContaining('Only the IP address'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Applications'));
      await tester.pumpAndSettle();
      expect(find.text('Test application'), findsOneWidget);
      await tester.tap(find.text('Flags & sources'));
      await tester.pumpAndSettle();
      expect(find.text('Add flag'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'DNS blocking requires explicit activation and can be turned off',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var starts = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'enableDNSBlocking') {
              expect(call.arguments, {'recordActivity': true});
              starts++;
              return null;
            }
            if (call.method == 'stopObservation') {
              starts--;
              return null;
            }
            return {
              ...observationFixture(sampled: true, running: starts > 0),
              'mode': 'networkExtension',
              'extensionBundled': true,
              'dnsAvailable': true,
              'dnsReady': starts > 0,
              'dnsBlockingEnabled': starts > 0,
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
      await tester.tap(find.text('Observe only'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Block & observe').last);
      await tester.pumpAndSettle();
      expect(starts, 0);
      await tester.tap(find.text('Start'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(starts, 0);
      await tester.tap(find.text('Start'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Turn on blocking'));
      await tester.pumpAndSettle();
      expect(starts, 1);
      expect(find.text('Blocking & observing'), findsOneWidget);
      await tester.tap(find.text('Activity'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('blocked.privacy-firewall.test · DNS'));
      await tester.pumpAndSettle();
      expect(find.text('DNS query · Refused locally'), findsOneWidget);
      expect(find.textContaining('DNS question'), findsNothing);
      await tester.tap(find.text('Technical details'));
      await tester.pumpAndSettle();
      expect(find.textContaining('DNS question'), findsWidgets);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Stop'));
      await tester.pumpAndSettle();
      expect(starts, 0);

      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('App connections explains setup before changing macOS settings', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(640, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var configured = false;
    final actions = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method != 'getObservationSnapshot') {
            actions.add(call.method);
            configured = call.method == 'activateDomainObserver';
            return null;
          }
          return {
            ...observationFixture(),
            'extensionBundled': true,
            'dnsAvailable': true,
            'filterConfigured': configured,
            'installationStatus': '',
          };
        });
    await tester.pumpWidget(const MaterialApp(home: ActivityDashboardScreen()));
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      final item = find.text(label);
      await tester.ensureVisible(item);
      await tester.pumpAndSettle();
      await tester.tap(item);
      await tester.pumpAndSettle();
    }

    expect(find.text('Optional'), findsOneWidget);
    await tap('Set up…');
    expect(find.textContaining('DNS alone'), findsOneWidget);
    await tap('Not now');
    expect(actions, isEmpty);
    await tap('Set up…');
    await tap('Enable in macOS');
    expect(actions, ['activateDomainObserver']);
    expect(find.text('Enabled in macOS'), findsOneWidget);
    expect(find.text('Active'), findsNothing);
    expect(find.text('Set up again'), findsNothing);
    await tap('Details');
    await tap('Disable filter');
    expect(actions, ['activateDomainObserver', 'disableDomainObserver']);
    expect(find.text('Optional'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('block only starts without recording and stops from Activity', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(640, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var active = false;
    var ready = false;
    var socketsActive = false;
    final actions = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method != 'getObservationSnapshot') {
            actions.add(call);
            active = call.method == 'enableDNSBlocking';
            return null;
          }
          return {
            ...observationFixture(running: active),
            'mode': 'networkExtension',
            'extensionBundled': true,
            'dnsAvailable': true,
            'dnsNeedsCleanup': active,
            'dnsBlockingEnabled': active,
            'blockOnly': active,
            'dnsReady': ready,
            'socketsActive': socketsActive,
            'filterConfigured': true,
          };
        });
    await tester.pumpWidget(const MaterialApp(home: ActivityDashboardScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Observe only'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Block only').last);
    await tester.pumpAndSettle();
    expect(actions, isEmpty);
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('No new activity will be recorded'),
      findsOneWidget,
    );
    await tester.tap(find.text('Turn on blocking'));
    await tester.pumpAndSettle();
    expect(actions.single.method, 'enableDNSBlocking');
    expect(actions.single.arguments, {'recordActivity': false});
    expect(find.text('Waiting for DNS…'), findsOneWidget);
    ready = true;
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Blocking only'), findsOneWidget);
    expect(find.text('DNS only'), findsOneWidget);
    expect(find.textContaining('IP blocks are inactive'), findsOneWidget);
    socketsActive = true;
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Active'), findsOneWidget);
    expect(find.textContaining('without logging activity'), findsOneWidget);
    await tester.ensureVisible(find.text('Details'));
    await tester.tap(find.text('Details'));
    await tester.pumpAndSettle();
    expect(find.text('Disable filter'), findsNothing);
    expect(find.text('Set up again'), findsNothing);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(actions, hasLength(1));
    await tester.tap(find.text('Activity'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('This view shows earlier activity'),
      findsOneWidget,
    );
    await tester.tap(find.text('Stop'));
    await tester.pumpAndSettle();
    expect(actions.last.method, 'stopObservation');
    expect(active, isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('advanced IP snapshots skip DNS setup', (tester) async {
    final actions = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method != 'getObservationSnapshot') {
            actions.add(call);
            return null;
          }
          return {
            ...observationFixture(),
            'extensionBundled': true,
            'dnsAvailable': true,
          };
        });
    await tester.pumpWidget(const MaterialApp(home: ActivityDashboardScreen()));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Advanced options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Advanced options'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Live IP snapshots'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Live IP snapshots'));
    await tester.pumpAndSettle();
    expect(find.text('Not in use'), findsOneWidget);
    expect(find.text('Set up…'), findsNothing);
    await tester.ensureVisible(find.text('Start'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    expect(actions.single.method, 'startObservation');
    expect(actions.single.arguments, {'mode': 'nettopSnapshot'});
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('pending setup can be cancelled and failed cleanup retried', (
    tester,
  ) async {
    var stops = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'stopObservation') {
            stops++;
            return null;
          }
          return {
            ...observationFixture(),
            'extensionBundled': true,
            'dnsAvailable': true,
            'dnsBusy': stops == 0,
            'dnsNeedsCleanup': stops == 1,
          };
        });
    await tester.pumpWidget(const MaterialApp(home: ActivityDashboardScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel setup'));
    await tester.pumpAndSettle();
    expect(find.text('Start'), findsNothing);
    await tester.tap(find.text('Retry cleanup'));
    await tester.pumpAndSettle();
    expect(stops, 2);
    expect(find.text('Start'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'saved history switches application rankings and loads on demand',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var archiveReads = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'getArchivedActivity') {
              archiveReads++;
              return jsonEncode([
                {
                  ...connectionFixture(),
                  'appName': 'Historical app',
                  'lastSeen':
                      DateTime.now()
                          .subtract(const Duration(days: 3))
                          .millisecondsSinceEpoch /
                      1000,
                },
              ]);
            }
            return {
              ...observationFixture(sampled: true),
              'archiveAvailable': true,
            };
          });
      await tester.pumpWidget(
        const MaterialApp(home: ActivityDashboardScreen()),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Applications'));
      await tester.pumpAndSettle();
      expect(find.text('Test application'), findsOneWidget);
      expect(archiveReads, 0);
      await tester.tap(find.text('30-day flagged history'));
      await tester.pumpAndSettle();
      expect(find.text('Historical app'), findsOneWidget);
      expect(find.text('Test application'), findsNothing);
      expect(archiveReads, 1);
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
      await tester.tap(find.text('Overview'));
      await tester.pumpAndSettle();
      expect(find.text('Unavailable'), findsWidgets);
      expect(find.text('0'), findsNothing);
      await tester.tap(find.text('Flags'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
