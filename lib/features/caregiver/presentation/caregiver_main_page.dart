import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/theme.dart';
import '../../../core/widgets/widgets.dart';
import '../../../core/config/api_config.dart';
import '../data/agenda/agenda_bindings.dart';
import '../data/caregiver_models.dart';
import '../data/agenda/agenda_contract.dart';
import '../data/agenda/fake_agenda_services.dart';
import '../data/caregiver_repository.dart';
import 'agenda_debug_page.dart';
import 'caregiver_agenda_page.dart';
import 'caregiver_diary_page.dart';
import 'caregiver_documents_page.dart';
import 'caregiver_home_page.dart';
import 'caregiver_notifications_page.dart';
import 'caregiver_notification_preferences_page.dart';
import 'caregiver_profile_page.dart';
import '../data/agenda/notification_permission_service.dart';

class CaregiverMainPage extends StatefulWidget {
  const CaregiverMainPage({
    super.key,
    required this.repository,
    required this.bindings,
    required this.onLoggedOut,
  });

  final CaregiverRepository repository;
  final AgendaBindings bindings;
  final VoidCallback onLoggedOut;

  @override
  State<CaregiverMainPage> createState() => _CaregiverMainPageState();
}

class _CaregiverMainPageState extends State<CaregiverMainPage> {
  CareNavDestination _currentDestination = CareNavDestination.home;
  CaregiverDashboardData? _dashboard;
  bool _loading = true;
  String? _error;
  final Map<String, Future<Variant>> _variantFutures = {};
  final Map<String, String> _pendingConfirmationActionIds = {};
  final Map<String, String> _resolveActionIds = {};
  final Set<String> _trackedResolveActionIds = {};
  _PendingUndo? _pendingUndo;
  Timer? _undoTicker;
  Duration _undoRemaining = Duration.zero;
  bool _undoing = false;
  String? _undoError;

  @override
  void initState() {
    super.initState();
    _loadDashboard();
  }

  Future<void> _loadDashboard({bool showSpinner = true}) async {
    if (showSpinner) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    try {
      final dashboard = await widget.repository.loadDashboard();
      if (!mounted) return;
      setState(() {
        _dashboard = dashboard;
        _error = null;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _error = error.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'No se pudo sincronizar la vista del cuidador.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _selectPatient(String patientId) async {
    await widget.repository.selectPatient(patientId);
    await _loadDashboard(showSpinner: false);
  }

  Future<void> _acceptInvitation(String invitationId) async {
    await widget.repository.acceptInvitation(invitationId);
    await _loadDashboard(showSpinner: false);
    _showMessage('Invitación aceptada. El paciente ya está disponible.');
  }

  Future<void> _rejectInvitation(String invitationId) async {
    await widget.repository.rejectInvitation(invitationId);
    await _loadDashboard(showSpinner: false);
    _showMessage('Invitación rechazada.');
  }

  Future<void> _confirmEvent(String eventId) async {
    final actionId = _pendingConfirmationActionIds.putIfAbsent(
      eventId,
      widget.bindings.tracking.newActionId,
    );
    try {
      final result = await widget.bindings.agenda.confirm(eventId, actionId);
      _pendingConfirmationActionIds.remove(eventId);
      _startUndoWindow(result);
      unawaited(
        widget.bindings.tracking
            .emit(TrackingEvents.medConfirmed, {
              'source': 'agenda',
              'actionId': result.actionId,
            })
            .then<void>((_) {}, onError: (Object _) {}),
      );
      await _loadDashboard(showSpinner: false);
      _showMessage('Evento confirmado.');
    } on ApiException catch (error) {
      _showMessage(error.message);
    } catch (_) {
      _showMessage('No se pudo confirmar el evento. Inténtalo nuevamente.');
    }
  }

  Future<void> _resolveEvent(String eventId, ResolveReason reason) async {
    final attemptKey = '$eventId:${reason.code}';
    final actionId = _resolveActionIds.putIfAbsent(
      attemptKey,
      widget.bindings.tracking.newActionId,
    );
    final result = await widget.bindings.agenda.resolveWithReason(
      eventId,
      reason,
      actionId,
    );
    _resolveActionIds.remove(attemptKey);
    if (_trackedResolveActionIds.add(actionId)) {
      unawaited(
        widget.bindings.tracking
            .emit(TrackingEvents.medResolvedWithReason, {
              'source': 'agenda',
              'actionId': actionId,
              'reasonCode': result.reason.code,
            })
            .then<void>((_) {}, onError: (Object _) {}),
      );
    }
    await _loadDashboard(showSpinner: false);
    _showMessage('Evento resuelto.');
  }

  void _startUndoWindow(ConfirmResult confirmation) {
    _undoTicker?.cancel();
    final remaining = confirmation.undoDeadline.difference(
      confirmation.confirmedAt,
    );
    final pending = _PendingUndo(
      confirmation: confirmation,
      actionId: widget.bindings.tracking.newActionId(),
      window: remaining.isNegative ? Duration.zero : remaining,
    );
    setState(() {
      _pendingUndo = pending;
      _undoRemaining = pending.window;
      _undoError = null;
    });
    _undoTicker = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (!mounted || !identical(_pendingUndo, pending)) return;
      final next = pending.remaining;
      if (next != _undoRemaining) setState(() => _undoRemaining = next);
    });
  }

  Future<void> _undoConfirmation() async {
    final pending = _pendingUndo;
    if (pending == null || _undoing) return;
    setState(() {
      _undoing = true;
      _undoError = null;
    });
    try {
      if (!pending.trackingEmitted) {
        pending.trackingEmitted = true;
        unawaited(
          widget.bindings.tracking
              .emit(TrackingEvents.undoTriggered, {
                'source': 'agenda',
                'actionId': pending.actionId,
                'originalActionId': pending.confirmation.actionId,
              })
              .then<void>((_) {}, onError: (Object _) {}),
        );
      }
      final result = await widget.bindings.agenda.undo(
        pending.confirmation.actionId,
        pending.actionId,
      );
      _undoTicker?.cancel();
      setState(() {
        _pendingUndo = null;
        _undoRemaining = Duration.zero;
        _undoing = false;
      });
      await _loadDashboard(showSpinner: false);
      _showMessage(
        'Confirmación deshecha a las ${_formatTime(result.undoneAt)}.',
      );
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _undoing = false;
        _undoError = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _undoing = false;
        _undoError = 'No se pudo conectar. Inténtalo nuevamente.';
      });
    }
  }

  String _formatTime(DateTime value) {
    final local = value.toLocal();
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  Future<Variant> _variantForCircle(String circleId) {
    final variantCircleId = ApiConfig.useFake
        ? widget.bindings.tracking.circleId
        : circleId;
    return _variantFutures.putIfAbsent(
      variantCircleId,
      () => widget.bindings.agenda.variantFor(variantCircleId),
    );
  }

  Future<void> _saveAgendaEvent(HealthEventDraft draft) async {
    final patient = _dashboard?.activePatient;
    if (patient == null) {
      throw const ApiException('Selecciona un paciente antes de guardar.');
    }

    await widget.repository.saveAgendaEvent(patient: patient, draft: draft);
    await _loadDashboard(showSpinner: false);
    _showMessage(draft.id == null ? 'Evento creado.' : 'Evento actualizado.');
  }

  Future<void> _saveDiaryEntry(DiaryEntryDraft draft) async {
    final patient = _dashboard?.activePatient;
    if (patient == null) {
      throw const ApiException('Selecciona un paciente antes de guardar.');
    }

    await widget.repository.saveDiaryEntry(patient: patient, draft: draft);
    await _loadDashboard(showSpinner: false);
    _showMessage(draft.id == null ? 'Nota creada.' : 'Nota actualizada.');
  }

  Future<void> _addDocumentItem(DocumentItemDraft draft) async {
    final dashboard = _dashboard;
    final patient = dashboard?.activePatient;
    if (dashboard == null || patient == null) {
      throw const ApiException('Selecciona un paciente antes de guardar.');
    }

    await widget.repository.addDocumentItem(
      patient: patient,
      documents: dashboard.documents,
      draft: draft,
    );
    await _loadDashboard(showSpinner: false);
    _showMessage('Documento agregado.');
  }

  Future<void> _markNotificationAsRead(String notificationId) async {
    await widget.repository.markNotificationAsRead(notificationId);
    await _loadDashboard(showSpinner: false);
  }

  Future<void> _logout() async {
    await widget.repository.session.clear();
    widget.onLoggedOut();
  }

  void _openAudit() {
    final auditLog = widget.bindings.auditLog;
    if (!ApiConfig.useFake || auditLog == null) return;
    final syncChannel = widget.bindings.sync;
    String? pendingEventId;
    for (final event in _dashboard?.events ?? const <HealthEvent>[]) {
      if (event.status == 'PENDING') {
        pendingEventId = event.id;
        break;
      }
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AgendaDebugPage(
          auditLog: auditLog,
          onSimulateRemoteConfirmation:
              syncChannel is FakeSyncChannel && pendingEventId != null
              ? () => syncChannel.simulateRemoteConfirmation(pendingEventId!)
              : null,
        ),
      ),
    );
  }

  void _observeSyncState(SyncObservation observation) {
    unawaited(
      widget.bindings.tracking
          .emit(TrackingEvents.syncStateObserved, {
            'state': observation.state.name,
          })
          .then<void>((_) {}, onError: (Object _) {}),
    );
  }

  void _openNotifications() {
    final dashboard = _dashboard;
    if (dashboard == null) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CaregiverNotificationsPage(
          dashboard: dashboard,
          onAcceptInvitation: _acceptInvitation,
          onRejectInvitation: _rejectInvitation,
          onMarkAsRead: _markNotificationAsRead,
        ),
      ),
    );
  }

  void _openNotificationPreferences() {
    final dashboard = _dashboard;
    if (dashboard == null) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CaregiverNotificationPreferencesPage(
          repository: widget.bindings.notificationPrefs,
          participantId: dashboard.user.id,
          tracking: widget.bindings.tracking,
          permissionService: const NotificationPermissionService(),
        ),
      ),
    );
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    _undoTicker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dashboard = _dashboard;
    return Scaffold(
      backgroundColor: AppColors.background,
      body: _loading && dashboard == null
          ? const Center(child: CircularProgressIndicator())
          : dashboard == null
          ? _ErrorState(
              error: _error,
              onRetry: _loadDashboard,
              onLogout: _logout,
            )
          : IndexedStack(
              index: _currentDestination.index,
              children: [
                CaregiverHomePage(
                  dashboard: dashboard,
                  errorMessage: _error,
                  onNavigate: (destination) =>
                      setState(() => _currentDestination = destination),
                  onRefresh: () => _loadDashboard(showSpinner: false),
                  onAcceptInvitation: _acceptInvitation,
                  onRejectInvitation: _rejectInvitation,
                  onNotificationsPressed: _openNotifications,
                ),
                CaregiverAgendaPage(
                  dashboard: dashboard,
                  syncChannel: widget.bindings.sync,
                  onSyncObservation: _observeSyncState,
                  variantForCircle: _variantForCircle,
                  onConfirmEvent: _confirmEvent,
                  onResolveEvent: _resolveEvent,
                  onSaveEvent: _saveAgendaEvent,
                  onNotificationsPressed: _openNotifications,
                  onRefresh: () => _loadDashboard(showSpinner: false),
                ),
                CaregiverDocumentsPage(
                  dashboard: dashboard,
                  onAddDocument: _addDocumentItem,
                  onNotificationsPressed: _openNotifications,
                  onRefresh: () => _loadDashboard(showSpinner: false),
                ),
                CaregiverDiaryPage(
                  dashboard: dashboard,
                  onSaveEntry: _saveDiaryEntry,
                  onNotificationsPressed: _openNotifications,
                  onRefresh: () => _loadDashboard(showSpinner: false),
                ),
                CaregiverProfilePage(
                  dashboard: dashboard,
                  onPatientSelected: _selectPatient,
                  onLogout: _logout,
                  onNotificationsPressed: _openNotifications,
                  onNotificationPreferencesPressed:
                      _openNotificationPreferences,
                  onOpenAudit: ApiConfig.useFake ? _openAudit : null,
                ),
              ],
            ),
      bottomNavigationBar: dashboard == null
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_pendingUndo != null)
                  _UndoBanner(
                    secondsRemaining:
                        (_undoRemaining.inMilliseconds + 999) ~/ 1000,
                    error: _undoError,
                    busy: _undoing,
                    onUndo: _undoConfirmation,
                  ),
                CareBottomNavBar(
                  currentDestination: _currentDestination,
                  onDestinationSelected: (destination) {
                    setState(() => _currentDestination = destination);
                  },
                ),
              ],
            ),
    );
  }
}

class _PendingUndo {
  _PendingUndo({
    required this.confirmation,
    required this.actionId,
    required this.window,
  }) : _elapsed = Stopwatch()..start();

  final ConfirmResult confirmation;
  final String actionId;
  final Duration window;
  final Stopwatch _elapsed;
  bool trackingEmitted = false;

  Duration get remaining {
    final value = window - _elapsed.elapsed;
    return value.isNegative ? Duration.zero : value;
  }
}

class _UndoBanner extends StatelessWidget {
  const _UndoBanner({
    required this.secondsRemaining,
    required this.error,
    required this.busy,
    required this.onUndo,
  });

  final int secondsRemaining;
  final String? error;
  final bool busy;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.primaryLight,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  label: error ?? 'Confirmación registrada. Puedes deshacerla.',
                  child: Text(
                    error ??
                        'Confirmación registrada. Deshacer disponible: $secondsRemaining s',
                    style: AppTextStyles.bodyMedium.copyWith(
                      color: error == null
                          ? AppColors.textPrimary
                          : AppColors.redDark,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Semantics(
                button: true,
                label:
                    'Deshacer confirmación, $secondsRemaining segundos restantes',
                child: TextButton(
                  onPressed: busy ? null : onUndo,
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  child: busy
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Deshacer'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({
    required this.error,
    required this.onRetry,
    required this.onLogout,
  });

  final String? error;
  final VoidCallback onRetry;
  final VoidCallback onLogout;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.screenPadding),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CareIconBubble(
              icon: Icons.wifi_off,
              size: 64,
              iconSize: 30,
              backgroundColor: AppColors.redLight,
              iconColor: AppColors.redDark,
            ),
            const SizedBox(height: 18),
            Text(
              'No pudimos cargar tus datos',
              style: AppTextStyles.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              error ?? 'Revisá tu conexión o vuelve a iniciar sesión.',
              style: AppTextStyles.bodyLarge.copyWith(
                color: AppColors.textSecondary,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 22),
            CarePrimaryButton(
              label: 'Reintentar',
              onPressed: onRetry,
              icon: Icons.refresh,
            ),
            TextButton(onPressed: onLogout, child: const Text('Cerrar sesión')),
          ],
        ),
      ),
    );
  }
}
