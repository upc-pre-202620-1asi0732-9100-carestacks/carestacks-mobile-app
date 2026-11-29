import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../../../core/config/api_config.dart';
import '../../../../core/network/api_exception.dart';
import 'agenda_contract.dart';

class AgendaHttp {
  AgendaHttp({http.Client? client, String? baseUrl, required this.readToken})
    : _client = client ?? http.Client(),
      _baseUrl = baseUrl ?? ApiConfig.baseUrl;

  final http.Client _client;
  final String _baseUrl;
  final String? Function() readToken;

  Future<Map<String, dynamic>> send({
    required String method,
    required String path,
    Map<String, Object?>? body,
    bool authenticated = true,
  }) async {
    final token = readToken();
    if (authenticated && (token == null || token.isEmpty)) {
      throw const ApiException('Inicia sesión para continuar.');
    }

    late final http.Response response;
    try {
      final uri = Uri.parse('$_baseUrl$path');
      final headers = {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
      };
      final encoded = body == null ? null : jsonEncode(body);
      final request = switch (method) {
        'PATCH' => _client.patch(uri, headers: headers, body: encoded),
        'POST' => _client.post(uri, headers: headers, body: encoded),
        'PUT' => _client.put(uri, headers: headers, body: encoded),
        'GET' => _client.get(uri, headers: headers),
        _ => throw ApiException('Método no soportado'),
      };
      response = await request.timeout(const Duration(seconds: 25));
    } on ApiException {
      rethrow;
    } catch (_) {
      throw const ApiException(
        'No se pudo conectar con CareConnect. Verificá tu conexión.',
      );
    }

    final decoded = response.bodyBytes.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(utf8.decode(response.bodyBytes));
    if (response.statusCode >= 200 && response.statusCode < 300) {
      if (decoded is Map<String, dynamic>) return decoded;
      throw const ApiException('Respuesta inesperada del servidor');
    }

    var message = 'Ocurrió un error al sincronizar con CareConnect';
    if (decoded is Map<String, dynamic>) {
      message =
          decoded['detail']?.toString() ??
          decoded['message']?.toString() ??
          message;
    }
    throw ApiException(message, statusCode: response.statusCode);
  }
}

class HttpAgendaRepository implements AgendaRepository {
  HttpAgendaRepository(this._http);

  final AgendaHttp _http;

  @override
  ValueListenable<List<AuditRecord>>? get auditLog => null;

  @override
  Future<ConfirmResult> confirm(String eventId, String actionId) async {
    final json = await _http.send(
      method: 'PATCH',
      path: AgendaApi.confirm(eventId),
      body: {'actionId': actionId},
    );
    return ConfirmResult.fromJson(json);
  }

  @override
  Future<UndoResult> undo(String originalActionId, String actionId) async {
    final json = await _http.send(
      method: 'POST',
      path: AgendaApi.undo(originalActionId),
      body: {'actionId': actionId},
    );
    return UndoResult.fromJson(json);
  }

  @override
  Future<ResolveResult> resolveWithReason(
    String eventId,
    String actionId,
    ResolveReason reason,
  ) async {
    final json = await _http.send(
      method: 'POST',
      path: AgendaApi.resolve(eventId),
      body: {'actionId': actionId, 'reason': reason.code},
    );
    return ResolveResult.fromJson(json);
  }

  @override
  Future<Variant> variantFor(String circleId) async {
    final json = await _http.send(
      method: 'GET',
      path: AgendaApi.variant(circleId),
    );
    return Variant.parse(json['variant']?.toString() ?? '');
  }
}

class HttpSyncChannel implements SyncChannel {
  HttpSyncChannel(this._http, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final AgendaHttp _http;
  final DateTime Function() _clock;

  @override
  Future<SyncObservation> current() async {
    final json = await _http.send(method: 'GET', path: AgendaApi.syncState);
    return SyncObservation.fromJson(json, _clock());
  }

  @override
  Stream<SyncObservation> watch() async* {
    yield await current();
  }

  @override
  Stream<AgendaEvent> get agendaEvents => const Stream<AgendaEvent>.empty();
}

class HttpNotificationPrefsRepository implements NotificationPrefsRepository {
  HttpNotificationPrefsRepository(this._http);

  final AgendaHttp _http;

  @override
  Future<NotificationPrefs> read(String participantId) async {
    final json = await _http.send(
      method: 'GET',
      path: AgendaApi.notificationPrefs(participantId),
    );
    return NotificationPrefs.fromJson(json);
  }

  @override
  Future<NotificationPrefs> update(
    String participantId,
    NotificationPrefs prefs,
  ) async {
    final json = await _http.send(
      method: 'PUT',
      path: AgendaApi.notificationPrefs(participantId),
      body: prefs.toJson(),
    );
    return NotificationPrefs.fromJson(json);
  }
}

class HttpTrackingSink implements TrackingSink {
  HttpTrackingSink(this._http);

  final AgendaHttp _http;

  @override
  Future<void> write(TrackingEvent event) async {
    await _http.send(
      method: 'POST',
      path: AgendaApi.trackingEvents,
      body: event.toJson(),
    );
  }
}
