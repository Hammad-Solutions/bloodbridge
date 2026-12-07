import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import 'firebase_web_options.dart';

final class AppServices {
  AppServices(this.auth, this.database);

  final FirebaseAuth auth;
  final FirebaseFirestore database;
  final registering = ValueNotifier(false);

  static Future<AppServices> open() async {
    const emulator = bool.fromEnvironment('BLOODBRIDGE_USE_EMULATORS');
    final app = emulator
        ? await Firebase.initializeApp(
            name: 'bloodbridge-test',
            demoProjectId: 'demo-bloodbridge',
          )
        : await Firebase.initializeApp(
            name: kIsWeb ? 'bloodbridge-auth' : null,
            options: bloodBridgeFirebaseOptions,
          );
    final auth = FirebaseAuth.instanceFor(app: app);
    final database = FirebaseFirestore.instanceFor(app: app);
    // Avoid keeping private profile fields in a disk cache on shared devices.
    database.settings = const Settings(persistenceEnabled: false);
    if (emulator) {
      final host = !kIsWeb && defaultTargetPlatform == TargetPlatform.android
          ? '10.0.2.2'
          : '127.0.0.1';
      await auth.useAuthEmulator(host, 9099, automaticHostMapping: false);
      database.useFirestoreEmulator(host, 8080, automaticHostMapping: false);
    }
    return AppServices(auth, database);
  }

  Future<void> register(String email, String password) async {
    registering.value = true;
    try {
      if (kIsWeb) await auth.setPersistence(Persistence.NONE);
      await auth.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );
      await auth.signOut();
    } finally {
      registering.value = false;
    }
  }

  Future<void> signIn(String email, String password, bool remember) async {
    if (kIsWeb) {
      await auth.setPersistence(
        remember ? Persistence.LOCAL : Persistence.SESSION,
      );
    }
    await auth.signInWithEmailAndPassword(email: email, password: password);
  }

  Future<void> sendResetLink(String email) async {
    try {
      await auth.sendPasswordResetEmail(email: email);
    } on FirebaseAuthException catch (error) {
      if (error.code != 'user-not-found') rethrow;
    }
  }
}

String accountMessage(Object error) {
  if (error is FirebaseAuthException) {
    return switch (error.code) {
      'email-already-in-use' =>
        'There is already an account for this email. Sign in instead.',
      'weak-password' => 'Choose a stronger password.',
      'invalid-email' => 'Enter a valid email address.',
      'invalid-credential' ||
      'invalid-login-credentials' ||
      'wrong-password' ||
      'user-not-found' => 'Email or password is incorrect.',
      'network-request-failed' => 'Check your connection and try again.',
      'too-many-requests' =>
        'Too many attempts. Wait a little before trying again.',
      'user-disabled' => 'This account is disabled.',
      _ => 'This account action could not be completed. Try again.',
    };
  }
  if (error is FirebaseException) {
    return switch (error.code) {
      'permission-denied' => 'Your account cannot access this record. Sign out and back in to refresh access.',
      'unavailable' ||
      'deadline-exceeded' ||
      'not-found' ||
      'failed-precondition' =>
        'The data service is unavailable right now. Try again later.',
      _ => 'This update could not be completed. Try again.',
    };
  }
  if (error is TimeoutException) return 'The service took too long. Try again.';
  return 'Something went wrong. Try again.';
}
