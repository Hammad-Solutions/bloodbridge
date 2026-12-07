import 'package:flutter/foundation.dart';
import 'package:firebase_core/firebase_core.dart';

// Public Firebase web app identifiers, from the Firebase CLI.
const bloodBridgeFirebaseWebOptions = FirebaseOptions(
  apiKey: 'AIzaSyB5p2ZnCfEpcf3fW9VYB6tbFGXPchvh4Y0',
  appId: '1:955804937042:web:cc7f050e6c7ec986c9a88b',
  messagingSenderId: '955804937042',
  projectId: 'bloodbridge-pk-7f43',
  authDomain: 'bloodbridge-pk-7f43.firebaseapp.com',
);

const bloodBridgeFirebaseAndroidOptions = FirebaseOptions(
  apiKey: 'AIzaSyBs6DdrnWVkNbe55obj9jxfiRa-ivSrlAY',
  appId: '1:955804937042:android:e8b185610d6cf0ddc9a88b',
  messagingSenderId: '955804937042',
  projectId: 'bloodbridge-pk-7f43',
);

const bloodBridgeFirebaseIosOptions = FirebaseOptions(
  apiKey: 'AIzaSyAUyG4HDCr8dYlqiYmnfXvA7f5gPaHP6Qo',
  appId: '1:955804937042:ios:0bf19070447807fac9a88b',
  messagingSenderId: '955804937042',
  projectId: 'bloodbridge-pk-7f43',
  iosBundleId: 'org.bloodline.bloodline',
);
FirebaseOptions get bloodBridgeFirebaseOptions {
  if (kIsWeb) return bloodBridgeFirebaseWebOptions;
  return switch (defaultTargetPlatform) {
    TargetPlatform.android => bloodBridgeFirebaseAndroidOptions,
    TargetPlatform.iOS => bloodBridgeFirebaseIosOptions,
    _ => throw UnsupportedError('Open BloodBridge on web, Android, or iOS.'),
  };
}
