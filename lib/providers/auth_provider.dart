import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stile/models/app_user_model.dart';
import 'package:stile/services/auth_service.dart';

/// Raw Firebase user auth stream
final authStateProvider = StreamProvider<User?>((ref) {
  return AuthService.instance.authStateChanges;
});

/// Current user's Firestore document stream (`/users/{uid}`)
final currentUserProfileProvider = StreamProvider<AppUserModel?>((ref) {
  final authUser = ref.watch(authStateProvider).valueOrNull;
  if (authUser == null) return Stream.value(null);
  return AuthService.instance.watchUserProfile(authUser.uid);
});

/// Stream of all registered users for Admin Staff Management
final allUsersProvider = StreamProvider<List<AppUserModel>>((ref) {
  return AuthService.instance.watchAllUsers();
});
