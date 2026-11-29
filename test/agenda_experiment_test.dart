import 'package:carestacks/core/network/api_exception.dart';
import 'package:carestacks/features/caregiver/data/agenda/agenda_contract.dart';
import 'package:carestacks/features/caregiver/data/agenda/fake_agenda_services.dart';
import 'package:carestacks/features/caregiver/data/agenda/tracking_service.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('FakeAgendaRepository', () {
    test(
      'repite el resultado y no duplica auditoría para el mismo actionId',
      () {
        fakeAsync((async) {
          final start = DateTime.utc(2026, 1, 1);
          final repository = FakeAgendaRepository(
            clock: () => start.add(async.elapsed),
          );
          ConfirmResult? first;
          ConfirmResult? retry;

          repository
              .confirm('event-1', 'action-1')
              .then((value) => first = value);
          async.flushMicrotasks();
          repository
              .confirm('event-1', 'action-1')
              .then((value) => retry = value);
          async.flushMicrotasks();

          expect(first, isNotNull);
          expect(retry, same(first));
          expect(repository.auditLog.value, hasLength(1));
        });
      },
    );

    test('permite deshacer a los 9 segundos y conserva la confirmación', () {
      fakeAsync((async) {
        final start = DateTime.utc(2026, 1, 1);
        final repository = FakeAgendaRepository(
          clock: () => start.add(async.elapsed),
        );
        ConfirmResult? confirmation;
        UndoResult? first;
        UndoResult? retry;
        repository
            .confirm('event-1', 'confirm-1')
            .then((value) => confirmation = value);
        async.flushMicrotasks();
        expect(confirmation, isNotNull);
        final confirmed = confirmation!;
        async.elapse(const Duration(seconds: 9));

        repository
            .undo(confirmed.actionId, 'undo-1')
            .then((value) => first = value);
        async.flushMicrotasks();
        repository
            .undo(confirmed.actionId, 'undo-1')
            .then((value) => retry = value);
        async.flushMicrotasks();

        expect(first, isNotNull);
        expect(retry, same(first));
        expect(repository.auditLog.value, hasLength(2));
        expect(
          repository.auditLog.value.first.action,
          TrackingEvents.medConfirmed,
        );
        expect(
          repository.auditLog.value.last.action,
          TrackingEvents.undoTriggered,
        );
      });
    });

    test('rechaza deshacer a los 11 segundos del servidor', () {
      fakeAsync((async) {
        final start = DateTime.utc(2026, 1, 1);
        final repository = FakeAgendaRepository(
          clock: () => start.add(async.elapsed),
        );
        repository.confirm('event-1', 'confirm-1');
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 11));

        Object? error;
        repository
            .undo('confirm-1', 'undo-1')
            .then<void>(
              (_) {},
              onError: (Object value) {
                error = value;
              },
            );
        async.flushMicrotasks();

        expect(error, isA<ApiException>());
        expect(repository.auditLog.value, hasLength(1));
        expect(
          repository.auditLog.value.single.action,
          TrackingEvents.medConfirmed,
        );
      });
    });
  });

  test('cada evento de tracking incluye las propiedades comunes', () async {
    final sink = FakeTrackingSink();
    var id = 0;
    final service = TrackingService(
      sink: sink,
      experimentId: 'experiment-test',
      readVariantGroup: () async => Variant.b.name,
      circleId: 'circle-pseudo',
      participantId: 'participant-pseudo',
      appVersion: '0.1.0',
      clock: () => DateTime.utc(2026, 1, 1),
      newEventId: () => 'event-${++id}',
    );
    const names = [
      TrackingEvents.medConfirmed,
      TrackingEvents.undoTriggered,
      TrackingEvents.medResolvedWithReason,
      TrackingEvents.notificationPreferenceChanged,
      TrackingEvents.syncStateObserved,
    ];

    for (final name in names) {
      await service.emit(name, const {'source': 'test'});
    }

    expect(sink.events, hasLength(names.length));
    for (var index = 0; index < names.length; index++) {
      final event = sink.events[index];
      final json = event.toJson();
      expect(event.eventName, names[index]);
      expect(event.eventId, 'event-${index + 1}');
      expect(event.timestamp.isUtc, isTrue);
      expect(event.experimentId, 'experiment-test');
      expect(event.variantGroup, 'b');
      expect(event.circleId, 'circle-pseudo');
      expect(event.participantId, 'participant-pseudo');
      expect(event.appVersion, '0.1.0');
      expect(event.platform, 'mobile');
      expect(json['platform'], 'mobile');
    }
  });
}
