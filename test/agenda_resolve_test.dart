import 'dart:convert';

import 'package:carestacks/core/network/api_exception.dart';
import 'package:carestacks/features/caregiver/data/agenda/agenda_contract.dart';
import 'package:carestacks/features/caregiver/data/agenda/agenda_http.dart';
import 'package:carestacks/features/caregiver/data/agenda/fake_agenda_services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test(
    'repetir el mismo cierre devuelve el resultado sin duplicar auditoría',
    () async {
      final repository = FakeAgendaRepository();
      final first = await repository.resolveWithReason(
        'event-test',
        ResolveReason.unavailable,
        'resolve-action',
      );
      final retry = await repository.resolveWithReason(
        'event-test',
        ResolveReason.unavailable,
        'resolve-action',
      );

      expect(retry, same(first));
      expect(repository.auditLog.value, hasLength(1));
      expect(
        repository.auditLog.value.single.action,
        TrackingEvents.medResolvedWithReason,
      );
      expect(
        repository.auditLog.value.where(
          (record) => record.action == TrackingEvents.medConfirmed,
        ),
        isEmpty,
      );
      await expectLater(
        repository.resolveWithReason(
          'event-test',
          ResolveReason.other,
          'resolve-action',
        ),
        throwsA(isA<ApiException>()),
      );
    },
  );

  for (final (status, message) in [
    (401, 'Sesión expirada'),
    (403, 'Acceso revocado'),
  ]) {
    test('propaga $status al resolver con motivo', () async {
      http.Request? capturedRequest;
      final client = MockClient((request) async {
        capturedRequest = request;
        return http.Response(
          jsonEncode({'detail': message}),
          status,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });
      addTearDown(client.close);
      final repository = HttpAgendaRepository(
        AgendaHttp(
          client: client,
          baseUrl: 'https://careconnect.test',
          readToken: () => 'token-test',
        ),
      );

      await expectLater(
        repository.resolveWithReason(
          'event-test',
          ResolveReason.medicationUnavailable,
          'resolve-action',
        ),
        throwsA(
          isA<ApiException>()
              .having((error) => error.statusCode, 'status', status)
              .having((error) => error.message, 'message', message),
        ),
      );
      expect(capturedRequest?.method, 'POST');
      expect(capturedRequest?.url.path, '/api/agenda/event-test/resolve');
      expect(jsonDecode(capturedRequest!.body), {
        'actionId': 'resolve-action',
        'reason': 'MEDICATION_UNAVAILABLE',
      });
    });
  }
}
