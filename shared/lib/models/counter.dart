/// Definisi loket pelayanan.
class Counter {
  final int number;
  final String name;
  final String officer;
  final String serviceCode;

  const Counter({
    required this.number,
    required this.name,
    required this.officer,
    required this.serviceCode,
  });

  factory Counter.fromJson(Map<String, dynamic> json) => Counter(
        number: json['number'] as int,
        name: json['name'] as String,
        officer: json['officer'] as String,
        serviceCode: json['serviceCode'] as String,
      );

  Map<String, dynamic> toJson() => {
        'number': number,
        'name': name,
        'officer': officer,
        'serviceCode': serviceCode,
      };

  @override
  String toString() => 'Counter($number: $name)';
}
