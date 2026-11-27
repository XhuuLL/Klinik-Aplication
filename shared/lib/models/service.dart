/// Definisi layanan klinik (Poli).
class Service {
  final String code;
  final String name;
  final String description;

  const Service({
    required this.code,
    required this.name,
    this.description = '',
  });

  factory Service.fromJson(Map<String, dynamic> json) => Service(
        code: json['code'] as String,
        name: json['name'] as String,
        description: (json['description'] as String?) ?? '',
      );

  Map<String, dynamic> toJson() => {
        'code': code,
        'name': name,
        if (description.isNotEmpty) 'description': description,
      };

  @override
  String toString() => 'Service($code: $name)';
}
