import 'package:flutter/foundation.dart';

import '../../../../core/config/api_config.dart';
import '../../../auth/data/session_manager.dart';
import 'agenda_contract.dart';
import 'agenda_http.dart';
import 'fake_agenda_services.dart';
import 'tracking_service.dart';

class AgendaBindings {
  const AgendaBindings({
    required this.agenda,
    required this.sync,
    required this.notificationPrefs,
    required this.tracking,
    required this.auditLog,
  });

  final AgendaRepository agenda;
  final SyncChannel sync;
  final NotificationPrefsRepository notificationPrefs;
  final TrackingService tracking;
  final ValueListenable<List<AuditRecord>>? auditLog;

  factory AgendaBindings.create(SessionManager session) {
    if (ApiConfig.useFake) {
      return _fake();
    }
    return _http(session);
  }

  static AgendaBindings _fake() {
    final agenda = FakeAgendaRepository();
    return AgendaBindings(
      agenda: agenda,
      sync: FakeSyncChannel(clock: agenda.now),
      notificationPrefs: FakeNotificationPrefsRepository(),
      tracking: TrackingService(
        sink: FakeTrackingSink(),
        experimentId: AgendaExperiment.id,
        readVariantGroup: () async {
          return (await agenda.variantFor(agenda.circleId)).name;
        },
        circleId: agenda.circleId,
        participantId: agenda.participantId,
        appVersion: AgendaExperiment.appVersion,
        clock: agenda.now,
      ),
      auditLog: agenda.auditLog,
    );
  }

  static AgendaBindings _http(SessionManager session) {
    final http = AgendaHttp(readToken: () => session.token);
    final agenda = HttpAgendaRepository(http);
    final circleId = session.activePatientId ?? 'circle-unknown';
    final participantId = session.userId ?? 'participant-unknown';
    return AgendaBindings(
      agenda: agenda,
      sync: HttpSyncChannel(http),
      notificationPrefs: HttpNotificationPrefsRepository(http),
      tracking: TrackingService(
        sink: HttpTrackingSink(http),
        experimentId: AgendaExperiment.id,
        readVariantGroup: () async => (await agenda.variantFor(circleId)).name,
        circleId: circleId,
        participantId: participantId,
        appVersion: AgendaExperiment.appVersion,
      ),
      auditLog: null,
    );
  }
}
