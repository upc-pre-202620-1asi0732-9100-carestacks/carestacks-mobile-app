import 'package:flutter/foundation.dart';

/// Contrato propuesto del experimento de agenda. Las rutas no están
/// confirmadas por backend: viven aquí para poder cambiarlas en un solo lugar.
abstract final class AgendaApi {
  static String confirm(String eventId) => '/api/agenda/$eventId/confirm';

  static String undo(String originalActionId) =>
      '/api/agenda/$originalActionId/undo';

  static String resolve(String eventId) => '/api/agenda/$eventId/resolve';

  /// Propuesta: el servidor asigna la variante A/B por círculo.
  static String variant(String circleId) =>
      '/api/agenda/circles/$circleId/variant';

  static const String syncState = '/api/sync/state';

  static String notificationPrefs(String participantId) =>
      '/api/notifications/preferences/$participantId';

  static const String trackingEvents = '/api/tracking/events';
}

abstract final class AgendaExperiment {
  static const String id = 'agenda-med-confirm-ab';
  static const String appVersion = '0.1.0';
  static const String platform = 'mobile';
  static const Duration undoWindow = Duration(seconds: 10);
}

abstract final class TrackingEvents {
  static const String medConfirmed = 'MED_CONFIRMED';
  static const String undoTriggered = 'UNDO_TRIGGERED';
  static const String medResolvedWithReason = 'MED_RESOLVED_WITH_REASON';
  static const String notificationPreferenceChanged =
      'NOTIFICATION_PREFERENCE_CHANGED';
  static const String syncStateObserved = 'SYNC_STATE_OBSERVED';
}

enum Variant {
  a,
  b;

  static Variant parse(String raw) {
    return switch (raw) {
      'a' => Variant.a,
      'b' => Variant.b,
      _ => throw FormatException('Variante no reconocida'),
    };
  }
}

enum ResolveReason {
  patientRefused('PATIENT_REFUSED'),
  unavailable('UNAVAILABLE'),
  otherCaregiverDid('OTHER_CAREGIVER_DID'),
  medicationUnavailable('MEDICATION_UNAVAILABLE'),
  other('OTHER');

  const ResolveReason(this.code);

  final String code;

  static ResolveReason parse(String raw) {
    for (final reason in ResolveReason.values) {
      if (reason.code == raw) return reason;
    }
    throw FormatException('Motivo de cierre no reconocido');
  }
}

class ConfirmResult {
  const ConfirmResult({
    required this.eventId,
    required this.actionId,
    required this.confirmedAt,
    required this.undoDeadline,
    required this.variant,
  });

  final String eventId;
  final String actionId;

  /// Hora del servidor, no del dispositivo del cuidador.
  final DateTime confirmedAt;
  final DateTime undoDeadline;
  final Variant variant;

  factory ConfirmResult.fromJson(Map<String, dynamic> json) {
    return ConfirmResult(
      eventId: json['eventId']?.toString() ?? '',
      actionId: json['actionId']?.toString() ?? '',
      confirmedAt: _parseUtc(json['confirmedAt']),
      undoDeadline: _parseUtc(json['undoDeadline']),
      variant: Variant.parse(json['variant']?.toString() ?? ''),
    );
  }
}

class UndoResult {
  const UndoResult({
    required this.eventId,
    required this.actionId,
    required this.undoneAt,
  });

  final String eventId;
  final String actionId;
  final DateTime undoneAt;

  factory UndoResult.fromJson(Map<String, dynamic> json) {
    return UndoResult(
      eventId: json['eventId']?.toString() ?? '',
      actionId: json['actionId']?.toString() ?? '',
      undoneAt: _parseUtc(json['undoneAt']),
    );
  }
}

class ResolveResult {
  const ResolveResult({
    required this.eventId,
    required this.actionId,
    required this.reason,
    required this.resolvedAt,
  });

  final String eventId;
  final String actionId;
  final ResolveReason reason;
  final DateTime resolvedAt;

  factory ResolveResult.fromJson(Map<String, dynamic> json) {
    return ResolveResult(
      eventId: json['eventId']?.toString() ?? '',
      actionId: json['actionId']?.toString() ?? '',
      reason: ResolveReason.parse(json['reason']?.toString() ?? ''),
      resolvedAt: _parseUtc(json['resolvedAt']),
    );
  }
}

class AuditRecord {
  const AuditRecord({
    required this.action,
    required this.eventId,
    required this.actionId,
    required this.circleId,
    required this.participantId,
    required this.variant,
    required this.timestamp,
    this.reasonCode,
  });

  final String action;
  final String eventId;
  final String actionId;
  final String circleId;
  final String participantId;
  final Variant variant;
  final DateTime timestamp;
  final String? reasonCode;
}

abstract class AgendaRepository {
  Future<ConfirmResult> confirm(String eventId, String actionId);

  Future<UndoResult> undo(String originalActionId, String actionId);

  Future<ResolveResult> resolveWithReason(
    String eventId,
    ResolveReason reason,
    String actionId,
  );

  /// La variante la asigna el servidor para ese círculo.
  Future<Variant> variantFor(String circleId);

  ValueListenable<List<AuditRecord>>? get auditLog;
}

enum SyncState { online, offline, syncing }

class AgendaEvent {
  const AgendaEvent({
    required this.eventId,
    required this.status,
    required this.changedAt,
  });

  final String eventId;
  final String status;
  final DateTime changedAt;
}

class SyncObservation {
  const SyncObservation({required this.state, required this.observedAt});

  final SyncState state;
  final DateTime observedAt;

  factory SyncObservation.fromJson(
    Map<String, dynamic> json,
    DateTime observedAt,
  ) {
    final raw = json['state']?.toString() ?? '';
    final state = SyncState.values.where((item) => item.name == raw);
    if (state.isEmpty) {
      throw FormatException('Estado de sincronización no reconocido');
    }
    return SyncObservation(state: state.first, observedAt: observedAt.toUtc());
  }
}

abstract class SyncChannel {
  Future<SyncObservation> current();

  Stream<SyncObservation> watch();

  Stream<AgendaEvent> get agendaEvents;
}

class NotificationPrefs {
  const NotificationPrefs({required this.medicationRemindersEnabled});

  final bool medicationRemindersEnabled;

  factory NotificationPrefs.fromJson(Map<String, dynamic> json) {
    return NotificationPrefs(
      medicationRemindersEnabled: json['medicationRemindersEnabled'] == true,
    );
  }

  Map<String, Object?> toJson() {
    return {'medicationRemindersEnabled': medicationRemindersEnabled};
  }
}

abstract class NotificationPrefsRepository {
  Future<NotificationPrefs> read(String participantId);

  Future<NotificationPrefs> update(
    String participantId,
    NotificationPrefs prefs,
  );
}

class TrackingEvent {
  const TrackingEvent({
    required this.eventName,
    required this.experimentId,
    required this.variantGroup,
    required this.circleId,
    required this.participantId,
    required this.eventId,
    required this.timestamp,
    required this.appVersion,
    required this.platform,
    required this.data,
  });

  final String eventName;
  final String experimentId;
  final String variantGroup;
  final String circleId;
  final String participantId;
  final String eventId;
  final DateTime timestamp;
  final String appVersion;
  final String platform;
  final Map<String, Object?> data;

  Map<String, Object?> toJson() {
    return {
      ...data,
      'eventName': eventName,
      'experimentId': experimentId,
      'variantGroup': variantGroup,
      'circleId': circleId,
      'participantId': participantId,
      'eventId': eventId,
      'timestamp': timestamp.toUtc().toIso8601String(),
      'appVersion': appVersion,
      'platform': platform,
    };
  }
}

abstract class TrackingSink {
  Future<void> write(TrackingEvent event);
}

DateTime _parseUtc(Object? raw) {
  final parsed = DateTime.tryParse(raw?.toString() ?? '');
  if (parsed == null) {
    throw FormatException('Fecha del servidor no reconocida');
  }
  return parsed.toUtc();
}
