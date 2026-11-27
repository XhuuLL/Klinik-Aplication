import 'enums.dart';

/// Tiket antrean pasien.
class Ticket {
  final String id;
  final String serviceCode;
  final int number;
  final PatientCategory category;
  final String? patientName;
  TicketStatus status;
  final DateTime createdAt;
  DateTime? calledAt;
  DateTime? completedAt;
  int? counterNumber;

  Ticket({
    required this.id,
    required this.serviceCode,
    required this.number,
    required this.category,
    this.patientName,
    this.status = TicketStatus.waiting,
    required this.createdAt,
    this.calledAt,
    this.completedAt,
    this.counterNumber,
  });

  /// Nomor tampilan, mis. "A-014".
  String get displayNumber {
    return '$serviceCode-${number.toString().padLeft(3, '0')}';
  }

  factory Ticket.fromJson(Map<String, dynamic> json) => Ticket(
        id: json['id'] as String,
        serviceCode: json['serviceCode'] as String,
        number: json['number'] as int,
        category: PatientCategory.values.byName(json['category'] as String),
        patientName: json['patientName'] as String?,
        status: TicketStatus.values.byName(json['status'] as String),
        createdAt: DateTime.parse(json['createdAt'] as String),
        calledAt: json['calledAt'] != null
            ? DateTime.parse(json['calledAt'] as String)
            : null,
        completedAt: json['completedAt'] != null
            ? DateTime.parse(json['completedAt'] as String)
            : null,
        counterNumber: json['counterNumber'] as int?,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'serviceCode': serviceCode,
        'number': number,
        'category': category.name,
        'patientName': patientName,
        'status': status.name,
        'createdAt': createdAt.toIso8601String(),
        'calledAt': calledAt?.toIso8601String(),
        'completedAt': completedAt?.toIso8601String(),
        'counterNumber': counterNumber,
      };

  /// Versi tanpa nama pasien untuk monitor/kiosk/tiket publik.
  Map<String, dynamic> toPublicJson() {
    final json = toJson();
    json.remove('patientName');
    return json;
  }

  @override
  String toString() => 'Ticket($displayNumber, $status)';
}
