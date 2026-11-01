import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stile/core/theme/app_theme.dart';
import 'package:stile/firebase_options.dart';
import 'package:stile/models/app_user_model.dart';
import 'package:stile/screens/auth/login_screen.dart';
import 'package:stile/screens/auth/pending_approval_screen.dart';
import 'package:stile/screens/home/home_screen.dart';
import 'package:stile/services/audio_service.dart';
import 'package:stile/services/auth_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  } catch (e) {
    debugPrint('Firebase initialization note: $e');
  }

  // Guard Firestore offline persistence (not supported on Web with this setting)
  if (!kIsWeb) {
    FirebaseFirestore.instance.settings = const Settings(
      persistenceEnabled: true,
      cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
    );
  }

  // Initialize mobile-only services
  if (!kIsWeb) {
    AudioService.instance.initialize().ignore();
  }

  runApp(
    const ProviderScope(
      child: StileApp(),
    ),
  );
}

class StileApp extends StatelessWidget {
  const StileApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Stile',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: ThemeMode.dark,
      home: const AuthGate(),
    );
  }
}

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, authSnapshot) {
        if (authSnapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            backgroundColor: Color(0xFF121316),
            body: Center(
              child: CircularProgressIndicator(color: Colors.purpleAccent),
            ),
          );
        }

        final user = authSnapshot.data;
        if (user == null) {
          // If user == null: Render LoginScreen directly.
          // Do NOT mount or instantiate any event streams, providers, or dashboard widgets.
          return const LoginScreen();
        }

        // If user != null: Listen to DocumentSnapshot from FirebaseFirestore.instance.collection('users').doc(user.uid).snapshots()
        return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance.collection('users').doc(user.uid).snapshots(),
          builder: (context, userDocSnapshot) {
            // While waiting: Return Scaffold with a Center CircularProgressIndicator.
            if (userDocSnapshot.connectionState == ConnectionState.waiting) {
              return const Scaffold(
                backgroundColor: Color(0xFF121316),
                body: Center(
                  child: CircularProgressIndicator(color: Colors.purpleAccent),
                ),
              );
            }

            if (userDocSnapshot.hasError) {
              return Scaffold(
                backgroundColor: const Color(0xFF121316),
                body: Center(
                  child: _AuthStreamErrorCard(
                    message: 'Permission / User profile error: ${userDocSnapshot.error}',
                    onRetry: () => FirebaseAuth.instance.currentUser?.reload(),
                  ),
                ),
              );
            }

            final userDoc = userDocSnapshot.data;

            // If !snapshot.exists or snapshot.data()?['role'] == 'pending':
            // Return PendingApprovalScreen (with a sign-out button).
            if (userDoc == null || !userDoc.exists) {
              final appUser = AppUserModel(
                uid: user.uid,
                email: user.email ?? '',
                displayName: user.displayName ?? '',
                photoUrl: user.photoURL ?? '',
                role: 'pending',
              );
              return PendingApprovalScreen(user: appUser);
            }

            final data = userDoc.data();
            final role = data?['role'] as String?;

            if (role == null || role == 'pending') {
              final appUser = AppUserModel.fromFirestore(userDoc);
              return PendingApprovalScreen(user: appUser);
            }

            // If snapshot.data()?['role'] in ['admin', 'scanner']:
            // Render the main app (DesktopShell on Web, MobileHub on Mobile).
            if (role == 'admin' || role == 'scanner') {
              return const HomeScreen();
            }

            // Fallback for any other unexpected role
            final appUser = AppUserModel.fromFirestore(userDoc);
            return PendingApprovalScreen(user: appUser);
          },
        );
      },
    );
  }
}

/// Backward compatibility alias
typedef RootAuthGate = AuthGate;

class _AuthStreamErrorCard extends StatelessWidget {
  final String message;
  final VoidCallback? onRetry;

  const _AuthStreamErrorCard({required this.message, this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Card(
          color: const Color(0xFF1A1A2E),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: Colors.redAccent.withValues(alpha: 0.3)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.sync_problem, color: Colors.redAccent, size: 44),
                const SizedBox(height: 12),
                const Text(
                  'Authorization Error',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Text(
                  message,
                  style: TextStyle(color: Colors.grey[400], fontSize: 12),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (onRetry != null) ...[
                      ElevatedButton.icon(
                        icon: const Icon(Icons.refresh, size: 16),
                        label: const Text('Retry'),
                        onPressed: onRetry,
                      ),
                      const SizedBox(width: 12),
                    ],
                    OutlinedButton.icon(
                      icon: const Icon(Icons.logout, size: 16),
                      label: const Text('Sign Out'),
                      onPressed: () => AuthService.instance.signOut(),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
