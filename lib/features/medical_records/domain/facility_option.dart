import 'package:equatable/equatable.dart';
import 'package:intl/intl.dart';

/// What the patient is choosing a place for.
enum OrderKind { test, prescription }

/// A lab, imaging centre or pharmacy the patient can send an order to.
class FacilityOption extends Equatable {
  const FacilityOption({
    required this.id,
    required this.name,
    this.address = '',
    this.operatingHours = '',
    this.note = '',
    this.priceLabel,
    this.missing = const [],
  });

  final String id;
  final String name;
  final String address;
  final String operatingHours;

  /// For a pharmacy: how far, whether it's open, and anything missing.
  final String note;

  /// The lab's own listed price; null when it hasn't set one.
  final String? priceLabel;

  /// Medicines on the prescription this pharmacy doesn't have enough of.
  final List<String> missing;

  /// Labs and imaging centres taking orders that offer [testName] today.
  static List<FacilityOption> forTest(List<Map<String, dynamic>> rows, String testName) {
    final wanted = testName.trim().toLowerCase();
    final options = <FacilityOption>[];
    for (final row in rows) {
      if (row['is_onboarded'] != true) continue;
      for (final service in (row['services'] as List? ?? const []).cast<Map<dynamic, dynamic>>()) {
        if ('${service['name']}'.trim().toLowerCase() != wanted || service['is_available'] == false) continue;
        final price = service['price'];
        options.add(_from(row, priceLabel: price == null ? null : 'GHS $price'));
        break;
      }
    }
    return options;
  }

  /// A pharmacy the server says qualifies. The app never ranks pharmacies.
  factory FacilityOption.fromPharmacyJson(Map<String, dynamic> row, {DateTime? now}) {
    final distance = (row['distance_km'] as num?)?.toDouble();
    final opens = DateTime.tryParse(row['opens_at'] as String? ?? '')?.toLocal();
    final missing = [for (final name in row['missing_items'] as List? ?? const []) '$name'];
    return FacilityOption(
      id: '${row['id']}',
      name: row['name'] as String? ?? '',
      address: row['address'] as String? ?? '',
      missing: missing,
      note: [
        if (distance != null) '${distance.toStringAsFixed(1)} km away',
        if (row['open_now'] == true)
          'Open now'
        else if (row['open_now'] == false && opens != null)
          'Closed. Opens ${DateFormat('EEE h:mm a').format(opens)}',
        if (missing.isNotEmpty) 'Doesn’t have: ${missing.join(', ')}',
      ].join('\n'),
    );
  }

  static FacilityOption _from(Map<String, dynamic> row, {String? priceLabel}) =>
      FacilityOption(
        id: '${row['id']}',
        name: row['name'] as String? ?? '',
        address: row['address'] as String? ?? '',
        operatingHours: row['operating_hours'] as String? ?? '',
        priceLabel: priceLabel,
      );

  @override
  List<Object?> get props => [id, name, address, operatingHours, note, priceLabel, missing];
}

/// The server's answer to "where can this prescription be filled?"
class PharmacyOptions extends Equatable {
  const PharmacyOptions({
    this.recommended,
    this.reason = '',
    this.others = const [],
    this.partial = const [],
    this.radiusKm = 0,
  });

  factory PharmacyOptions.fromDjangoJson(Map<String, dynamic> row) {
    List<FacilityOption> list(Object? rows) => [
          for (final r in rows as List? ?? const [])
            FacilityOption.fromPharmacyJson((r as Map).cast<String, dynamic>()),
        ];
    return PharmacyOptions(
      recommended: list([if (row['recommended'] != null) row['recommended']]).firstOrNull,
      reason: row['reason'] as String? ?? '',
      others: list(row['others']),
      partial: list(row['partial']),
      radiusKm: (row['radius_km'] as num?)?.toDouble() ?? 0,
    );
  }

  final FacilityOption? recommended;

  /// Why it was recommended, in words for the patient.
  final String reason;
  final List<FacilityOption> others;

  /// Only when none has everything: pharmacies that have some of it.
  final List<FacilityOption> partial;
  final double radiusKm;

  @override
  List<Object?> get props => [recommended, reason, others, partial, radiusKm];
}
