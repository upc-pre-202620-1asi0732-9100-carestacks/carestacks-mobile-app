import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/theme.dart';

class HoldToConfirmButton extends StatefulWidget {
  const HoldToConfirmButton({
    super.key,
    required this.onConfirm,
    this.enabled = true,
  });

  final Future<void> Function() onConfirm;
  final bool enabled;

  @override
  State<HoldToConfirmButton> createState() => _HoldToConfirmButtonState();
}

class _HoldToConfirmButtonState extends State<HoldToConfirmButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _progress;
  int? _activePointer;
  bool _busy = false;
  bool _completedGesture = false;

  @override
  void initState() {
    super.initState();
    _progress = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    )..addListener(_onProgressChanged);
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  void _onProgressChanged() {
    if (_progress.value >= 1 && _activePointer != null) {
      unawaited(_confirm());
    }
  }

  void _onPointerDown(PointerDownEvent event) {
    if (!widget.enabled || _busy || _activePointer != null) return;
    _activePointer = event.pointer;
    _completedGesture = false;
    _progress.forward(from: 0);
  }

  void _onPointerUp(PointerEvent event) {
    if (event.pointer != _activePointer) return;
    _activePointer = null;
    if (!_completedGesture) _progress.reset();
  }

  void _onPointerCancel(PointerCancelEvent event) {
    _onPointerUp(event);
  }

  void _onSemanticLongPress() {
    unawaited(_confirm());
  }

  Future<void> _confirm() async {
    if (!widget.enabled || _busy || _completedGesture) return;
    _completedGesture = true;
    setState(() => _busy = true);
    try {
      unawaited(HapticFeedback.mediumImpact().catchError((_) {}));
      await widget.onConfirm();
    } catch (_) {
      _completedGesture = false;
      rethrow;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final background = widget.enabled ? AppColors.primary : AppColors.disabled;
    final foreground = widget.enabled
        ? AppColors.surface
        : AppColors.textSecondary;

    return Semantics(
      button: true,
      enabled: widget.enabled && !_busy,
      label: 'Mantén presionado para confirmar',
      onLongPress: widget.enabled && !_busy ? _onSemanticLongPress : null,
      child: ExcludeSemantics(
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: _onPointerDown,
          onPointerUp: _onPointerUp,
          onPointerCancel: _onPointerCancel,
          child: SizedBox(
            width: double.infinity,
            height: 56,
            child: Material(
              color: background,
              borderRadius: BorderRadius.circular(18),
              child: AnimatedBuilder(
                animation: _progress,
                builder: (context, _) {
                  return Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox.square(
                        dimension: 30,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            CircularProgressIndicator(
                              value: _progress.value,
                              strokeWidth: 2.5,
                              backgroundColor: AppColors.primaryDark,
                              valueColor: AlwaysStoppedAnimation(foreground),
                            ),
                            Icon(Icons.check_circle_outline, color: foreground),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Text(
                          'Mantén presionado para confirmar',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.titleMedium.copyWith(
                            color: foreground,
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
