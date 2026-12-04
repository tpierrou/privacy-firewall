import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../features/dashboard/dashboard_screen.dart';
import '../features/activity/activity_dashboard_screen.dart';
import '../platform/filtering/method_channel_filtering_service.dart';

class PrivacyFirewallApp extends StatelessWidget {
  const PrivacyFirewallApp({super.key});

  @override
  Widget build(BuildContext context) {
    const ink = Color(0xFF0C1B18);
    const mint = Color(0xFF9AF5C7);

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Privacy Firewall',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF116149),
          brightness: Brightness.light,
          surface: const Color(0xFFF4F7F5),
        ),
        scaffoldBackgroundColor: const Color(0xFFF4F7F5),
        textTheme: Theme.of(
          context,
        ).textTheme.apply(bodyColor: ink, displayColor: ink),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: ink,
            foregroundColor: mint,
            minimumSize: const Size.fromHeight(54),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            foregroundColor: ink,
            minimumSize: const Size.fromHeight(54),
            side: const BorderSide(color: Color(0xFFB8C8C1)),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
        ),
        useMaterial3: true,
      ),
      home: !kIsWeb && defaultTargetPlatform == TargetPlatform.macOS
          ? const ActivityDashboardScreen()
          : DashboardScreen(filteringService: MethodChannelFilteringService()),
    );
  }
}
