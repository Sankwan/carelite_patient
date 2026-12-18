import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:carelite_app/core/network/failure.dart';
import 'package:carelite_app/core/utils/result.dart';
import 'package:carelite_app/features/medical_records/data/records_repository.dart';
import 'package:carelite_app/features/medical_records/domain/consultation.dart';
import 'package:carelite_app/features/medical_records/domain/facility_option.dart';
import 'package:carelite_app/features/medical_records/domain/investigation.dart';
import 'package:carelite_app/features/medical_records/domain/medical_record.dart';
import 'package:carelite_app/features/medical_records/domain/prescription.dart';
import 'package:carelite_app/features/medical_records/presentation/bloc/records_bloc.dart';
import 'package:carelite_app/features/medical_records/presentation/bloc/records_event.dart';
import 'package:carelite_app/features/medical_records/presentation/bloc/records_state.dart';
import 'package:carelite_app/features/medical_records/presentation/pages/record_detail_page.dart';
import 'package:carelite_app/features/medical_records/presentation/widgets/choose_pharmacy_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockRepository extends Mock implements RecordsRepository {}

class _MockBloc extends MockBloc<RecordsEvent, RecordDetailState> implements RecordDetailBloc {}

const _consultation = Consultation(
  id: '4',
  appointmentId: '5',
  status: ConsultationStatus.open,
  clinicianUsername: 'dr_adjei',
);

void main() {
  group('options', () {
    Map<String, dynamic> lab(int id, {bool onboarded = true, bool available = true, String test = 'Full Blood Count'}) =>
        {
          'id': id,
          'name': 'Lab $id',
          'is_onboarded': onboarded,
          'services': [
            {'name': test, 'is_available': available, 'price': null},
          ],
        };

    test('only labs that offer the exact test today', () {
      final options = FacilityOption.forTest(
        [lab(1), lab(2, onboarded: false), lab(3, available: false), lab(4, test: 'Urinalysis')],
        'full blood count',
      );
      expect(options.map((o) => o.id), ['1']);
      expect(options.single.priceLabel, isNull);
    });

  });

  group('choosing a pharmacy', () {
    Map<String, dynamic> row(int id, {List<String> missing = const []}) => {
          'id': id,
          'name': 'Pharmacy $id',
          'distance_km': 1.25,
          'open_now': true,
          'missing_items': missing,
        };

    Future<PharmacyChoice?> Function() open(WidgetTester tester, List<bool> asked, Map<String, dynamic> near,
        [Map<String, dynamic>? far]) {
      PharmacyChoice? choice;
      return () async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => choice = await ChoosePharmacySheet.show(context, load: ({bool wider = false}) async {
                asked.add(wider);
                return Result.ok(PharmacyOptions.fromDjangoJson(wider ? far! : near));
              }),
              child: const Text('open'),
            ),
          ),
        ));
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        return choice;
      };
    }

    testWidgets('keeps the server’s recommendation first and hides the rest until asked', (tester) async {
      await open(tester, [], {'recommended': row(5), 'reason': 'Next in turn.', 'others': [row(4)]})();
      expect(find.text('Pharmacy 5'), findsOneWidget);
      expect(find.text('Next in turn.'), findsOneWidget);
      expect(find.text('Pharmacy 4'), findsNothing);
      await tester.tap(find.text('See 1 more'));
      await tester.pumpAndSettle();
      expect(find.text('Pharmacy 4'), findsOneWidget);
    });

    testWidgets('"Not now" sends nothing; only confirming does', (tester) async {
      await open(tester, [], {'recommended': row(5), 'reason': '', 'others': <dynamic>[]})();
      await tester.tap(find.text('Pharmacy 5'));
      await tester.pumpAndSettle();
      expect(find.textContaining('your allergies'), findsOneWidget);
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(find.text('Choose a pharmacy'), findsOneWidget, reason: 'still choosing');
      await tester.tap(find.text('Pharmacy 5'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send'));
      await tester.pumpAndSettle();
      expect(find.text('Choose a pharmacy'), findsNothing);
    });

    testWidgets('looking further away and part-supply are both the patient’s call', (tester) async {
      final asked = <bool>[];
      await open(
        tester,
        asked,
        {'recommended': null, 'others': <dynamic>[], 'partial': <dynamic>[], 'radius_km': 25.0},
        {
          'recommended': null,
          'others': <dynamic>[],
          'partial': [row(6, missing: ['Amoxicillin 500mg'])],
          'radius_km': 25.0,
        },
      )();
      expect(find.textContaining('within 25 km'), findsOneWidget);
      expect(asked, [false]);
      await tester.tap(find.text('Look further away'));
      await tester.pumpAndSettle();
      expect(asked, [false, true]);
      await tester.tap(find.text('Pharmacy 6'));
      await tester.pumpAndSettle();
      expect(find.textContaining('They can’t supply: Amoxicillin 500mg'), findsOneWidget);
      expect(find.text('Send for part of it'), findsOneWidget);
    });
  });

  group('RecordDetailBloc', () {
    late _MockRepository repository;

    setUp(() {
      repository = _MockRepository();
      when(() => repository.fetchRecord(_consultation))
          .thenAnswer((_) async => const Result.ok(MedicalRecord(consultation: _consultation)));
    });

    test('reloads when something changes elsewhere', () async {
      final changes = StreamController<void>.broadcast();
      final bloc =
          RecordDetailBloc(recordsRepository: repository, consultation: _consultation, changes: changes.stream);
      changes.add(null);
      await bloc.stream.firstWhere((s) => s.record != null);
      await bloc.close();
      expect(changes.hasListener, isFalse);
      verify(() => repository.fetchRecord(_consultation)).called(1);
    });

    test('a refused choice is explained, over a fresh record', () async {
      when(() => repository.chooseFacility(kind: OrderKind.test, orderId: '9', facilityId: '1'))
          .thenAnswer((_) async => const Result.err(ValidationFailure('Already accepted')));
      final bloc = RecordDetailBloc(recordsRepository: repository, consultation: _consultation)
        ..add(const RecordFacilityChosen(kind: OrderKind.test, orderId: '9', facilityId: '1'));
      final state = await bloc.stream.firstWhere((s) => s.failure != null);
      expect(state.failure!.message, 'Already accepted');
      expect(state.record, isNotNull);
      await bloc.close();
    });
  });

  testWidgets('shows codes, unsupplied items, and that the clinician still has the result', (tester) async {
    final bloc = _MockBloc();
    when(() => bloc.state).thenReturn(RecordDetailState(
      consultation: _consultation,
      status: RecordDetailStatus.ready,
      record: MedicalRecord(
        consultation: _consultation,
        investigations: [
          Investigation.fromDjangoJson(const {
            'id': 1,
            'test_name': 'Full Blood Count',
            'status': 'RESULT_UPLOADED',
            'release_status': 'PENDING_REVIEW',
            'result': null,
            'assigned_facility': {'id': 1, 'name': 'Circle Diagnostics'},
          }),
          Investigation.fromDjangoJson(const {
            'id': 2,
            'test_name': 'Malaria RDT',
            'status': 'ACCEPTED',
            'visit_code': 'K7M2QP',
            'assigned_facility': {'id': 1, 'name': 'Circle Diagnostics'},
          }),
        ],
        prescriptions: [
          Prescription.fromDjangoJson(const {
            'id': 3,
            'status': 'READY',
            'collection_code': 'R5T4W2',
            'assigned_pharmacy': {'id': 4, 'name': 'Circle Pharmacy'},
            'items': [
              {'drug_name': 'Amoxicillin 500mg', 'in_stock': false},
            ],
          }),
          Prescription.fromDjangoJson(const {'id': 4, 'status': 'ISSUED', 'items': <dynamic>[]}),
        ],
      ),
    ));
    tester.view.physicalSize = const Size(1080, 4200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: BlocProvider<RecordDetailBloc>.value(value: bloc, child: const RecordDetailView()),
    ));
    await tester.pump();

    expect(find.textContaining('Your result is with'), findsOneWidget);
    expect(find.text('Result ready'), findsNothing);
    expect(find.text('K7M2QP'), findsOneWidget);
    expect(find.text('R5T4W2'), findsOneWidget);
    expect(find.textContaining('can’t supply this'), findsOneWidget);
    expect(find.widgetWithText(ElevatedButton, 'Choose a pharmacy'), findsOneWidget);
  });
}
