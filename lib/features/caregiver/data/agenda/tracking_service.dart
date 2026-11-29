import 'dart:math';

import 'agenda_contract.dart';

class TrackingService {
  TrackingService({
    required this.sink,
    required this.experimentId,
    required this.readVariantGroup,
    required this.circleId,
    required this.participantId,
    required this.appVersion,
    DateTime Function()? clock,
    String Function()? newEventId,
    Random? random,
  }) : _clock = clock ?? DateTime.now,
       _newEventId = newEventId ?? (() => _uuid(random ?? Random.secure()));

  final TrackingSink sink;
  final String experimentId;
  final Future<String> Function() readVariantGroup;
  final String circleId;
  final String participantId;
  final String appVersion;
  final DateTime Function() _clock;
  final String Function() _newEventId;

  String newActionId() => _newEventId();

  Future<TrackingEvent> emit(
    String eventName, [
    Map<String, Object?> data = const {},
  ]) async {
    _rejectSensitive(data);
    final variantGroup = await readVariantGroup();
    if (variantGroup != Variant.a.name && variantGroup != Variant.b.name) {
      throw ArgumentError('La variante debe venir del servidor.');
    }
    final event = TrackingEvent(
      eventName: eventName,
      experimentId: experimentId,
      variantGroup: variantGroup,
      circleId: circleId,
      participantId: participantId,
      eventId: _newEventId(),
      timestamp: _clock().toUtc(),
      appVersion: appVersion,
      platform: AgendaExperiment.platform,
      data: Map<String, Object?>.unmodifiable(data),
    );
    await sink.write(event);
    return event;
  }

  void _rejectSensitive(Map<String, Object?> data) {
    for (final key in data.keys) {
      if (_forbidden.contains(key.toLowerCase())) {
        throw ArgumentError(
          'El seguimiento no puede incluir nombres, diagnósticos ni texto de medicación.',
        );
      }
    }
  }

  static const Set<String> _forbidden = {
    'name',
    'fullname',
    'patientname',
    'caregivername',
    'diagnosis',
    'diagnostic',
    'medication',
    'medicationname',
    'title',
    'description',
    'notes',
    'note',
    'email',
    'phone',
  };
}

String _uuid(Random random) {
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}
