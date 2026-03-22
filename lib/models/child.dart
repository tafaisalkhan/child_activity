class Child {
  final String id;
  final String name;
  final String age;
  final String parentId;
  final DateTime dateAdded;
  final String? password; // Password for child login
  final bool isEnabled; // Parent can disable child login
  final int totalPoints; // Total points earned by child

  Child({
    required this.id,
    required this.name,
    required this.age,
    required this.parentId,
    required this.dateAdded,
    this.password,
    this.isEnabled = true,
    this.totalPoints = 0,
  });

  Child copyWith({
    String? password,
    bool? isEnabled,
    int? totalPoints,
  }) {
    return Child(
      id: id,
      name: name,
      age: age,
      parentId: parentId,
      dateAdded: dateAdded,
      password: password ?? this.password,
      isEnabled: isEnabled ?? this.isEnabled,
      totalPoints: totalPoints ?? this.totalPoints,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'age': age,
      'parentId': parentId,
      'dateAdded': dateAdded.toIso8601String(),
      'password': password,
      'isEnabled': isEnabled,
      'totalPoints': totalPoints,
    };
  }

  // Alias for Firebase compatibility
  Map<String, dynamic> toMap() => toJson();

  factory Child.fromJson(Map<String, dynamic> json) {
    return Child(
      id: json['id'] as String,
      name: json['name'] as String,
      age: json['age'] as String,
      parentId: json['parentId'] as String,
      dateAdded: DateTime.parse(json['dateAdded'] as String),
      password: json['password'] as String?,
      isEnabled: json['isEnabled'] as bool? ?? true,
      totalPoints: json['totalPoints'] as int? ?? 0,
    );
  }

  // Alias for Firebase compatibility
  factory Child.fromMap(Map<String, dynamic> map) => Child.fromJson(map);
}
