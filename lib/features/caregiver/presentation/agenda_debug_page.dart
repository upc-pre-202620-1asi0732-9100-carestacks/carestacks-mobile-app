import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../core/config/api_config.dart';
import '../../../core/theme/theme.dart';
import '../../../core/utils/date_formatters.dart';
import '../../../core/widgets/widgets.dart';
import '../data/agenda/agenda_contract.dart';

class AgendaDebugPage extends StatelessWidget {
  const AgendaDebugPage({
    super.key,
    required this.auditLog,
    this.onSimulateRemoteConfirmation,
  });

  final ValueListenable<List<AuditRecord>> auditLog;
  final VoidCallback? onSimulateRemoteConfirmation;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.backgroundSoft,
        foregroundColor: AppColors.primaryDark,
        title: Text('Auditoría local', style: AppTextStyles.titleLarge),
      ),
      body: ApiConfig.useFake || onSimulateRemoteConfirmation != null
          ? Column(
              children: [
                if (onSimulateRemoteConfirmation != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                    child: CarePrimaryButton(
                      label: 'Simular otra sesión confirma',
                      icon: Icons.sync,
                      onPressed: onSimulateRemoteConfirmation,
                    ),
                  ),
                Expanded(
                  child: ValueListenableBuilder<List<AuditRecord>>(
                    valueListenable: auditLog,
                    builder: (context, records, _) {
                      if (records.isEmpty) {
                        return const _AuditMessage(
                          message: 'Todavía no hay eventos de auditoría.',
                        );
                      }
                      return ListView.separated(
                        padding: const EdgeInsets.all(AppSpacing.screenPadding),
                        itemCount: records.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 12),
                        itemBuilder: (context, index) {
                          return _AuditTile(record: records[index]);
                        },
                      );
                    },
                  ),
                ),
              ],
            )
          : const _AuditMessage(
              message: 'La auditoría local solo está disponible en modo local.',
            ),
    );
  }
}

class _AuditMessage extends StatelessWidget {
  const _AuditMessage({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.screenPadding),
        child: Text(
          message,
          style: AppTextStyles.bodyLarge.copyWith(
            color: AppColors.textSecondary,
          ),
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}

class _AuditTile extends StatelessWidget {
  const _AuditTile({required this.record});

  final AuditRecord record;

  @override
  Widget build(BuildContext context) {
    final label = _actionLabel(record.action);
    final detail = [
      CareDateFormatters.dateTime(record.timestamp.toIso8601String()),
      'Variante ${record.variant.name}',
      if (record.reasonCode != null) record.reasonCode!,
    ].join(' · ');

    return Semantics(
      label: '$label. $detail',
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: CareCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: AppTextStyles.titleMedium),
              const SizedBox(height: 6),
              Text(
                detail,
                style: AppTextStyles.bodyMedium.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _actionLabel(String action) {
  return switch (action) {
    TrackingEvents.medConfirmed => 'Confirmación registrada',
    TrackingEvents.undoTriggered => 'Deshacer registrado',
    TrackingEvents.medResolvedWithReason => 'Cierre con motivo',
    TrackingEvents.notificationPreferenceChanged => 'Preferencia actualizada',
    TrackingEvents.syncStateObserved => 'Sincronización observada',
    _ => 'Evento registrado',
  };
}
