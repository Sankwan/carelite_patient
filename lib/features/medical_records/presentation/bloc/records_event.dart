import 'package:equatable/equatable.dart';

import '../../domain/consultation.dart';
import '../../domain/facility_option.dart';

sealed class RecordsEvent extends Equatable {
  const RecordsEvent();

  @override
  List<Object?> get props => [];
}

final class RecordsStarted extends RecordsEvent {
  const RecordsStarted();
}

final class RecordsRefreshed extends RecordsEvent {
  const RecordsRefreshed();
}

/// The patient picked where a test or prescription goes.
final class RecordFacilityChosen extends RecordsEvent {
  const RecordFacilityChosen({
    required this.kind,
    required this.orderId,
    required this.facilityId,
    this.wider = false,
    this.acceptPartial = false,
  });

  final OrderKind kind;
  final String orderId;
  final String facilityId;
  final bool wider;
  final bool acceptPartial;

  @override
  List<Object?> get props => [kind, orderId, facilityId, wider, acceptPartial];
}

/// Loads one consultation's artefacts. Fired when the patient opens a
/// record, never for the list — see [MedicalRecord] for why.
final class RecordOpened extends RecordsEvent {
  const RecordOpened(this.consultation);

  final Consultation consultation;

  @override
  List<Object?> get props => [consultation];
}
