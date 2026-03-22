import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/auth_service.dart';
import '../models/child.dart';
import 'child_dashboard_screen.dart';

class ChildLoginScreen extends StatefulWidget {
  const ChildLoginScreen({super.key});

  @override
  State<ChildLoginScreen> createState() => _ChildLoginScreenState();
}

class _ChildLoginScreenState extends State<ChildLoginScreen> {
  Child? _selectedChild;
  bool _isLoaded = false;

  @override
  void initState() {
    super.initState();
    // Schedule loading after the first frame to ensure context is ready
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadChildrenData();
    });
  }

  Future<void> _loadChildrenData() async {
    if (!mounted) return;

    try {
      final authService = Provider.of<AuthService>(context, listen: false);

      print('🔍 DEBUG: Current children count: ${authService.children.length}');

      // Always try to load children for child login
      await authService.loadChildrenForLastParent();

      print(
          '🔍 DEBUG: After load, children count: ${authService.children.length}');

      if (mounted) {
        setState(() {
          _isLoaded = true;
        });
      }
    } catch (e) {
      print('❌ ERROR loading children data: $e');
      if (mounted) {
        setState(() {
          _isLoaded = true;
        });
      }
    }
  }

  Future<void> _handleChildTap(Child child) async {
    // Check if child is disabled
    if (!child.isEnabled) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Login disabled. Please contact your parent.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    // If child has password, show password dialog immediately
    if (child.password != null && child.password!.isNotEmpty) {
      setState(() {
        _selectedChild = child;
      });

      final enteredPassword = await _showPasswordDialog();
      if (enteredPassword == null) {
        // User cancelled - deselect child
        setState(() {
          _selectedChild = null;
        });
        return;
      }

      if (enteredPassword != child.password) {
        if (!mounted) return;
        setState(() {
          _selectedChild = null;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Incorrect password'),
            backgroundColor: Colors.red,
          ),
        );
        return;
      }
    }

    // Login successful - sync tasks from Firebase before navigating
    if (!mounted) return;
    
    // Sync tasks from Firebase for this parent's children
    final authService = Provider.of<AuthService>(context, listen: false);
    if (authService.isCloudSyncAvailable) {
      print('🔄 Syncing tasks from Firebase for child ${child.name}...');
      await authService.syncFromCloud();
      print('✅ Tasks synced for child login');
    }
    
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => ChildDashboardScreen(
          child: child,
        ),
      ),
    );
  }

  Future<String?> _showPasswordDialog() async {
    final passwordController = TextEditingController();
    bool obscurePassword = true;

    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text('Enter Password for ${_selectedChild!.name}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.lock_outline,
                size: 64,
                color: Colors.blue,
              ),
              const SizedBox(height: 16),
              TextField(
                controller: passwordController,
                obscureText: obscurePassword,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: 'Password',
                  hintText: 'Enter your password',
                  prefixIcon: const Icon(Icons.lock),
                  suffixIcon: IconButton(
                    icon: Icon(
                      obscurePassword ? Icons.visibility_off : Icons.visibility,
                    ),
                    onPressed: () {
                      setDialogState(() {
                        obscurePassword = !obscurePassword;
                      });
                    },
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onSubmitted: (value) {
                  Navigator.of(context).pop(value.trim());
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(null),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                Navigator.of(context).pop(passwordController.text.trim());
              },
              child: const Text('Login'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Child Login'),
        centerTitle: true,
      ),
      body: !_isLoaded
          ? const Center(child: CircularProgressIndicator())
          : Consumer<AuthService>(
              builder: (context, authService, child) {
                final children = authService.children;

                if (children.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.child_care,
                            size: 100,
                            color: Colors.grey.shade400,
                          ),
                          const SizedBox(height: 24),
                          Text(
                            'No Children Added',
                            style: TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.bold,
                              color: Colors.grey.shade600,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'Please ask your parent to add you first',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 16,
                              color: Colors.grey.shade500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                return SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Header
                      const Icon(
                        Icons.child_friendly,
                        size: 80,
                        color: Colors.blue,
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'Welcome!',
                        style: TextStyle(
                          fontSize: 32,
                          fontWeight: FontWeight.bold,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Select your profile to continue',
                        style: TextStyle(
                          fontSize: 16,
                          color: Colors.grey.shade600,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 40),

                      // Children List
                      ...children.map((child) {
                        final isSelected = _selectedChild?.id == child.id;
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 16),
                          child: Card(
                            elevation: isSelected ? 8 : 2,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(20),
                              side: isSelected
                                  ? const BorderSide(
                                      color: Colors.blue, width: 3)
                                  : BorderSide.none,
                            ),
                            child: InkWell(
                              onTap: () => _handleChildTap(child),
                              borderRadius: BorderRadius.circular(20),
                              child: Padding(
                                padding: const EdgeInsets.all(20),
                                child: Row(
                                  children: [
                                    CircleAvatar(
                                      radius: 35,
                                      backgroundColor:
                                          Colors.blue.withOpacity(0.2),
                                      child: Text(
                                        child.name[0].toUpperCase(),
                                        style: const TextStyle(
                                          fontSize: 32,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.blue,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 20),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            child.name,
                                            style: const TextStyle(
                                              fontSize: 22,
                                              fontWeight: FontWeight.bold,
                                            ),
                                            overflow: TextOverflow.ellipsis,
                                            maxLines: 1,
                                          ),
                                          Text(
                                            '${child.age} years old',
                                            style: TextStyle(
                                              fontSize: 16,
                                              color: Colors.grey.shade600,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (isSelected)
                                      const Icon(
                                        Icons.check_circle,
                                        color: Colors.blue,
                                        size: 32,
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      }),

                      const SizedBox(height: 16),

                      // Info text
                      Text(
                        'Tap on your profile to login',
                        style: TextStyle(
                          fontSize: 14,
                          color: Colors.grey.shade500,
                          fontStyle: FontStyle.italic,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 8),
                    ],
                  ),
                );
              },
            ),
    );
  }
}
