import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:provider/provider.dart';
import 'package:firebase_core/firebase_core.dart';
import 'firebase_options.dart';
import 'services/auth_service.dart';
import 'screens/login_screen.dart';
import 'screens/dashboard_screen.dart';
import 'screens/splash_screen.dart';

void main() async {
  // Wrap everything in try-catch to prevent crashes
  try {
    WidgetsFlutterBinding.ensureInitialized();

    // Initialize Firebase (skip on Linux desktop as it's not fully supported)
    if (!kIsWeb && defaultTargetPlatform != TargetPlatform.linux) {
      try {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
        print('✅ Firebase initialized for ${defaultTargetPlatform.name}');
      } catch (e, stackTrace) {
        print('⚠️ Firebase initialization failed: $e');
        print('Stack trace: $stackTrace');
        print('📱 App will use local storage only');
      }
    } else if (kIsWeb) {
      // Web platform
      try {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
        print('✅ Firebase initialized for Web');
      } catch (e, stackTrace) {
        print('⚠️ Firebase initialization failed on Web: $e');
        print('Stack trace: $stackTrace');
      }
    } else {
      print(
          'ℹ️ Running on Linux - Firebase will be available for cloud sync when supported');
      print('📱 App will use local storage for now');
    }
  } catch (e, stackTrace) {
    print('❌ Critical error in main: $e');
    print('Stack trace: $stackTrace');
  }

  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => AuthService(),
      child: MaterialApp(
        title: 'Child Activity App',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          primarySwatch: Colors.blue,
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(
            seedColor: Colors.blue,
            brightness: Brightness.light,
          ),
          appBarTheme: const AppBarTheme(
            elevation: 0,
            centerTitle: true,
          ),
        ),
        home: const AuthWrapper(),
      ),
    );
  }
}

class AuthWrapper extends StatefulWidget {
  const AuthWrapper({super.key});

  @override
  State<AuthWrapper> createState() => _AuthWrapperState();
}

class _AuthWrapperState extends State<AuthWrapper> {
  bool _showSplash = true;

  @override
  void initState() {
    super.initState();
    // Schedule initialization after the first frame
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initializeApp();
    });
  }

  Future<void> _initializeApp() async {
    try {
      final authService = Provider.of<AuthService>(context, listen: false);

      // Initialize auth service with timeout to prevent indefinite hanging
      await authService.initialize().timeout(
        const Duration(seconds: 10),
        onTimeout: () {
          print('⚠️ Auth initialization timed out after 10 seconds');
        },
      );

      // Show splash screen for at least 2 seconds
      await Future.delayed(const Duration(seconds: 2));

      if (mounted) {
        setState(() {
          _showSplash = false;
        });
      }
    } catch (e, stackTrace) {
      print('❌ Error initializing app: $e');
      print('Stack trace: $stackTrace');
      // Still proceed to show the app even if initialization fails
      if (mounted) {
        setState(() {
          _showSplash = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_showSplash) {
      return const SplashScreen();
    }

    // No longer showing separate sync setup screen
    // First time sync is now handled on the login page itself

    return Consumer<AuthService>(
      builder: (context, authService, child) {
        if (authService.isLoading) {
          return const SplashScreen();
        }

        if (authService.isAuthenticated) {
          return const DashboardScreen();
        }

        return const LoginScreen();
      },
    );
  }
}
