import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../../core/network/api_exception.dart';
import 'agenda_contract.dart';

/// Servidor en memoria. Su reloj no es el del dispositivo: confirma, vence
/// la ventana de deshacer y escribe la auditoría con esa hora.
class FakeAgendaRepository implements AgendaRepository {
  FakeAgendaRepository({
    DateTime Function()? clock,
    this.circleId = 'circle-local',
    this.participantId = 'participant-local',
  }) : _clock = clock ?? _ownClock();

  final String circleId;
  final String participantId;
  final DateTime Function() _clock;
  final Map<String, Variant> _variants = {};
  final Map<String, _StoredAction> _actions = {};
  final Map<String, ConfirmResult> _openConfirmations = {};
  final ValueNotifier<List<AuditRecord>> _auditLog = ValueNotifier(const []);

  DateTime now() => _clock().toUtc();

  @override
  ValueListenable<List<AuditRecord>> get auditLog => _auditLog;

  @override
  Future<Variant> variantFor(String circleId) async {
    return _variants.putIfAbsent(circleId, () => _assign(circleId));
  }

  @override
  Future<ConfirmResult> confirm(String eventId, String actionId) async {
    final stored = _actions[actionId];
    if (stored != null) {
      final previous = stored.confirm;
      if (previous == null || previous.eventId != eventId) {
        throw const ApiException('El identificador de acción ya fue usado.');
      }
      return previous;
    }
    if (_openConfirmations.containsKey(eventId)) {
      throw const ApiException('El evento ya está confirmado.');
    }

    final confirmedAt = now();
    final result = ConfirmResult(
      eventId: eventId,
      actionId: actionId,
      confirmedAt: confirmedAt,
      undoDeadline: confirmedAt.add(AgendaExperiment.undoWindow),
      variant: await variantFor(circleId),
    );
    _actions[actionId] = _StoredAction.confirm(result);
    _openConfirmations[eventId] = result;
    _append(
      AuditRecord(
        action: TrackingEvents.medConfirmed,
        eventId: eventId,
        actionId: actionId,
        circleId: circleId,
        participantId: participantId,
        variant: result.variant,
        timestamp: confirmedAt,
      ),
    );
    return result;
  }

  @override
  Future<UndoResult> undo(String originalActionId, String actionId) async {
    final original = _actions[originalActionId]?.confirm;
    if (original == null) {
      throw const ApiException(
        'No se encontr\u00f3 la confirmaci\u00f3n original.',
      );
    }
    final eventId = original.eventId;
    final stored = _actions[actionId];
    if (stored != null) {
      final previous = stored.undo;
      if (previous == null || previous.eventId != eventId) {
        throw const ApiException('El identificador de acción ya fue usado.');
      }
      return previous;
    }

    final confirmation = _openConfirmations[eventId];
    if (confirmation == null || confirmation.actionId != originalActionId) {
      throw const ApiException(
        'No hay una confirmación vigente para deshacer.',
      );
    }
    final undoneAt = now();
    if (!undoneAt.isBefore(confirmation.undoDeadline)) {
      throw const ApiException(
        'La ventana de 10 segundos para deshacer ya cerró.',
      );
    }

    final result = UndoResult(
      eventId: eventId,
      actionId: actionId,
      undoneAt: undoneAt,
    );
    _actions[actionId] = _StoredAction.undo(result);
    _openConfirmations.remove(eventId);
    _append(
      AuditRecord(
        action: TrackingEvents.undoTriggered,
        eventId: eventId,
        actionId: actionId,
        circleId: circleId,
        participantId: participantId,
        variant: confirmation.variant,
        timestamp: undoneAt,
      ),
    );
    return result;
  }

  @override
  Future<ResolveResult> resolveWithReason(
    String eventId,
    ResolveReason reason,
    String actionId,
  ) async {
    final stored = _actions[actionId];
    if (stored != null) {
      final previous = stored.resolve;
      if (previous == null ||
          previous.eventId != eventId ||
          previous.reason != reason) {
        throw const ApiException('El identificador de acción ya fue usado.');
      }
      return previous;
    }
    if (_actions.values.any((action) => action.resolve?.eventId == eventId)) {
      throw const ApiException('El evento ya fue cerrado.');
    }

    final resolvedAt = now();
    final variant = await variantFor(circleId);
    final result = ResolveResult(
      eventId: eventId,
      actionId: actionId,
      reason: reason,
      resolvedAt: resolvedAt,
    );
    _actions[actionId] = _StoredAction.resolve(result);
    _openConfirmations.remove(eventId);
    _append(
      AuditRecord(
        action: TrackingEvents.medResolvedWithReason,
        eventId: eventId,
        actionId: actionId,
        circleId: circleId,
        participantId: participantId,
        variant: variant,
        timestamp: resolvedAt,
        reasonCode: reason.code,
      ),
    );
    return result;
  }

  void _append(AuditRecord record) {
    _auditLog.value = List<AuditRecord>.unmodifiable([
      ..._auditLog.value,
      record,
    ]);
  }

  static Variant _assign(String circleId) {
    var hash = 2166136261;
    for (final unit in circleId.codeUnits) {
      hash ^= unit;
      hash = (hash * 16777619) & 0x7fffffff;
    }
    return hash.isEven ? Variant.a : Variant.b;
  }

  static DateTime Function() _ownClock() {
    final start = DateTime.now().toUtc();
    final watch = Stopwatch()..start();
    return () => start.add(watch.elapsed);
  }
}

class _StoredAction {
  const _StoredAction.confirm(ConfirmResult this.confirm)
    : undo = null,
      resolve = null;

  const _StoredAction.undo(UndoResult this.undo)
    : confirm = null,
      resolve = null;

  const _StoredAction.resolve(ResolveResult this.resolve)
    : confirm = null,
      undo = null;

  final ConfirmResult? confirm;
  final UndoResult? undo;
  final ResolveResult? resolve;
}

class FakeSyncChannel implements SyncChannel {
  FakeSyncChannel({
    DateTime Function()? clock,
    SyncState initial = SyncState.online,
  }) : _clock = clock ?? DateTime.now,
       _current = SyncObservation(
         state: initial,
         observedAt: (clock ?? DateTime.now)().toUtc(),
       );

  final DateTime Function() _clock;
  final StreamController<SyncObservation> _controller =
      StreamController<SyncObservation>.broadcast();
  final StreamController<AgendaEvent> _agendaEventController =
      StreamController<AgendaEvent>.broadcast();
  SyncObservation _current;

  void publish(SyncState state) {
    _current = SyncObservation(state: state, observedAt: _clock().toUtc());
    _controller.add(_current);
  }

  void publishAgendaEvent(AgendaEvent event) {
    _agendaEventController.add(event);
  }

  void simulateRemoteConfirmation(String eventId) {
    publishAgendaEvent(
      AgendaEvent(
        eventId: eventId,
        status: 'CONFIRMED',
        changedAt: _clock().toUtc(),
      ),
    );
  }

  @override
  Future<SyncObservation> current() async => _current;

  @override
  Stream<SyncObservation> watch() async* {
    yield _current;
    yield* _controller.stream;
  }

  @override
  Stream<AgendaEvent> get agendaEvents => _agendaEventController.stream;
}

class FakeNotificationPrefsRepository implements NotificationPrefsRepository {
  final Map<String, NotificationPrefs> _prefs = {};

  @override
  Future<NotificationPrefs> read(String participantId) async {
    return _prefs.putIfAbsent(
      participantId,
      () => const NotificationPrefs(medicationRemindersEnabled: true),
    );
  }

  @override
  Future<NotificationPrefs> update(
    String participantId,
    NotificationPrefs prefs,
  ) async {
    _prefs[participantId] = prefs;
    return prefs;
  }
}

class FakeTrackingSink implements TrackingSink {
  final List<TrackingEvent> events = [];

  @override
  Future<void> write(TrackingEvent event) async {
    events.add(event);
  }
}
