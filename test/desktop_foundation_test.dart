import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:privacy_firewall/features/desktop/desktop_dashboard_screen.dart';
import 'package:privacy_firewall/platform/desktop/native_desktop_service.dart';

const _channel = MethodChannel('com.privacyfirewall/desktop');
const _readiness = <String, Object?>{
  'schemaVersion': 1,
  'phase': 'foundation',
  'operatingSystem': 'Test OS',
  'bundleIdentifier': 'test.firewall',
  'ruleCount': 4,
  'extensionBundled': false,
};
const _preview = <String, Object?>{
  'schemaVersion': 1,
  'action': 'block',
  'reason': 'matchedBlockRule',
  'hostname': 'ads.example.com',
  'ruleID': 'test-block-com',
  'enforced': false,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const service = NativeDesktopService();

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  });

  test('decodes native readiness without claiming filter activation', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (_) async => _readiness);
    final readiness = await service.getReadiness();
    expect(readiness.ruleCount, 4);
    expect(readiness.extensionBundled, isFalse);
    expect(readiness.operatingSystem, 'Test OS');
  });

  test(
    'sends preview input to native code without converting it to activity',
    () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_channel, (call) async {
            expect(call.method, 'previewRule');
            expect(call.arguments, {'hostname': 'ads.example.com'});
            return _preview;
          });
      final preview = await service.previewRule('ads.example.com');
      expect(preview.wouldBlock, isTrue);
      expect(preview.ruleId, 'test-block-com');
    },
  );

  test('rejects unsupported or incomplete native readiness', () {
    for (final payload in [
      <String, Object?>{},
      {..._readiness, 'schemaVersion': 2},
      {..._readiness, 'phase': 'active'},
      {..._readiness, 'ruleCount': -1},
      {..._readiness, 'extensionBundled': 'false'},
    ]) {
      expect(() => DesktopReadiness.fromMap(payload), throwsFormatException);
    }
  });

  test('rejects enforcement claims and malformed preview messages', () {
    for (final payload in [
      {..._preview, 'enforced': true},
      {..._preview, 'action': 'unknown'},
      {..._preview, 'reason': 'unknown'},
      {..._preview, 'hostname': 42},
      {..._preview, 'ruleID': false},
    ]) {
      expect(() => RulePreview.fromMap(payload), throwsFormatException);
    }
  });

  testWidgets(
    'shows unavailable metrics, native diagnostics, and preview lab',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_channel, (call) async {
            return call.method == 'getReadiness' ? _readiness : _preview;
          });
      await tester.pumpWidget(
        const MaterialApp(home: DesktopDashboardScreen()),
      );
      await tester.pumpAndSettle();
      expect(find.text('PROTECTION NOT ACTIVE'), findsOneWidget);
      expect(find.text('Not recording'), findsOneWidget);
      expect(find.text('macOS: Test OS'), findsOneWidget);
      expect(find.textContaining('not present in this build'), findsOneWidget);
      expect(find.text('Enable in Safari Settings'), findsNothing);
      await tester.ensureVisible(find.text('Preview rule decision'));
      await tester.tap(find.text('Preview rule decision'));
      await tester.pumpAndSettle();
      expect(find.text('Would block — preview only'), findsOneWidget);
      expect(find.text('Not recording'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('native errors are visible without showing zero activity', (
    tester,
  ) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (_) async {
          throw PlatformException(code: 'unavailable');
        });
    await tester.pumpWidget(const MaterialApp(home: DesktopDashboardScreen()));
    await tester.pumpAndSettle();
    expect(find.text('PROTECTION NOT ACTIVE'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Native runtime'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      find.textContaining('Native diagnostics unavailable'),
      findsOneWidget,
    );
    expect(find.text('0'), findsNothing);
  });

  testWidgets('lab supports narrower desktop windows without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(640, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (_) async => _readiness);
    await tester.pumpWidget(const MaterialApp(home: DesktopDashboardScreen()));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Rule laboratory'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
