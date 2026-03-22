import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import '../models/child.dart';

/// Service to manage child data in Firebase Firestore
class FirebaseChildService {
  FirebaseFirestore? _firestore;
  
  /// Check if Firebase is available
  bool get isAvailable {
    try {
      return Firebase.apps.isNotEmpty;
    } catch (e) {
      return false;
    }
  }

  /// Get Firestore instance (null if Firebase not initialized)
  FirebaseFirestore? get _getFirestore {
    if (_firestore == null && isAvailable) {
      try {
        _firestore = FirebaseFirestore.instance;
      } catch (e) {
        print('⚠️ Could not get Firestore instance: $e');
        return null;
      }
    }
    return _firestore;
  }

  /// Get reference to a parent's children collection
  CollectionReference? _getChildrenCollection(String parentId) {
    final firestore = _getFirestore;
    if (firestore == null) return null;
    return firestore.collection('parents').doc(parentId).collection('children');
  }

  /// Add a new child to Firebase
  Future<String> addChild(String parentId, Child child) async {
    if (!isAvailable) {
      throw Exception('Firebase is not available');
    }
    
    try {
      final collection = _getChildrenCollection(parentId);
      if (collection == null) throw Exception('Could not access Firestore');
      
      // Convert child to map
      final childData = child.toMap();
      
      // Add createdAt and updatedAt timestamps
      childData['createdAt'] = FieldValue.serverTimestamp();
      childData['updatedAt'] = FieldValue.serverTimestamp();
      
      // Add to Firestore
      final docRef = await collection.add(childData);
      
      print('✅ Child added to Firebase: ${docRef.id}');
      return docRef.id;
    } catch (e) {
      print('❌ Error adding child to Firebase: $e');
      rethrow;
    }
  }

  /// Update an existing child in Firebase
  Future<void> updateChild(String parentId, Child child) async {
    if (!isAvailable) {
      throw Exception('Firebase is not available');
    }
    
    try {
      final collection = _getChildrenCollection(parentId);
      if (collection == null) throw Exception('Could not access Firestore');
      
      final childData = child.toMap();
      childData['updatedAt'] = FieldValue.serverTimestamp();
      
      await collection.doc(child.id).update(childData);
      
      print('✅ Child updated in Firebase: ${child.id}');
    } catch (e) {
      print('❌ Error updating child in Firebase: $e');
      rethrow;
    }
  }

  /// Delete a child from Firebase
  Future<void> deleteChild(String parentId, String childId) async {
    if (!isAvailable) {
      throw Exception('Firebase is not available');
    }
    
    try {
      final collection = _getChildrenCollection(parentId);
      if (collection == null) throw Exception('Could not access Firestore');
      
      await collection.doc(childId).delete();
      print('✅ Child deleted from Firebase: $childId');
    } catch (e) {
      print('❌ Error deleting child from Firebase: $e');
      rethrow;
    }
  }

  /// Get a single child from Firebase
  Future<Child?> getChild(String parentId, String childId) async {
    if (!isAvailable) {
      throw Exception('Firebase is not available');
    }
    
    try {
      final collection = _getChildrenCollection(parentId);
      if (collection == null) throw Exception('Could not access Firestore');
      
      final doc = await collection.doc(childId).get();
      
      if (doc.exists) {
        final data = doc.data() as Map<String, dynamic>;
        return Child.fromMap({...data, 'id': doc.id});
      }
      return null;
    } catch (e) {
      print('❌ Error getting child from Firebase: $e');
      rethrow;
    }
  }

  /// Get all children for a parent from Firebase
  Future<List<Child>> getChildren(String parentId) async {
    if (!isAvailable) {
      throw Exception('Firebase is not available');
    }
    
    try {
      final collection = _getChildrenCollection(parentId);
      if (collection == null) throw Exception('Could not access Firestore');
      
      final querySnapshot = await collection.get();
      
      return querySnapshot.docs.map((doc) {
        final data = doc.data() as Map<String, dynamic>;
        return Child.fromMap({...data, 'id': doc.id});
      }).toList();
    } catch (e) {
      print('❌ Error getting children from Firebase: $e');
      rethrow;
    }
  }

  /// Stream of all children for a parent (real-time updates)
  Stream<List<Child>> streamChildren(String parentId) {
    if (!isAvailable) {
      return Stream.value([]);
    }
    
    final collection = _getChildrenCollection(parentId);
    if (collection == null) {
      return Stream.value([]);
    }
    
    return collection
        .orderBy('name')
        .snapshots()
        .map((snapshot) {
      return snapshot.docs.map((doc) {
        final data = doc.data() as Map<String, dynamic>;
        return Child.fromMap({...data, 'id': doc.id});
      }).toList();
    });
  }

  /// Update child's total points
  Future<void> updateChildPoints(String parentId, String childId, int points) async {
    if (!isAvailable) {
      throw Exception('Firebase is not available');
    }
    
    try {
      final collection = _getChildrenCollection(parentId);
      if (collection == null) throw Exception('Could not access Firestore');
      
      await collection.doc(childId).update({
        'totalPoints': points,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      print('✅ Child points updated in Firebase: $childId - $points points');
    } catch (e) {
      print('❌ Error updating child points in Firebase: $e');
      rethrow;
    }
  }

  /// Increment child's total points
  Future<void> incrementChildPoints(String parentId, String childId, int pointsToAdd) async {
    if (!isAvailable) {
      throw Exception('Firebase is not available');
    }
    
    try {
      final collection = _getChildrenCollection(parentId);
      if (collection == null) throw Exception('Could not access Firestore');
      
      await collection.doc(childId).update({
        'totalPoints': FieldValue.increment(pointsToAdd),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      print('✅ Child points incremented in Firebase: $childId - +$pointsToAdd points');
    } catch (e) {
      print('❌ Error incrementing child points in Firebase: $e');
      rethrow;
    }
  }

  /// Verify child login credentials
  Future<Child?> verifyChildLogin(String parentId, String childName, String password) async {
    if (!isAvailable) {
      throw Exception('Firebase is not available');
    }
    
    try {
      final collection = _getChildrenCollection(parentId);
      if (collection == null) throw Exception('Could not access Firestore');
      
      final querySnapshot = await collection
          .where('name', isEqualTo: childName)
          .where('password', isEqualTo: password)
          .limit(1)
          .get();

      if (querySnapshot.docs.isNotEmpty) {
        final doc = querySnapshot.docs.first;
        final data = doc.data() as Map<String, dynamic>;
        return Child.fromMap({...data, 'id': doc.id});
      }
      return null;
    } catch (e) {
      print('❌ Error verifying child login: $e');
      rethrow;
    }
  }

  /// Search children by name
  Future<List<Child>> searchChildrenByName(String parentId, String searchQuery) async {
    if (!isAvailable) {
      throw Exception('Firebase is not available');
    }
    
    try {
      final collection = _getChildrenCollection(parentId);
      if (collection == null) throw Exception('Could not access Firestore');
      
      final querySnapshot = await collection.get();
      
      // Filter by name (Firestore doesn't support case-insensitive search natively)
      final children = querySnapshot.docs.map((doc) {
        final data = doc.data() as Map<String, dynamic>;
        return Child.fromMap({...data, 'id': doc.id});
      }).where((child) {
        return child.name.toLowerCase().contains(searchQuery.toLowerCase());
      }).toList();
      
      return children;
    } catch (e) {
      print('❌ Error searching children: $e');
      rethrow;
    }
  }

  /// Get children sorted by total points (leaderboard)
  Future<List<Child>> getChildrenLeaderboard(String parentId) async {
    if (!isAvailable) {
      throw Exception('Firebase is not available');
    }
    
    try {
      final collection = _getChildrenCollection(parentId);
      if (collection == null) throw Exception('Could not access Firestore');
      
      final querySnapshot = await collection
          .orderBy('totalPoints', descending: true)
          .get();
      
      return querySnapshot.docs.map((doc) {
        final data = doc.data() as Map<String, dynamic>;
        return Child.fromMap({...data, 'id': doc.id});
      }).toList();
    } catch (e) {
      print('❌ Error getting children leaderboard: $e');
      rethrow;
    }
  }

  /// Stream children sorted by points (real-time leaderboard)
  Stream<List<Child>> streamChildrenLeaderboard(String parentId) {
    if (!isAvailable) {
      return Stream.value([]);
    }
    
    final collection = _getChildrenCollection(parentId);
    if (collection == null) {
      return Stream.value([]);
    }
    
    return collection
        .orderBy('totalPoints', descending: true)
        .snapshots()
        .map((snapshot) {
      return snapshot.docs.map((doc) {
        final data = doc.data() as Map<String, dynamic>;
        return Child.fromMap({...data, 'id': doc.id});
      }).toList();
    });
  }

  /// Batch update multiple children
  Future<void> batchUpdateChildren(String parentId, List<Child> children) async {
    if (!isAvailable) {
      throw Exception('Firebase is not available');
    }
    
    if (_firestore == null) throw Exception('Firestore is not initialized');
    
    try {
      final collection = _getChildrenCollection(parentId);
      if (collection == null) throw Exception('Could not access Firestore');
      
      final batch = _firestore!.batch();
      
      for (final child in children) {
        final docRef = collection.doc(child.id);
        final childData = child.toMap();
        childData['updatedAt'] = FieldValue.serverTimestamp();
        batch.update(docRef, childData);
      }
      
      await batch.commit();
      print('✅ Batch update completed for ${children.length} children');
    } catch (e) {
      print('❌ Error batch updating children: $e');
      rethrow;
    }
  }

  /// Check if a child name already exists for a parent
  Future<bool> childNameExists(String parentId, String childName, {String? excludeChildId}) async {
    if (!isAvailable) {
      throw Exception('Firebase is not available');
    }
    
    try {
      final collection = _getChildrenCollection(parentId);
      if (collection == null) throw Exception('Could not access Firestore');
      
      var query = collection.where('name', isEqualTo: childName);
      
      final querySnapshot = await query.get();
      
      if (excludeChildId != null) {
        // Exclude the current child when updating
        return querySnapshot.docs.any((doc) => doc.id != excludeChildId);
      }
      
      return querySnapshot.docs.isNotEmpty;
    } catch (e) {
      print('❌ Error checking child name: $e');
      rethrow;
    }
  }
}
