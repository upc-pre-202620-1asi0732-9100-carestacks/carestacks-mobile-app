import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/theme.dart';
import '../../../core/widgets/widgets.dart';
import '../data/agenda/agenda_contract.dart';
import '../data/agenda/notification_permission_service.dart';
import '../data/agenda/tracking_service.dart';

class CaregiverNotificationPreferencesPage extends StatefulWidget {
  const CaregiverNotificationPreferencesPage({
    super.key,
    required this.repository,
    required this.participantId,
    required this.tracking,
    required this.permissionService,
  });

  final NotificationPrefsRepository repository;
  final String participantId;
  final TrackingService tracking;
  final NotificationPermissionService permissionService;

  @override
  State<CaregiverNotificationPreferencesPage> createState() =>
      _CaregiverNotificationPreferencesPageState();
}

class _CaregiverNotificationPreferencesPageState
    extends State<CaregiverNotificationPreferencesPage>
    with WidgetsBindingObserver {
  NotificationPrefs? _preferences;
  NotificationPermissionState? _permissionState;
  bool _loading = true;
  bool _savingPreference = false;
  bool _requestingPermission = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _reload(showSpinner: true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_reload(showSpinner: false));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _reload({required bool showSpinner}) async {
    if (showSpinner && mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    final previousPermission = _permissionState;
    try {
      final preferences = await widget.repository.read(widget.participantId);
      final permissionState = await widget.permissionService.status();
      if (!mounted) return;
      setState(() {
        _preferences = preferences;
        _permissionState = permissionState;
        _loading = false;
        _error = null;
      });
      if (previousPermission != null && previousPermission != permissionState) {
        _emitPreferenceChanged('permiso_dispositivo');
      }
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'No se pudieron cargar las preferencias.';
      });
    }
  }

  Future<void> _updatePreference(bool enabled) async {
    final current = _preferences;
    if (current == null || _savingPreference) return;
    setState(() {
      _savingPreference = true;
      _error = null;
    });
    try {
      final updated = await widget.repository.update(
        widget.participantId,
        NotificationPrefs(medicationRemindersEnabled: enabled),
      );
      if (!mounted) return;
      setState(() => _preferences = updated);
      _emitPreferenceChanged('preferencia_app');
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'No se pudo guardar la preferencia.');
      }
    } finally {
      if (mounted) setState(() => _savingPreference = false);
    }
  }

  Future<void> _requestPermission() async {
    if (_requestingPermission) return;
    setState(() {
      _requestingPermission = true;
      _error = null;
    });
    final previousPermission = _permissionState;
    final permissionState = await widget.permissionService.request();
    if (!mounted) return;
    setState(() {
      _permissionState = permissionState;
      _requestingPermission = false;
    });
    if (previousPermission != permissionState) {
      _emitPreferenceChanged('permiso_dispositivo');
    }
  }

  void _emitPreferenceChanged(String source) {
    final preferences = _preferences;
    if (preferences == null) return;
    unawaited(
      widget.tracking
          .emit(TrackingEvents.notificationPreferenceChanged, {
            'actionId': widget.tracking.newActionId(),
            'source': source,
            'remindersEnabled': preferences.medicationRemindersEnabled,
            'permissionState':
                (_permissionState ?? NotificationPermissionState.unknown).name,
          })
          .then<void>((_) {}, onError: (Object _) {}),
    );
  }

  @override
  Widget build(BuildContext context) {
    final preferences = _preferences;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.backgroundSoft,
        foregroundColor: AppColors.primaryDark,
        title: Text(
          'Preferencias de notificación',
          style: AppTextStyles.titleLarge,
        ),
      ),
      body: _loading && preferences == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(AppSpacing.screenPadding),
              children: [
                if (_error != null) ...[
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      _error!,
                      style: AppTextStyles.bodyMedium.copyWith(
                        color: AppColors.redDark,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                if (preferences != null)
                  CareCard(
                    padding: const EdgeInsets.all(8),
                    child: SwitchListTile(
                      value: preferences.medicationRemindersEnabled,
                      onChanged: _savingPreference ? null : _updatePreference,
                      title: Text(
                        'Recordatorios de medicamentos',
                        style: AppTextStyles.titleMedium,
                      ),
                      subtitle: const Text(
                        'Preferencia guardada para tu cuenta.',
                      ),
                    ),
                  ),
                const SizedBox(height: 18),
                CareCard(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Permiso del dispositivo',
                        style: AppTextStyles.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      Semantics(
                        liveRegion: true,
                        label:
                            'Estado del permiso de notificaciones: ${_permissionLabel(_permissionState)}',
                        child: Text(
                          _permissionLabel(_permissionState),
                          style: AppTextStyles.bodyLarge.copyWith(
                            color:
                                _permissionState ==
                                    NotificationPermissionState.active
                                ? AppColors.greenDark
                                : AppColors.textSecondary,
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      CarePrimaryButton(
                        label: _requestingPermission
                            ? 'Consultando permiso...'
                            : 'Solicitar permiso del dispositivo',
                        icon: Icons.notifications_active_outlined,
                        enabled: !_requestingPermission,
                        onPressed: _requestPermission,
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

String _permissionLabel(NotificationPermissionState? state) => switch (state) {
  NotificationPermissionState.active => 'Activo',
  NotificationPermissionState.disabled => 'Desactivado',
  NotificationPermissionState.unknown || null => 'Desconocido',
};
