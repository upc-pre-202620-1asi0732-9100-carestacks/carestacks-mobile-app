import 'package:carestacks/features/caregiver/data/agenda/agenda_contract.dart';
import 'package:carestacks/features/caregiver/data/agenda/fake_agenda_services.dart';
import 'package:carestacks/features/caregiver/data/agenda/notification_permission_service.dart';
import 'package:carestacks/features/caregiver/data/agenda/tracking_service.dart';
import 'package:carestacks/features/caregiver/data/caregiver_models.dart';
import 'package:carestacks/features/caregiver/presentation/caregiver_agenda_page.dart';
import 'package:carestacks/features/caregiver/presentation/caregiver_notification_preferences_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:permission_handler/permission_handler.dart';

void main() {
  testWidgets('un estado que el SO no puede consultar se muestra desconocido', (
    tester,
  ) async {
    final repository = FakeNotificationPrefsRepository();
    await tester.pumpWidget(
      _screen(
        repository: repository,
        checkStatus: () async => throw PlatformException(code: 'unavailable'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Desconocido'), findsOneWidget);
    expect(find.text('Activo'), findsNothing);
  });

  testWidgets('revalida el permiso al volver a la app y registra el cambio', (
    tester,
  ) async {
    var permission = PermissionStatus.granted;
    final sink = FakeTrackingSink();
    await tester.pumpWidget(
      _screen(
        repository: FakeNotificationPrefsRepository(),
        sink: sink,
        checkStatus: () async => permission,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Activo'), findsOneWidget);

    permission = PermissionStatus.denied;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(find.text('Desactivado'), findsOneWidget);
    expect(sink.events, hasLength(1));
    expect(
      sink.events.single.eventName,
      TrackingEvents.notificationPreferenceChanged,
    );
    expect(sink.events.single.data['permissionState'], 'disabled');
  });

  testWidgets('guarda la preferencia y emite el evento correspondiente', (
    tester,
  ) async {
    final repository = FakeNotificationPrefsRepository();
    final sink = FakeTrackingSink();
    await tester.pumpWidget(
      _screen(
        repository: repository,
        sink: sink,
        checkStatus: () async => PermissionStatus.denied,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();

    expect(
      (await repository.read('participant-test')).medicationRemindersEnabled,
      isFalse,
    );
    expect(sink.events, hasLength(1));
    expect(
      sink.events.single.eventName,
      TrackingEvents.notificationPreferenceChanged,
    );
    expect(sink.events.single.data['remindersEnabled'], isFalse);
    expect(sink.events.single.data['permissionState'], 'disabled');
  });

  testWidgets('actualiza el estado con el resultado de solicitar permiso', (
    tester,
  ) async {
    await tester.pumpWidget(
      _screen(
        repository: FakeNotificationPrefsRepository(),
        checkStatus: () async => PermissionStatus.denied,
        requestPermission: () async => PermissionStatus.granted,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Solicitar permiso del dispositivo'));
    await tester.pumpAndSettle();

    expect(find.text('Activo'), findsOneWidget);
  });

  testWidgets('un permiso revocado no bloquea las acciones de Agenda', (
    tester,
  ) async {
    final permissionService = NotificationPermissionService(
      checkStatus: () async => PermissionStatus.denied,
    );
    expect(
      await permissionService.status(),
      NotificationPermissionState.disabled,
    );
    final today = DateTime.now();
    final start = DateTime(today.year, today.month, today.day, 12);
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

    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CaregiverAgendaPage(
            dashboard: dashboard,
            syncChannel: FakeSyncChannel(),
            onSyncObservation: (_) {},
            variantForCircle: (_) async => Variant.a,
            onConfirmEvent: (_) async {},
            onResolveEvent: (_, _) async {},
            onSaveEvent: (_) async {},
            onNotificationsPressed: () {},
            onRefresh: () async {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Confirmar evento'), findsOneWidget);
  });
}

Widget _screen({
  required FakeNotificationPrefsRepository repository,
  required Future<PermissionStatus> Function() checkStatus,
  Future<PermissionStatus> Function()? requestPermission,
  FakeTrackingSink? sink,
}) {
  final trackingSink = sink ?? FakeTrackingSink();
  final tracking = TrackingService(
    sink: trackingSink,
    experimentId: AgendaExperiment.id,
    readVariantGroup: () async => Variant.a.name,
    circleId: 'circle-pseudo',
    participantId: 'participant-pseudo',
    appVersion: AgendaExperiment.appVersion,
  );
  return MaterialApp(
    home: CaregiverNotificationPreferencesPage(
      repository: repository,
      participantId: 'participant-test',
      tracking: tracking,
      permissionService: NotificationPermissionService(
        checkStatus: checkStatus,
        requestPermission: requestPermission ?? checkStatus,
      ),
    ),
  );
}
