import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/parent.dart';
import '../models/child.dart';
import '../models/task.dart';
import '../models/activity_log.dart';
import 'cloud_sync_service.dart';
import 'firebase_child_service.dart';

class AuthService extends ChangeNotifier {
  Parent? _currentParent;
  List<Child> _children = [];
  List<Task> _tasks = [];
  List<ActivityLog> _activityLogs = [];
  bool _isLoading = false;
  bool _isParentLoggedIn = false; // Track if parent is actively logged in
  String? _lastLoginError; // Store the last login error type
  final CloudSyncService _cloudSync = CloudSyncService();
  final FirebaseChildService _firebaseChildService = FirebaseChildService();

  Parent? get currentParent => _currentParent;
  List<Child> get children => _children;
  List<Task> get tasks => _tasks;
  List<ActivityLog> get activityLogs => _activityLogs;
  bool get isLoading => _isLoading;
  bool get isAuthenticated => _isParentLoggedIn; // Changed to use the login flag
  bool get isCloudSyncAvailable => _cloudSync.isFirebaseAvailable;
  String? get lastLoginError => _lastLoginError;

  /// Check if this is the first time the app is being run
  Future<bool> isFirstTimeSetup() async {
    final prefs = await SharedPreferences.getInstance();
    return !prefs.containsKey('first_time_setup_complete');
  }

  /// Mark first time setup as complete
  Future<void> markFirstTimeSetupComplete() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('first_time_setup_complete', true);
  }

  Future<void> initialize() async {
    _isLoading = true;
    notifyListeners();

    try {
      // First, check if Firebase has an authenticated user
      if (isCloudSyncAvailable) {
        try {
          final firebaseUser = await _cloudSync.getCurrentFirebaseUser();
          if (firebaseUser != null) {
            print('🔐 Firebase user already authenticated: ${firebaseUser['userId']}');
            // Try to load parent data from local storage or Firestore
            final prefs = await SharedPreferences.getInstance();
            final parentData = prefs.getString('currentParent');
            
            if (parentData != null) {
              try {
                _currentParent = Parent.fromJson(json.decode(parentData));
                print('✅ Loaded parent from local storage');
              } catch (e) {
                print('⚠️ Error parsing local parent data: $e');
                _currentParent = null;
              }
            } else {
              // No local data, try to get from Firestore
              print('📥 Fetching parent data from Firestore...');
              try {
                final firestoreData = await _cloudSync.getParentFromFirestore(firebaseUser['userId']!);
                if (firestoreData != null) {
                  _currentParent = Parent(
                    id: firebaseUser['userId']!,
                    email: firestoreData['email'] ?? '',
                    name: firestoreData['name'] ?? '',
                    password: '', // Don't store password
                  );
                  // Save to local storage
                  await prefs.setString('currentParent', json.encode(_currentParent!.toJson()));
                  print('✅ Loaded parent from Firestore');
                }
              } catch (e) {
                print('⚠️ Error fetching parent from Firestore: $e');
                _currentParent = null;
              }
            }
            
            // Load children, tasks, activity logs
            if (_currentParent != null) {
              try {
                await loadChildren();
                await loadTasks();
                await loadActivityLogs();
              } catch (e) {
                print('⚠️ Error loading user data: $e');
              }
            }
            
            _isLoading = false;
            notifyListeners();
            return;
          }
        } catch (e) {
          print('⚠️ Firebase auth check failed: $e');
          print('Stack trace: ${StackTrace.current}');
          // Continue with local storage check
        }
      }
      
      // Fallback: check local storage
      try {
        final prefs = await SharedPreferences.getInstance();
        final parentData = prefs.getString('currentParent');

        if (parentData != null) {
          try {
            _currentParent = Parent.fromJson(json.decode(parentData));
            await loadChildren();
            await loadTasks();
            await loadActivityLogs();
            print('✅ Loaded data from local storage');
          } catch (e) {
            print('⚠️ Error loading local data: $e');
            _currentParent = null;
          }
        }
      } catch (e) {
        print('⚠️ Error accessing local storage: $e');
      }
    } catch (e) {
      print('❌ Critical error during initialization: $e');
      print('Stack trace: ${StackTrace.current}');
      // Reset state on error
      _currentParent = null;
      _children = [];
      _tasks = [];
      _activityLogs = [];
    }

    _isLoading = false;
    notifyListeners();
  }

  /// Complete profile for existing Firebase Auth user (no Firestore document)
  Future<bool> completeProfile(String email, String name, String password) async {
    _isLoading = true;
    _lastLoginError = null;
    notifyListeners();

    try {
      if (isCloudSyncAvailable) {
        // Login to get the Firebase user ID
        final loginResult = await _cloudSync.loginWithFirebase(email, password);
        
        if (loginResult != null && loginResult['error'] == 'NO_PARENT_PROFILE') {
          // User exists in Firebase Auth but not in Firestore
          final userId = loginResult['userId'] as String;
          
          // Create the Firestore document
          final created = await _cloudSync.createParentProfile(userId, email, name);
          
          if (created) {
            // Create parent object
            final parent = Parent(
              id: userId,
              email: email,
              name: name,
              password: password,
            );

            _currentParent = parent;

            // Save to local storage
            final prefs = await SharedPreferences.getInstance();
            await prefs.setString('currentParent', json.encode(parent.toJson()));

            print('✅ Profile completed for user: $userId');
            _isLoading = false;
            notifyListeners();
            return true;
          }
        }
      }
      
      _isLoading = false;
      notifyListeners();
      return false;
    } catch (e) {
      print('❌ Error completing profile: $e');
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> signup(String email, String name, String password) async {
    _isLoading = true;
    notifyListeners();

    try {
      // Try Firebase signup first if available
      if (isCloudSyncAvailable) {
        try {
          final userId =
              await _cloudSync.signupWithFirebase(email, password, name);

          if (userId != null) {
            // Create parent with Firebase UID
            final parent = Parent(
              id: userId,
              email: email,
              name: name,
              password: password,
            );

            _currentParent = parent;

            // Save to local storage as backup
            final prefs = await SharedPreferences.getInstance();
            await prefs.setString(
                'currentParent', json.encode(parent.toJson()));

            final existingUsers = prefs.getStringList('users') ?? [];
            existingUsers.add(json.encode(parent.toJson()));
            await prefs.setStringList('users', existingUsers);

            print('✅ Parent signed up with Firebase');
            _isLoading = false;
            notifyListeners();
            return true;
          }
        } catch (e) {
          print('⚠️ Firebase signup failed: $e');
          // Fall back to local storage
        }
      }

      // Local storage signup (fallback or if Firebase not available)
      final prefs = await SharedPreferences.getInstance();

      // Check if user already exists locally
      final existingUsers = prefs.getStringList('users') ?? [];
      for (var userData in existingUsers) {
        final user = Parent.fromJson(json.decode(userData));
        if (user.email == email) {
          _isLoading = false;
          notifyListeners();
          return false; // User already exists
        }
      }

      // Create new parent
      final parent = Parent(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        email: email,
        name: name,
        password: password,
      );

      existingUsers.add(json.encode(parent.toJson()));
      await prefs.setStringList('users', existingUsers);

      _currentParent = parent;
      await prefs.setString('currentParent', json.encode(parent.toJson()));

      print('✅ Parent signed up locally');
      _isLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      print('❌ Signup error: $e');
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> login(String email, String password) async {
    _isLoading = true;
    _lastLoginError = null; // Clear previous error
    notifyListeners();

    try {
      // Try Firebase login first if available
      if (isCloudSyncAvailable) {
        try {
          final firebaseData =
              await _cloudSync.loginWithFirebase(email, password);

          if (firebaseData != null) {
            // Check if this is a NO_PARENT_PROFILE error
            if (firebaseData['error'] == 'NO_PARENT_PROFILE') {
              print('⚠️ Firebase user exists but no parent profile - redirecting to signup');
              _lastLoginError = 'NO_PARENT_PROFILE';
              _isLoading = false;
              notifyListeners();
              // Return false to indicate login failed
              return false;
            }

            final userId = firebaseData['userId'] as String;
            final userName = firebaseData['name'] as String;

            // Create parent with Firebase UID
            final parent = Parent(
              id: userId,
              email: email,
              name: userName,
              password: password,
            );

            _currentParent = parent;

            // Save to local storage
            final prefs = await SharedPreferences.getInstance();
            await prefs.setString(
                'currentParent', json.encode(parent.toJson()));

            // Try to sync data from cloud (but don't fail login if sync fails)
            try {
              print('📥 Syncing data from cloud...');
              final cloudData = await _cloudSync.syncFromCloud(userId);

              _children = cloudData['children'] as List<Child>;
              _tasks = cloudData['tasks'] as List<Task>;
              _activityLogs = cloudData['activityLogs'] as List<ActivityLog>;

              // Save synced data to local storage as backup
              await saveChildren();
              await saveTasks();
              await saveActivityLogs();
              print('✅ Cloud sync successful');
            } catch (syncError) {
              print('⚠️ Cloud sync failed, but login will continue: $syncError');
              // Initialize with empty data if sync fails
              _children = [];
              _tasks = [];
              _activityLogs = [];
            }

            print('✅ Parent logged in with Firebase (userId: $userId)');
            _isParentLoggedIn = true; // Set login flag
            
            _isLoading = false;
            notifyListeners();
            return true;
          }
        } catch (e, stackTrace) {
          print('⚠️ Firebase authentication error: $e');
          print('📍 Stack trace: $stackTrace');
          // Fall back to local storage
        }
      }

      // Local storage login (fallback or if Firebase not available)
      print('🔍 Trying local storage login...');
      final prefs = await SharedPreferences.getInstance();
      final existingUsers = prefs.getStringList('users') ?? [];
      print('📊 Found ${existingUsers.length} users in local storage');

      for (var userData in existingUsers) {
        final user = Parent.fromJson(json.decode(userData));
        if (user.email == email && user.password == password) {
          _currentParent = user;
          _isParentLoggedIn = true; // Set login flag
          await prefs.setString('currentParent', json.encode(user.toJson()));
          await loadChildren();
          await loadTasks();

          print('✅ Parent logged in locally');
          _isLoading = false;
          notifyListeners();
          return true;
        }
      }

      print('❌ No matching credentials found in local storage');
      _isLoading = false;
      notifyListeners();
      return false; // Invalid credentials
    } catch (e, stackTrace) {
      print('❌ Login error: $e');
      print('📍 Stack trace: $stackTrace');
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<void> logout() async {
    // Sign out from Firebase if available
    if (isCloudSyncAvailable) {
      try {
        await _cloudSync.signOutFromFirebase();
        print('✅ Signed out from Firebase');
      } catch (e) {
        print('⚠️ Firebase sign out error: $e');
      }
    }
    
    // Don't clear 'currentParent' from SharedPreferences - we need it for child login!
    // The parent data and children data should persist for child login to work
    print('✅ Logged out - parent data preserved for child login');
    
    // Clear the in-memory session data
    _isParentLoggedIn = false; // Clear login flag
    _currentParent = null;
    _children = [];
    _tasks = [];
    _activityLogs = [];
    notifyListeners();
  }

  Future<void> addChild(String name, String age, {String? password}) async {
    if (_currentParent == null) return;

    final child = Child(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      name: name,
      age: age,
      parentId: _currentParent!.id,
      dateAdded: DateTime.now(),
      password: password,
      isEnabled: true,
      totalPoints: 0,
    );

    _children.add(child);
    await saveChildren();

    // Save to Firebase
    try {
      await _firebaseChildService.addChild(_currentParent!.id, child);
      print('✅ Child saved to Firebase');
    } catch (e) {
      print('⚠️ Could not save to Firebase: $e');
      // Continue even if Firebase fails - local storage is backup
    }

    await _autoSyncToCloud();
    notifyListeners();
  }

  Future<void> loadChildren() async {
    if (_currentParent == null) return;

    // Try to load from Firebase first
    try {
      final firebaseChildren =
          await _firebaseChildService.getChildren(_currentParent!.id);
      if (firebaseChildren.isNotEmpty) {
        _children = firebaseChildren;
        // Also update local storage as backup
        await saveChildren();
        print('✅ Loaded ${firebaseChildren.length} children from Firebase');
        notifyListeners();
        return;
      }
    } catch (e) {
      print('⚠️ Could not load from Firebase: $e');
    }

    // Fall back to local storage
    final prefs = await SharedPreferences.getInstance();
    final childrenData =
        prefs.getStringList('children_${_currentParent!.id}') ?? [];

    _children =
        childrenData.map((data) => Child.fromJson(json.decode(data))).toList();

    print('✅ Loaded ${_children.length} children from local storage');
    notifyListeners();
  }

  /// Load children for the last logged-in parent (for child login without parent being logged in)
  Future<void> loadChildrenForLastParent() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final parentData = prefs.getString('currentParent');

      print('🔍 DEBUG: Parent data exists: ${parentData != null}');

      if (parentData != null) {
        final parent = Parent.fromJson(json.decode(parentData));
        print('🔍 DEBUG: Parent ID: ${parent.id}, Name: ${parent.name}');

        // Set current parent so syncFromCloud can work
        _currentParent = parent;

        final childrenData = prefs.getStringList('children_${parent.id}') ?? [];
        print('🔍 DEBUG: Children data count: ${childrenData.length}');

        _children = childrenData
            .map((data) => Child.fromJson(json.decode(data)))
            .toList();

        print('🔍 DEBUG: Loaded ${_children.length} children');
        for (var child in _children) {
          print('   - ${child.name}, ${child.age} years');
        }

        notifyListeners();
      } else {
        print('🔍 DEBUG: No parent data found in SharedPreferences');
      }
    } catch (e) {
      print('❌ ERROR in loadChildrenForLastParent: $e');
      _children = [];
      notifyListeners();
    }
  }

  Future<void> saveChildren() async {
    if (_currentParent == null) return;

    final prefs = await SharedPreferences.getInstance();
    final childrenData =
        _children.map((child) => json.encode(child.toJson())).toList();
    await prefs.setStringList('children_${_currentParent!.id}', childrenData);
  }

  Future<void> deleteChild(String childId) async {
    if (_currentParent == null) return;

    _children.removeWhere((child) => child.id == childId);
    // Also delete all tasks for this child
    _tasks.removeWhere((task) => task.childId == childId);
    await saveChildren();
    await saveTasks();

    // Delete from Firebase
    try {
      await _firebaseChildService.deleteChild(_currentParent!.id, childId);
      print('✅ Child deleted from Firebase');
    } catch (e) {
      print('⚠️ Could not delete from Firebase: $e');
    }

    await _autoSyncToCloud();
    notifyListeners();
  }

  // Update child password
  Future<void> updateChildPassword(String childId, String? password) async {
    if (_currentParent == null) return;

    final index = _children.indexWhere((child) => child.id == childId);
    if (index != -1) {
      _children[index] = _children[index].copyWith(password: password);
      await saveChildren();

      // Update in Firebase
      try {
        await _firebaseChildService.updateChild(
            _currentParent!.id, _children[index]);
        print('✅ Child password updated in Firebase');
      } catch (e) {
        print('⚠️ Could not update in Firebase: $e');
      }

      await _autoSyncToCloud();
      notifyListeners();
    }
  }

  // Toggle child enabled status
  Future<void> toggleChildEnabled(String childId, bool isEnabled) async {
    if (_currentParent == null) return;

    final index = _children.indexWhere((child) => child.id == childId);
    if (index != -1) {
      _children[index] = _children[index].copyWith(isEnabled: isEnabled);
      await saveChildren();

      // Update in Firebase
      try {
        await _firebaseChildService.updateChild(
            _currentParent!.id, _children[index]);
        print('✅ Child status updated in Firebase');
      } catch (e) {
        print('⚠️ Could not update in Firebase: $e');
      }

      await _autoSyncToCloud();
      notifyListeners();
    }
  }

  // Task Management
  List<Task> getTasksForChild(String childId) {
    return _tasks.where((task) => task.childId == childId).toList();
  }

  List<Task> getTasksForDay(String childId, String day) {
    return _tasks
        .where((task) => task.childId == childId && task.days.contains(day))
        .toList();
  }

  Future<void> addTask(
    String title,
    String category,
    List<String> childIds,
    List<String> days, {
    String priority = 'medium',
    int points = 10,
  }) async {
    for (var childId in childIds) {
      final task = Task(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        title: title,
        category: category,
        childId: childId,
        days: days,
        createdDate: DateTime.now(),
        priority: priority,
        points: points,
      );
      _tasks.add(task);
      // Log task creation
      final child = _children.firstWhere((c) => c.id == childId,
          orElse: () => Child(
              id: '',
              name: 'Unknown',
              age: '',
              parentId: '',
              dateAdded: DateTime.now()));
      await addActivityLog(
          task.id, task.title, childId, child.name, 'created', 'parent');
    }
    await saveTasks();
    
    // Auto-sync to cloud so other devices get the new task
    await _autoSyncToCloud();
    
    notifyListeners();
  }

  Future<void> updateTask(Task updatedTask, List<String> childIds) async {
    // Remove the old task for all children if the task is being reassigned
    _tasks.removeWhere((task) => task.id == updatedTask.id);
    for (var childId in childIds) {
      final newTask = updatedTask.copyWith(childId: childId);
      _tasks.add(newTask);
      final child = _children.firstWhere((c) => c.id == childId,
          orElse: () => Child(
              id: '',
              name: 'Unknown',
              age: '',
              parentId: '',
              dateAdded: DateTime.now()));
      await addActivityLog(
          newTask.id, newTask.title, childId, child.name, 'updated', 'parent');
    }
    await saveTasks();
    await _autoSyncToCloud();
    notifyListeners();
  }

  Future<void> deleteTask(String taskId) async {
    final task = _tasks.firstWhere((t) => t.id == taskId,
        orElse: () => Task(
            id: '',
            title: 'Unknown',
            category: '',
            childId: '',
            days: [],
            createdDate: DateTime.now()));
    final child = _children.firstWhere((c) => c.id == task.childId,
        orElse: () => Child(
            id: '',
            name: 'Unknown',
            age: '',
            parentId: '',
            dateAdded: DateTime.now()));

    _tasks.removeWhere((task) => task.id == taskId);
    await saveTasks();

    // Log task deletion
    await addActivityLog(
        task.id, task.title, task.childId, child.name, 'deleted', 'parent');
    await _autoSyncToCloud();

    notifyListeners();
  }

  Future<void> toggleTaskCompletion(String taskId, String performedBy,
      {String? specificDay, String? completionDetail}) async {
    final index = _tasks.indexWhere((task) => task.id == taskId);
    if (index != -1) {
      final task = _tasks[index];
      final childId = task.childId;
      if (specificDay != null && task.days.contains(specificDay)) {
        // Toggle completion for specific day
        final newCompletionStatus =
            Map<String, bool>.from(task.completionStatus);
        final newCompletionDetails =
            Map<String, String>.from(task.completionDetails);
        final newCompletionTimestamps =
            Map<String, String>.from(task.completionTimestamps);
        final currentStatus = newCompletionStatus[specificDay] ?? false;
        newCompletionStatus[specificDay] = !currentStatus;

        // Add or remove completion details and timestamps
        if (!currentStatus && completionDetail != null) {
          newCompletionDetails[specificDay] = completionDetail;
          newCompletionTimestamps[specificDay] =
              DateTime.now().toIso8601String();
        } else if (currentStatus) {
          newCompletionDetails.remove(specificDay);
          newCompletionTimestamps.remove(specificDay);
        }

        _tasks[index] = task.copyWith(
          completionStatus: newCompletionStatus,
          completionDetails: newCompletionDetails,
          completionTimestamps: newCompletionTimestamps,
          isCompleted:
              newCompletionStatus.values.every((v) => v), // All days completed
        );

        // Log task status change with day info
        final child = _children.firstWhere((c) => c.id == childId,
            orElse: () => Child(
                id: '',
                name: 'Unknown',
                age: '',
                parentId: '',
                dateAdded: DateTime.now()));
        await addActivityLog(
            task.id,
            '${task.title} ($specificDay)',
            childId,
            child.name,
            !currentStatus ? 'completed' : 'uncompleted',
            performedBy);
      } else {
        // Toggle all days (backward compatibility or for tasks without specific days)
        final newStatus = !task.isCompleted;
        final newCompletionStatus =
            Map<String, bool>.from(task.completionStatus);
        final newCompletionDetails =
            Map<String, String>.from(task.completionDetails);
        final newCompletionTimestamps =
            Map<String, String>.from(task.completionTimestamps);
        for (var day in task.days) {
          newCompletionStatus[day] = newStatus;
          if (newStatus && completionDetail != null) {
            newCompletionDetails[day] = completionDetail;
            newCompletionTimestamps[day] = DateTime.now().toIso8601String();
          } else if (!newStatus) {
            newCompletionDetails.remove(day);
            newCompletionTimestamps.remove(day);
          }
        }

        _tasks[index] = task.copyWith(
          isCompleted: newStatus,
          completionStatus: newCompletionStatus,
          completionDetails: newCompletionDetails,
          completionTimestamps: newCompletionTimestamps,
        );

        // Log task status change
        final child = _children.firstWhere((c) => c.id == childId,
            orElse: () => Child(
                id: '',
                name: 'Unknown',
                age: '',
                parentId: '',
                dateAdded: DateTime.now()));
        await addActivityLog(task.id, task.title, childId, child.name,
            newStatus ? 'completed' : 'uncompleted', performedBy);
      }

      await saveTasks();
      await _autoSyncToCloud();
      notifyListeners();
    }
  }

  Future<void> loadTasks() async {
    if (_currentParent == null) return;

    final prefs = await SharedPreferences.getInstance();
    final tasksData = prefs.getStringList('tasks_${_currentParent!.id}') ?? [];

    _tasks = tasksData.map((data) => Task.fromJson(json.decode(data))).toList();

    notifyListeners();
  }

  Future<void> saveTasks() async {
    if (_currentParent == null) return;

    final prefs = await SharedPreferences.getInstance();
    final tasksData = _tasks.map((task) => json.encode(task.toJson())).toList();
    await prefs.setStringList('tasks_${_currentParent!.id}', tasksData);
  }

  // Activity Log Management
  Future<void> addActivityLog(
    String taskId,
    String taskTitle,
    String childId,
    String childName,
    String action,
    String performedBy,
  ) async {
    final log = ActivityLog(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      taskId: taskId,
      taskTitle: taskTitle,
      childId: childId,
      childName: childName,
      action: action,
      performedBy: performedBy,
      timestamp: DateTime.now(),
    );

    _activityLogs.add(log);
    await saveActivityLogs();
    notifyListeners();
  }

  Future<void> loadActivityLogs() async {
    if (_currentParent == null) return;

    final prefs = await SharedPreferences.getInstance();
    final logsData =
        prefs.getStringList('activity_logs_${_currentParent!.id}') ?? [];

    _activityLogs = logsData
        .map((data) => ActivityLog.fromJson(json.decode(data)))
        .toList();

    // Sort by timestamp (newest first)
    _activityLogs.sort((a, b) => b.timestamp.compareTo(a.timestamp));

    notifyListeners();
  }

  Future<void> saveActivityLogs() async {
    if (_currentParent == null) return;

    final prefs = await SharedPreferences.getInstance();
    final logsData =
        _activityLogs.map((log) => json.encode(log.toJson())).toList();
    await prefs.setStringList('activity_logs_${_currentParent!.id}', logsData);
  }

  List<ActivityLog> getActivityLogsForChild(String childId) {
    return _activityLogs.where((log) => log.childId == childId).toList();
  }

  // Points and Ranking System
  int getTotalPointsForChild(String childId) {
    // Only show current month's points (auto-reset each month)
    final now = DateTime.now();
    return getMonthlyPointsForChild(childId, now.year, now.month);
  }

  int getMonthlyPointsForChild(String childId, int year, int month) {
    final startOfMonth = DateTime(year, month, 1);
    final endOfMonth = DateTime(year, month + 1, 0, 23, 59, 59);

    // Get logs for this child in this month (both completed and uncompleted)
    final relevantLogs = _activityLogs.where((log) =>
        log.childId == childId &&
        (log.action == 'completed' || log.action == 'uncompleted') &&
        log.timestamp.isAfter(startOfMonth) &&
        log.timestamp.isBefore(endOfMonth));

    int totalPoints = 0;
    for (var log in relevantLogs) {
      final task = _tasks.firstWhere(
        (t) => t.id == log.taskId,
        orElse: () => Task(
          id: '',
          title: '',
          category: '',
          childId: '',
          days: [],
          createdDate: DateTime.now(),
          points: 0,
        ),
      );

      // Add points for completed, subtract for uncompleted
      if (log.action == 'completed') {
        totalPoints += task.points;
      } else if (log.action == 'uncompleted') {
        totalPoints -= task.points;
      }
    }

    return totalPoints;
  }

  /// Get daily points breakdown for a child in a specific month
  Map<int, int> getDailyPointsForMonth(String childId, int year, int month) {
    final startOfMonth = DateTime(year, month, 1);
    final endOfMonth = DateTime(year, month + 1, 0);
    final dailyPoints = <int, int>{};

    // Initialize all days with 0 points
    for (int day = 1; day <= endOfMonth.day; day++) {
      dailyPoints[day] = 0;
    }

    // Get all relevant logs for this child in this month
    final relevantLogs = _activityLogs.where((log) =>
        log.childId == childId &&
        (log.action == 'completed' || log.action == 'uncompleted') &&
        log.timestamp.isAfter(startOfMonth.subtract(const Duration(days: 1))) &&
        log.timestamp.isBefore(endOfMonth.add(const Duration(days: 1))));

    // Calculate points for each day
    for (var log in relevantLogs) {
      final day = log.timestamp.day;
      final task = _tasks.firstWhere(
        (t) => t.id == log.taskId,
        orElse: () => Task(
          id: '',
          title: '',
          category: '',
          childId: '',
          days: [],
          createdDate: DateTime.now(),
          points: 0,
        ),
      );

      if (log.action == 'completed') {
        dailyPoints[day] = (dailyPoints[day] ?? 0) + task.points;
      } else if (log.action == 'uncompleted') {
        dailyPoints[day] = (dailyPoints[day] ?? 0) - task.points;
      }
    }

    return dailyPoints;
  }

  List<Map<String, dynamic>> getMonthlyRankings(int year, int month) {
    final rankings = <Map<String, dynamic>>[];

    for (var child in _children) {
      final points = getMonthlyPointsForChild(child.id, year, month);
      final completedTasks =
          _tasks.where((t) => t.childId == child.id && t.isCompleted).length;

      rankings.add({
        'child': child,
        'points': points,
        'completedTasks': completedTasks,
      });
    }

    // Sort by points (descending)
    rankings.sort((a, b) => (b['points'] as int).compareTo(a['points'] as int));

    // Add rank
    for (int i = 0; i < rankings.length; i++) {
      rankings[i]['rank'] = i + 1;
    }

    return rankings;
  }

  Map<String, dynamic> getChildStats(String childId) {
    final totalPoints = getTotalPointsForChild(childId);
    final now = DateTime.now();
    final monthlyPoints =
        getMonthlyPointsForChild(childId, now.year, now.month);
    final totalTasks = _tasks.where((t) => t.childId == childId).length;
    final completedTasks =
        _tasks.where((t) => t.childId == childId && t.isCompleted).length;

    return {
      'totalPoints': totalPoints,
      'monthlyPoints': monthlyPoints,
      'totalTasks': totalTasks,
      'completedTasks': completedTasks,
      'completionRate':
          totalTasks > 0 ? (completedTasks / totalTasks * 100).round() : 0,
    };
  }

  /// Returns a map of day name to list of missed tasks for the last 7 days for a child
  Map<String, List<Task>> getMissedTasksForChildLastWeek(String childId) {
    final now = DateTime.now();
    final lastWeekDays = List.generate(7, (i) {
      final day = now.subtract(Duration(days: i));
      return day;
    });
    Map<String, List<Task>> missedTasksByDay = {};
    for (var date in lastWeekDays) {
      final dayName = _weekdayName(date.weekday);
      final tasksForDay = _tasks
          .where((task) =>
              task.childId == childId &&
              task.days.contains(dayName) &&
              !(task.completionStatus[dayName] ?? false))
          .toList();
      missedTasksByDay[dayName] = tasksForDay;
    }
    return missedTasksByDay;
  }

  String _weekdayName(int weekday) {
    const names = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday'
    ];
    return names[(weekday - 1) % 7];
  }

  /// Reset all points by marking all tasks as incomplete for all children
  Future<void> resetAllPoints() async {
    // Clear all task completion status
    for (int i = 0; i < _tasks.length; i++) {
      _tasks[i] = _tasks[i].copyWith(
        isCompleted: false,
        completionStatus: {},
      );
    }

    // Clear all activity logs
    _activityLogs.clear();

    await saveTasks();
    await saveActivityLogs();
    notifyListeners();
  }

  /// Reset points for a specific child by clearing completion status for their tasks
  Future<void> resetChildPoints(String childId) async {
    // Clear completion status for child's tasks
    for (int i = 0; i < _tasks.length; i++) {
      if (_tasks[i].childId == childId) {
        _tasks[i] = _tasks[i].copyWith(
          isCompleted: false,
          completionStatus: {},
        );
      }
    }

    // Remove all activity logs for this child
    _activityLogs.removeWhere((log) => log.childId == childId);

    await saveTasks();
    await saveActivityLogs();
    await _autoSyncToCloud();
    notifyListeners();
  }

  // Cloud Sync Methods

  /// Manually sync data to cloud
  Future<void> syncToCloud() async {
    if (_currentParent == null) return;

    try {
      await _cloudSync.syncToCloud(
        _currentParent!,
        _children,
        _tasks,
        _activityLogs,
      );
    } catch (e) {
      print('Sync to cloud error: $e');
      rethrow;
    }
  }

  /// Manually sync data from cloud
  Future<void> syncFromCloud() async {
    if (_currentParent == null) {
      print('⚠️ syncFromCloud: No current parent, cannot sync');
      return;
    }

    try {
      print('🔄 Starting syncFromCloud for parent: ${_currentParent!.id}');
      final cloudData = await _cloudSync.syncFromCloud(_currentParent!.id);

      _children = cloudData['children'] as List<Child>;
      _tasks = cloudData['tasks'] as List<Task>;
      _activityLogs = cloudData['activityLogs'] as List<ActivityLog>;

      print('✅ Synced from cloud:');
      print('   Children: ${_children.length}');
      print('   Tasks: ${_tasks.length}');
      if (_tasks.isNotEmpty) {
        print('   First task: ${_tasks.first.title} for child: ${_tasks.first.childId}');
      }
      print('   Activity Logs: ${_activityLogs.length}');

      // Save to local storage
      await saveChildren();
      await saveTasks();
      await saveActivityLogs();

      notifyListeners();
    } catch (e) {
      print('❌ Sync from cloud error: $e');
      rethrow;
    }
  }

  /// Get last sync time
  Future<DateTime?> getLastSyncTime() async {
    return await _cloudSync.getLastSyncTime();
  }

  /// Auto-sync to cloud (silent, doesn't throw errors)
  Future<void> _autoSyncToCloud() async {
    if (_currentParent == null) return;

    await _cloudSync.autoSyncToCloud(
      _currentParent!,
      _children,
      _tasks,
      _activityLogs,
    );
  }
}
