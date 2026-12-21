import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'config/constants.dart';
import 'config/theme.dart';
import 'core/scroll_behavior.dart';
import 'core/widgets/pacman_loader.dart';
import 'providers/auth_provider.dart';
import 'providers/guest_provider.dart';
import 'providers/theme_provider.dart';
import 'services/firebase_messaging_service.dart';
import 'services/notification_service.dart';
import 'services/supabase_service.dart';
import 'views/auth/login_view.dart';
import 'views/main_navigation_shell.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = true;

  // Enable Android Edge-to-Edge System UI Mode
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      systemNavigationBarIconBrightness: Brightness.dark,
    ),
  );

  try {
    // Initialize Supabase Backend connection
    await SupabaseService.initialize();
    // Initialize System Tray Notifications & Tap Listeners
    await NotificationService.initLocalNotifications();
    // Initialize Firebase Cloud Messaging (FCM Push Notifications)
    await FirebaseMessagingService.initialize();
    // Initialize OneSignal Push Notifications (Fallback)
    await NotificationService.initOneSignal('YOUR_ONESIGNAL_APP_ID');
  } catch (e) {
    debugPrint('Error initializing services on launch: $e');
  }

  runApp(const CityGuestApp());
}

class CityGuestApp extends StatelessWidget {
  const CityGuestApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        ChangeNotifierProvider(create: (_) => GuestProvider()),
        ChangeNotifierProvider(create: (_) => ThemeProvider()),
      ],
      child: Consumer2<AuthProvider, ThemeProvider>(
        builder: (context, authProvider, themeProvider, _) {
          return MaterialApp(
            title: AppConstants.appName,
            debugShowCheckedModeBanner: false,
            scrollBehavior: const AppScrollBehavior(),
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: themeProvider.themeMode,
            home: authProvider.isLoading
                ? const Scaffold(
                    body: Center(
                      child: PacmanLoader(label: 'Loading City Guest...'),
                    ),
                  )
                : authProvider.isAuthenticated
                    ? const MainNavigationShell()
                    : const LoginView(),
          );
        },
      ),
    );
  }
}
