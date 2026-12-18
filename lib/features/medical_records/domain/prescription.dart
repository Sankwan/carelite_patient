import 'package:equatable/equatable.dart';

import 'care_facility.dart';

/// One drug on a prescription.
class PrescriptionItem extends Equatable {
  const PrescriptionItem({
    required this.drugName,
    this.dosage = '',
    this.frequency = '',
    this.duration = '',
    this.notes = '',
    this.isSupplied = true,
    this.quantity,
  });

  factory PrescriptionItem.fromDjangoJson(Map<String, dynamic> row) {
    return PrescriptionItem(
      drugName: row['drug_name'] as String? ?? 'Medication',
      dosage: row['dosage'] as String? ?? '',
      frequency: row['frequency'] as String? ?? '',
      duration: row['duration'] as String? ?? '',
      notes: row['notes'] as String? ?? '',
      isSupplied: row['in_stock'] as bool? ?? true,
      quantity: row['quantity'] as int?,
    );
  }

  final String drugName;
  final String dosage;
  final String frequency;
  final String duration;
  final String notes;

  /// False once the pharmacy says it can't supply this one.
  final bool isSupplied;
  final int? quantity;

  /// "500mg · twice daily · 5 days", skipping whatever is blank so the line
  /// never reads "· ·".
  String get instructions => [
        dosage,
        frequency,
        duration,
        if (quantity != null) 'Quantity $quantity',
      ]
      .where((p) => p.trim().isNotEmpty)
      .join(' · ');

  @override
  List<Object?> get props => [drugName, dosage, frequency, duration, notes, isSupplied, quantity];
}

/// Where a prescription stands at the pharmacy. A value the app doesn't
/// know reads as [unknown], which offers no action.
enum PrescriptionStatus {
  issued('Choose a pharmacy'),
  received('Sent to the pharmacy'),
  preparing('Being prepared'),
  ready('Ready'),
  outForDelivery('On its way'),
  completed('Received'),
  cancelled('Choose another pharmacy'),
  unknown('');

  const PrescriptionStatus(this.label);

  final String label;

  static PrescriptionStatus from(Object? value) => switch (value) {
        'ISSUED' => issued,
        'RECEIVED' => received,
        'PREPARING' => preparing,
        'READY' => ready,
        'OUT_FOR_DELIVERY' => outForDelivery,
        'COMPLETED' => completed,
        'CANCELLED' => cancelled,
        _ => unknown,
      };
}

/// A signed prescription, optionally routed to a pharmacy.
class Prescription extends Equatable {
  const Prescription({
    required this.id,
    this.prescriberName = '',
    this.items = const [],
    this.pharmacy,
    this.signedAt,
    this.status = PrescriptionStatus.unknown,
    this.collectionCode = '',
    this.cancelReason = '',
  });

  factory Prescription.fromDjangoJson(Map<String, dynamic> row) {
    return Prescription(
      id: '${row['id']}',
      // The one place in this backend where a real human name exists —
      // ClinicianProfile.prescriber_name, captured for the legal record.
      prescriberName: row['prescriber_name'] as String? ?? '',
      items: ((row['items'] as List?) ?? const [])
          .cast<Map<String, dynamic>>()
          .map(PrescriptionItem.fromDjangoJson)
          .toList(growable: false),
      pharmacy: CareFacility.fromDjangoJson(
        row['assigned_pharmacy'] as Map<String, dynamic>?,
      ),
      signedAt: DateTime.tryParse(row['signed_at'] as String? ?? '')?.toLocal(),
      status: PrescriptionStatus.from(row['status']),
      collectionCode: row['collection_code'] as String? ?? '',
      cancelReason: row['cancel_reason'] as String? ?? '',
    );
  }

  final String id;
  final String prescriberName;
  final List<PrescriptionItem> items;

  /// Null until a clinician assigns one — the patient collects from
  /// anywhere until then, so the UI must not imply a pharmacy is waiting.
  final CareFacility? pharmacy;

  final DateTime? signedAt;
  final PrescriptionStatus status;

  /// Read out when collecting. Blank once it's handed over or cancelled.
  final String collectionCode;
  final String cancelReason;

  bool get canChoosePharmacy =>
      status == PrescriptionStatus.issued ||
      status == PrescriptionStatus.cancelled;

  @override
  List<Object?> get props => [
        id,
        prescriberName,
        items,
        pharmacy,
        signedAt,
        status,
        collectionCode,
        cancelReason,
      ];
}
