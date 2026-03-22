import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/parent.dart';
import '../models/child.dart';
import '../models/task.dart';
import '../models/activity_log.dart';

class CloudSyncService {
  FirebaseFirestore? _firestore;
  FirebaseAuth? _auth;

  /// Get Firestore instance
  FirebaseFirestore? get _getFirestore {
    if (_firestore == null && isFirebaseAvailable) {
      try {
        _firestore = FirebaseFirestore.instance;
      } catch (e) {
        print('⚠️ Could not get Firestore instance: $e');
        return null;
      }
    }
    return _firestore;
  }

  /// Get Firebase Auth instance
  FirebaseAuth? get _getAuth {
    if (_auth == null && isFirebaseAvailable) {
      try {
        _auth = FirebaseAuth.instance;
      } catch (e) {
        print('⚠️ Could not get Firebase Auth instance: $e');
        return null;
      }
    }
    return _auth;
  }

  /// Check if Firebase is configured
  bool get isFirebaseAvailable {
    try {
      return Firebase.apps.isNotEmpty;
    } catch (e) {
      print('⚠️ Firebase not available: $e');
      return false;
    }
  }

  /// Firebase Authentication - Signup
  Future<String?> signupWithFirebase(
      String email, String password, String name) async {
    if (!isFirebaseAvailable) {
      print('⚠️ Firebase not available');
      return null;
    }

    try {
      final auth = _getAuth;
      if (auth == null) throw Exception('Firebase Auth not available');

      final credential = await auth.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );

      final userId = credential.user?.uid;
      if (userId != null) {
        // Save parent profile to Firestore
        final firestore = _getFirestore;
        if (firestore != null) {
          await firestore.collection('parents').doc(userId).set({
            'email': email,
            'name': name,
            'createdAt': FieldValue.serverTimestamp(),
            'lastSyncTime': FieldValue.serverTimestamp(),
          });
        }
        print('✅ User signed up with Firebase: $userId');
      }

      return userId;
    } catch (e) {
      print('❌ Firebase signup error: $e');
      rethrow;
    }
  }

  /// Create parent profile in Firestore for current authenticated user
  Future<bool> createParentProfile(String userId, String email, String name) async {
    if (!isFirebaseAvailable) {
      print('⚠️ Firebase not available');
      return false;
    }

    try {
      final firestore = _getFirestore;
      if (firestore == null) throw Exception('Firestore not available');

      await firestore.collection('parents').doc(userId).set({
        'email': email,
        'name': name,
        'createdAt': FieldValue.serverTimestamp(),
        'lastSyncTime': FieldValue.serverTimestamp(),
      });
      
      print('✅ Parent profile created in Firestore for user: $userId');
      return true;
    } catch (e) {
      print('❌ Failed to create parent profile: $e');
      return false;
    }
  }

  /// Firebase Authentication - Login
  Future<Map<String, dynamic>?> loginWithFirebase(
      String email, String password) async {
    if (!isFirebaseAvailable) {
      print('⚠️ Firebase not available for login');
      print('🔍 Reason: Firebase initialization likely failed on this device');
      print('💡 This can happen if SHA-1 is not added to Firebase Console');
      return null;
    }

    try {
      final auth = _getAuth;
      if (auth == null) {
        print('❌ Firebase Auth instance is null');
        throw Exception('Firebase Auth not available');
      }

      print('🔄 Attempting Firebase login for: $email');
      
      final credential = await auth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );

      final userId = credential.user?.uid;
      
      if (userId != null) {
        print('✅ Firebase authentication successful: $userId');
        print('📧 User email: ${credential.user?.email}');
        
        // Check if parent document exists in Firestore
        final firestore = _getFirestore;
        
        if (firestore != null) {
          try {
            final parentDoc =
                await firestore.collection('parents').doc(userId).get();
            if (parentDoc.exists) {
              final name = parentDoc.data()?['name'] ?? '';
              print('📄 Found Firestore document for user');
              return {
                'userId': userId,
                'email': email,
                'name': name,
              };
            } else {
              print('⚠️ No parent profile found in Firestore - creating default profile');
              // Automatically create a default parent profile
              try {
                await firestore.collection('parents').doc(userId).set({
                  'email': email,
                  'name': email.split('@')[0], // Use email username as default name
                  'createdAt': FieldValue.serverTimestamp(),
                  'lastSyncTime': FieldValue.serverTimestamp(),
                });
                print('✅ Created default parent profile for user: $userId');
                return {
                  'userId': userId,
                  'email': email,
                  'name': email.split('@')[0],
                };
              } catch (createError) {
                print('❌ Failed to create parent profile: $createError');
                // Sign out the user since we couldn't create their profile
                await _getAuth?.signOut();
                print('🚪 User signed out - profile creation failed');
                return {
                  'error': 'NO_PARENT_PROFILE',
                  'userId': userId,
                  'email': email,
                };
              }
            }
          } catch (firestoreError) {
            print('⚠️ Firestore access error: $firestoreError');
            rethrow;
          }
        } else {
          print('⚠️ Firestore not available');
          return null;
        }
      }

      return null;
    } catch (e) {
      print('❌ Firebase login error: $e');
      rethrow;
    }
  }

  /// Get current Firebase authenticated user
  Future<Map<String, String>?> getCurrentFirebaseUser() async {
    if (!isFirebaseAvailable) return null;
    
    try {
      final auth = _getAuth;
      if (auth == null) return null;
      
      final user = auth.currentUser;
      if (user != null) {
        return {
          'userId': user.uid,
          'email': user.email ?? '',
        };
      }
      return null;
    } catch (e) {
      print('❌ Error getting current Firebase user: $e');
      return null;
    }
  }

  /// Get parent data from Firestore
  Future<Map<String, dynamic>?> getParentFromFirestore(String userId) async {
    if (!isFirebaseAvailable) return null;
    
    try {
      final firestore = _getFirestore;
      if (firestore == null) return null;
      
      final parentDoc = await firestore.collection('parents').doc(userId).get();
      if (parentDoc.exists) {
        return parentDoc.data();
      }
      return null;
    } catch (e) {
      print('❌ Error getting parent from Firestore: $e');
      return null;
    }
  }

  /// Sign out from Firebase
  Future<void> signOutFromFirebase() async {
    if (!isFirebaseAvailable) return;
    
    try {
      final auth = _getAuth;
      if (auth != null) {
        await auth.signOut();
        print('🚪 Signed out from Firebase');
      }
    } catch (e) {
      print('❌ Error signing out from Firebase: $e');
      rethrow;
    }
  }

  /// Sync local data to cloud (upload)
  Future<void> syncToCloud(
    Parent parent,
    List<Child> children,
    List<Task> tasks,
    List<ActivityLog> activityLogs,
  ) async {
    if (!isFirebaseAvailable) {
      print('⚠️ Firebase not configured. Skipping cloud sync.');
      return;
    }

    try {
      final firestore = _getFirestore;
      if (firestore == null) throw Exception('Firestore not available');

      final userId = parent.id;

      // Create a batch write for atomic operation
      final batch = firestore.batch();

      // Save parent data
      final parentRef = firestore.collection('parents').doc(userId);
      batch.set(
          parentRef,
          {
            'email': parent.email,
            'name': parent.name,
            'lastSyncTime': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true));

      // Save children
      for (var child in children) {
        final childRef = firestore
            .collection('parents')
            .doc(userId)
            .collection('children')
            .doc(child.id);
        batch.set(childRef, child.toJson());
      }

      // Save tasks
      for (var task in tasks) {
        final taskRef = firestore
            .collection('parents')
            .doc(userId)
            .collection('tasks')
            .doc(task.id);
        batch.set(taskRef, task.toJson());
      }

      // Save activity logs
      for (var log in activityLogs) {
        final logRef = firestore
            .collection('parents')
            .doc(userId)
            .collection('activityLogs')
            .doc(log.id);
        batch.set(logRef, log.toJson());
      }

      await batch.commit();

      // Update last sync time in local storage
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('lastSyncTime', DateTime.now().toIso8601String());

      print('✅ Data synced to cloud successfully');
    } catch (e) {
      print('❌ Error syncing to cloud: $e');
      // Don't rethrow - allow app to continue with local storage
    }
  }

  /// Sync cloud data to local (download)
  Future<Map<String, dynamic>> syncFromCloud(String userId) async {
    if (!isFirebaseAvailable) {
      print('⚠️ Firebase not configured. Skipping cloud sync.');
      return {
        'children': <Child>[],
        'tasks': <Task>[],
        'activityLogs': <ActivityLog>[],
      };
    }

    try {
      final firestore = _getFirestore;
      if (firestore == null) {
        throw Exception('Firestore not available');
      }

      // Get children
      final childrenSnapshot = await firestore
          .collection('parents')
          .doc(userId)
          .collection('children')
          .get();

      final children = childrenSnapshot.docs
          .map((doc) => Child.fromJson(doc.data()))
          .toList();

      // Get tasks
      final tasksSnapshot = await firestore
          .collection('parents')
          .doc(userId)
          .collection('tasks')
          .get();

      final tasks =
          tasksSnapshot.docs.map((doc) => Task.fromJson(doc.data())).toList();

      // Get activity logs
      final logsSnapshot = await firestore
          .collection('parents')
          .doc(userId)
          .collection('activityLogs')
          .get();

      final activityLogs = logsSnapshot.docs
          .map((doc) => ActivityLog.fromJson(doc.data()))
          .toList();

      // Update last sync time in local storage
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('lastSyncTime', DateTime.now().toIso8601String());

      print('✅ Data synced from cloud successfully');
      print('  - Children: ${children.length}');
      print('  - Tasks: ${tasks.length}');
      print('  - Activity Logs: ${activityLogs.length}');

      return {
        'children': children,
        'tasks': tasks,
        'activityLogs': activityLogs,
      };
    } catch (e) {
      print('❌ Error syncing from cloud: $e');
      // Return empty data instead of throwing
      return {
        'children': <Child>[],
        'tasks': <Task>[],
        'activityLogs': <ActivityLog>[],
      };
    }
  }

  /// Get last sync time
  Future<DateTime?> getLastSyncTime() async {
    final prefs = await SharedPreferences.getInstance();
    final syncTimeStr = prefs.getString('lastSyncTime');
    if (syncTimeStr != null) {
      return DateTime.parse(syncTimeStr);
    }
    return null;
  }

  /// Auto-sync: Upload local changes to cloud
  Future<void> autoSyncToCloud(
    Parent parent,
    List<Child> children,
    List<Task> tasks,
    List<ActivityLog> activityLogs,
  ) async {
    if (!isFirebaseAvailable) return;

    try {
      await syncToCloud(parent, children, tasks, activityLogs);
    } catch (e) {
      print('Auto-sync failed: $e');
      // Don't throw error, just log it
    }
  }
}
