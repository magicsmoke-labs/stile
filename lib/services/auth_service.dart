import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:google_sign_in/google_sign_in.dart';
import 'package:stile/models/app_user_model.dart';

/// Top-level Google sign-in function with strict platform isolation.
Future<UserCredential?> signInWithGoogle() async {
  return AuthService.instance.signInWithGoogle();
}

class AuthService {
  AuthService._();
  static final AuthService instance = AuthService._();

  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _usersCol =>
      _firestore.collection('users');

  /// Stream of raw Firebase auth state.
  Stream<User?> get authStateChanges => _auth.authStateChanges();

  /// Current Firebase User
  User? get currentUser => _auth.currentUser;

  /// Signs in using Google Auth with strict platform isolation:
  /// - Web: GoogleAuthProvider with signInWithPopup
  /// - Mobile/Android: GoogleSignIn package with signInWithCredential
  Future<UserCredential?> signInWithGoogle() async {
    final FirebaseAuth auth = FirebaseAuth.instance;
    UserCredential userCredential;

    if (kIsWeb) {
      // WEB IMPLEMENTATION: Use GoogleAuthProvider with signInWithPopup
      GoogleAuthProvider authProvider = GoogleAuthProvider();
      authProvider.addScope('email');
      authProvider.addScope('profile');
      userCredential = await auth.signInWithPopup(authProvider);
    } else {
      // ANDROID / MOBILE IMPLEMENTATION: Use GoogleSignIn package
      final GoogleSignIn googleSignIn = GoogleSignIn(
        scopes: ['email', 'profile'],
      );
      final GoogleSignInAccount? googleUser = await googleSignIn.signIn();
      if (googleUser == null) {
        // User canceled the sign-in flow
        return null;
      }
      final GoogleSignInAuthentication googleAuth = await googleUser.authentication;
      final OAuthCredential credential = GoogleAuthProvider.credential(
        accessToken: googleAuth.accessToken,
        idToken: googleAuth.idToken,
      );
      userCredential = await auth.signInWithCredential(credential);
    }

    // After authenticating, ensure user document exists in /users/{uid}
    final user = userCredential.user;
    if (user != null) {
      final userDocRef = FirebaseFirestore.instance.collection('users').doc(user.uid);
      final doc = await userDocRef.get();
      if (!doc.exists) {
        await userDocRef.set({
          'email': user.email,
          'displayName': user.displayName ?? '',
          'photoUrl': user.photoURL ?? '',
          'role': 'pending',
          'createdAt': FieldValue.serverTimestamp(),
        });
      }
    }

    return userCredential;
  }

  /// Signs out from Firebase and GoogleSignIn.
  Future<void> signOut() async {
    if (!kIsWeb) {
      try {
        await GoogleSignIn().signOut();
      } catch (_) {}
    }
    await _auth.signOut();
  }

  /// Streams the authenticated user's Firestore profile doc at `/users/{uid}`.
  Stream<AppUserModel?> watchUserProfile(String uid) {
    return _usersCol.doc(uid).snapshots().map((doc) {
      if (!doc.exists) return null;
      return AppUserModel.fromFirestore(doc);
    });
  }

  /// Streams all users in the system for Admin Staff Management.
  Stream<List<AppUserModel>> watchAllUsers() {
    return _usersCol.snapshots().map(
          (snap) => snap.docs.map((d) => AppUserModel.fromFirestore(d)).toList(),
        );
  }

  /// Updates the role of a user document in Firestore.
  Future<void> updateUserRole(String uid, String newRole) async {
    await _usersCol.doc(uid).update({
      'role': newRole,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }
}
