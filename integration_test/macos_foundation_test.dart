import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:privacy_firewall/app/privacy_firewall_app.dart';
import 'package:privacy_firewall/platform/desktop/native_desktop_service.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'real macOS bridge evaluates rules without activating protection',
    (tester) async {
      expect(defaultTargetPlatform, TargetPlatform.macOS);
      const service = NativeDesktopService();
      final readiness = await service.getReadiness();
      expect(readiness.operatingSystem, isNotEmpty);
      expect(
        readiness.bundleIdentifier,
        'com.privacyfirewall.privacyFirewall.macOS',
      );
      expect(readiness.ruleCount, 4);
      expect(readiness.extensionBundled, isFalse);

      final block = await service.previewRule('Ads.Example.COM.');
      expect(block.wouldBlock, isTrue);
      expect(block.hostname, 'ads.example.com');
      expect(block.ruleId, 'test-block-com');
      final exception = await service.previewRule('safe.example.com');
      expect(exception.wouldBlock, isFalse);
      expect(exception.reason, 'matchedAllowRule');
      final invalid = await service.previewRule('https://example.com/private');
      expect(invalid.reason, 'invalidHostname');
      expect(invalid.hostname, isNull);

      await tester.pumpWidget(const PrivacyFirewallApp());
      await tester.pumpAndSettle();
      expect(
        find.text('IP addresses only. DNS settings stay unchanged.'),
        findsOneWidget,
      );
      expect(find.text('Stopped'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
