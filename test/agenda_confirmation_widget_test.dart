import 'package:carestacks/features/caregiver/data/agenda/agenda_contract.dart';
import 'package:carestacks/features/caregiver/data/agenda/fake_agenda_services.dart';
import 'package:carestacks/features/caregiver/data/caregiver_models.dart';
import 'package:carestacks/features/caregiver/presentation/caregiver_agenda_page.dart';
import 'package:carestacks/features/caregiver/presentation/hold_to_confirm_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('soltar a los 500 ms cancela y reinicia el progreso', (
    tester,
  ) async {
    var confirms = 0;
    await tester.pumpWidget(_holdButton(() async => confirms++));

    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(HoldToConfirmButton)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await gesture.up();
    await tester.pump();

    expect(confirms, 0);
    final ring = tester.widget<CircularProgressIndicator>(
      find.descendant(
        of: find.byType(HoldToConfirmButton),
        matching: find.byType(CircularProgressIndicator),
      ),
    );
    expect(ring.value, 0);
  });

  testWidgets('mantener presionado un segundo confirma una vez', (
    tester,
  ) async {
    var confirms = 0;
    await tester.pumpWidget(_holdButton(() async => confirms++));

    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(HoldToConfirmButton)),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final ring = tester.widget<CircularProgressIndicator>(
      find.descendant(
        of: find.byType(HoldToConfirmButton),
        matching: find.byType(CircularProgressIndicator),
      ),
    );
    expect(ring.value, 1);
    await gesture.up();
    await tester.pumpAndSettle();

    expect(confirms, 1);
  });

  testWidgets('variante A muestra el botón normal y B el botón sostenido', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(_agendaPage(Variant.a));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Confirmar evento'));
    expect(find.text('Confirmar evento'), findsOneWidget);
    expect(find.byType(HoldToConfirmButton), findsNothing);

    await tester.pumpWidget(_agendaPage(Variant.b));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byType(HoldToConfirmButton));
    expect(find.byType(HoldToConfirmButton), findsOneWidget);
  });

  testWidgets('reintentar con el mismo actionId no duplica la auditoría', (
    tester,
  ) async {
    final repository = FakeAgendaRepository();
    Future<void> confirm() async {
      await repository.confirm('event-test', 'action-test');
    }

    await tester.pumpWidget(_holdButton(confirm));
    for (var attempt = 0; attempt < 2; attempt++) {
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(HoldToConfirmButton)),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await gesture.up();
      await tester.pumpAndSettle();
    }

    expect(repository.auditLog.value, hasLength(1));
    expect(
      repository.auditLog.value.single.action,
      TrackingEvents.medConfirmed,
    );
  });

  testWidgets('expone etiqueta y acción larga para accesibilidad', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(_holdButton(() async {}));

    final node = tester.getSemantics(find.byType(HoldToConfirmButton));
    expect(node.label, 'Mantén presionado para confirmar');
    expect(
      node.getSemanticsData().hasAction(SemanticsAction.longPress),
      isTrue,
    );
    semantics.dispose();
  });
}

Widget _holdButton(Future<void> Function() onConfirm) {
  return MaterialApp(
    home: Scaffold(
      body: Center(child: HoldToConfirmButton(onConfirm: onConfirm)),
    ),
  );
}

Widget _agendaPage(Variant variant) {
  final now = DateTime.now();
  final start = DateTime(now.year, now.month, now.day, 12);
  const patient = LinkedPatient(
    consentId: 'consent-test',
    patientId: 'circle-test',
    patientFullName: 'Paciente de prueba',
    caregiverId: 'caregiver-test',
    caregiverFullName: 'Cuidador de prueba',
    allowedViews: ['AGENDA'],
  );
  final dashboard = CaregiverDashboardData(
    user: const UserProfile(
      id: 'caregiver-test',
      email: 'caregiver@example.test',
      fullName: 'Cuidador de prueba',
      role: 'CAREGIVER',
      active: true,
    ),
    patients: const [patient],
    activePatient: patient,
    invitations: const [],
    notifications: const [],
    events: [
      HealthEvent(
        id: 'event-test',
        patientId: patient.patientId,
        title: 'Evento de prueba',
        description: '',
        type: 'MEDICATION',
        status: 'PENDING',
        startAt: start.toIso8601String(),
        endAt: start.add(const Duration(hours: 1)).toIso8601String(),
      ),
    ],
    documents: const [],
    diaryEntries: const [],
  );

  return MaterialApp(
    home: Scaffold(
      body: CaregiverAgendaPage(
        dashboard: dashboard,
        variantForCircle: (_) async => variant,
        onConfirmEvent: (_) async {},
        onSaveEvent: (_) async {},
        onNotificationsPressed: () {},
        onRefresh: () async {},
      ),
    ),
  );
}
