import 'dart:async';

import 'package:flutter/material.dart';

import '../data/database/app_database.dart';
import '../data/repositories/app_settings_repository.dart';
import 'app_scope.dart';
import 'strings.dart';

enum _GateMode {
  none,
  prompt,
  countdown,
}

/// Overlay gating app usage on fixed verification dates (`2027-01-05` and
/// `2027-02-05`) until the user enters the corresponding Instagram Highlights
/// key or completes an escalating skip cooldown & session time limit.
class AccessGateOverlay extends StatefulWidget {
  const AccessGateOverlay({
    super.key,
    required this.child,
    required this.db,
    required this.accessState,
    required this.onHardExpired,
    required this.onAccessStateChanged,
  });

  final Widget child;
  final AppDatabase db;
  final ApkAccessState accessState;
  final VoidCallback onHardExpired;
  final ValueChanged<ApkAccessState> onAccessStateChanged;

  @override
  State<AccessGateOverlay> createState() => _AccessGateOverlayState();
}

class _AccessGateOverlayState extends State<AccessGateOverlay>
    with WidgetsBindingObserver {
  final _keyController = TextEditingController();

  _GateMode _mode = _GateMode.none;
  int _secondsLeft = 0;
  int _skipNoticeSessionMin = 20;
  String? _errorText;
  bool _busy = false;

  Timer? _countdownTimer;
  Timer? _sessionTimer;
  DateTime? _sessionDeadlineUtc;
  int? _sessionCheckpointNumber;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _syncGateWithAccessState();
  }

  @override
  void didUpdateWidget(covariant AccessGateOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.accessState.phase != widget.accessState.phase) {
      _errorText = null;
      if (widget.accessState.activeCheckpointNumber != _sessionCheckpointNumber) {
        _cancelSessionTimer();
        _cancelCountdownTimer();
        _keyController.clear();
      }
      _syncGateWithAccessState();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final deadline = _sessionDeadlineUtc;
      if (deadline != null && !widget.db.settings.clock().toUtc().isBefore(deadline)) {
        _onSessionExpired();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancelCountdownTimer();
    _cancelSessionTimer();
    _keyController.dispose();
    super.dispose();
  }

  void _cancelCountdownTimer() {
    _countdownTimer?.cancel();
    _countdownTimer = null;
  }

  void _cancelSessionTimer() {
    _sessionTimer?.cancel();
    _sessionTimer = null;
    _sessionDeadlineUtc = null;
    _sessionCheckpointNumber = null;
  }

  void _syncGateWithAccessState() {
    final cpNum = widget.accessState.activeCheckpointNumber;
    if (cpNum == null) {
      _cancelCountdownTimer();
      _cancelSessionTimer();
      _mode = _GateMode.none;
      return;
    }
    if (_mode == _GateMode.countdown) return;
    final deadline = _sessionDeadlineUtc;
    if (_sessionTimer != null &&
        _sessionCheckpointNumber == cpNum &&
        deadline != null &&
        widget.db.settings.clock().toUtc().isBefore(deadline)) {
      _mode = _GateMode.none;
      return;
    }
    _mode = _GateMode.prompt;
  }

  Future<void> _submitKey() async {
    final cpNum = widget.accessState.activeCheckpointNumber;
    if (cpNum == null || _busy) return;
    setState(() {
      _busy = true;
      _errorText = null;
    });

    final ok =
        await widget.db.settings.submitCheckpointKey(cpNum, _keyController.text);
    if (!mounted) return;

    if (!ok) {
      setState(() {
        _busy = false;
        _errorText = S.checkpointKeyInvalid;
      });
      return;
    }

    _cancelCountdownTimer();
    _cancelSessionTimer();
    _keyController.clear();
    final updated = await widget.db.settings.evaluateApkAccess();
    if (!mounted) return;

    setState(() {
      _busy = false;
      _mode = _GateMode.none;
    });
    widget.onAccessStateChanged(updated);
    if (updated.phase == ApkAccessPhase.hardExpired) {
      widget.onHardExpired();
      return;
    }
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(S.checkpointUnlockedSuccess)),
    );
  }

  Future<void> _skipCheckpoint() async {
    final cpNum = widget.accessState.activeCheckpointNumber;
    if (cpNum == null || _busy) return;
    setState(() {
      _busy = true;
      _errorText = null;
    });

    final newSkips = await widget.db.settings.recordCheckpointSkip(cpNum);
    final updated = await widget.db.settings.evaluateApkAccess();
    if (!mounted) return;

    widget.onAccessStateChanged(updated);
    if (updated.phase == ApkAccessPhase.hardExpired) {
      setState(() => _busy = false);
      widget.onHardExpired();
      return;
    }

    final blockDur = ApkAccessState.blockDurationForSkipCount(newSkips);
    final sessionDur = ApkAccessState.sessionLimitForSkipCount(newSkips);

    _cancelCountdownTimer();
    _cancelSessionTimer();

    setState(() {
      _busy = false;
      _mode = _GateMode.countdown;
      _secondsLeft = blockDur.inSeconds;
      _skipNoticeSessionMin = sessionDur.inMinutes;
    });

    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_secondsLeft <= 1) {
        timer.cancel();
        _countdownTimer = null;
        _startSessionAllowance(cpNum, sessionDur);
      } else {
        setState(() {
          _secondsLeft -= 1;
        });
      }
    });
  }

  void _startSessionAllowance(int checkpointNumber, Duration sessionDur) {
    _cancelSessionTimer();
    _sessionCheckpointNumber = checkpointNumber;
    _sessionDeadlineUtc = widget.db.settings.clock().toUtc().add(sessionDur);
    _sessionTimer = Timer(sessionDur, _onSessionExpired);
    setState(() {
      _secondsLeft = 0;
      _mode = _GateMode.none;
    });
  }

  Future<void> _onSessionExpired() async {
    _cancelSessionTimer();
    final updated = await widget.db.settings.evaluateApkAccess();
    if (!mounted) return;
    widget.onAccessStateChanged(updated);
    if (updated.phase == ApkAccessPhase.hardExpired) {
      widget.onHardExpired();
      return;
    }
    if (updated.activeCheckpointNumber != null) {
      setState(() {
        _errorText = null;
        _mode = _GateMode.prompt;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    AppScope.languageOf(context);
    return Stack(
      children: [
        widget.child,
        if (_mode == _GateMode.prompt &&
            widget.accessState.activeCheckpointNumber != null)
          _buildPromptOverlay(
            context,
            widget.accessState.activeCheckpointNumber!,
            widget.accessState.skipCount,
          ),
        if (_mode == _GateMode.countdown) _buildCountdownOverlay(context),
      ],
    );
  }

  Widget _buildPromptOverlay(
    BuildContext context,
    int checkpointNumber,
    int currentSkips,
  ) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final nextSkip = currentSkips + 1;
    final nextBlockSec =
        ApkAccessState.blockDurationForSkipCount(nextSkip).inSeconds;
    final nextSessionMin =
        ApkAccessState.sessionLimitForSkipCount(nextSkip).inMinutes;

    return Overlay(
      initialEntries: [
        OverlayEntry(
          builder: (overlayContext) => PopScope(
            canPop: false,
            child: Material(
              color: Colors.black54,
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Card(
                      key: const Key('checkpoint-prompt-dialog'),
                      elevation: 8,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(22, 24, 22, 20),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: cs.primaryContainer,
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    Icons.vpn_key_outlined,
                                    color: cs.primary,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    S.checkpointTitle(checkpointNumber),
                                    style:
                                        theme.textTheme.titleMedium?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            Text(
                              S.checkpointInstructions,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                height: 1.4,
                              ),
                            ),
                            const SizedBox(height: 16),
                            TextField(
                              key: const Key('checkpoint-key-field'),
                              controller: _keyController,
                              textCapitalization: TextCapitalization.characters,
                              enabled: !_busy,
                              onSubmitted: (_) => _submitKey(),
                              decoration: InputDecoration(
                                labelText: S.checkpointKeyLabel,
                                hintText: S.checkpointKeyHint,
                                border: const OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                            if (_errorText != null) ...[
                              const SizedBox(height: 8),
                              Text(
                                _errorText!,
                                key: const Key('checkpoint-key-error'),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: cs.error,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                            const SizedBox(height: 18),
                            FilledButton(
                              key: const Key('checkpoint-confirm-button'),
                              onPressed: _busy ? null : _submitKey,
                              child: Text(S.checkpointConfirm),
                            ),
                            const SizedBox(height: 8),
                            TextButton(
                              key: const Key('checkpoint-skip-button'),
                              onPressed: _busy ? null : _skipCheckpoint,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(S.checkpointSkip),
                                  const SizedBox(height: 2),
                                  Text(
                                    S.checkpointSkipPenaltyHint(
                                      nextBlockSec,
                                      nextSessionMin,
                                    ),
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCountdownOverlay(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return PopScope(
      canPop: false,
      child: Material(
        color: Colors.black54,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Card(
                key: const Key('checkpoint-skip-notice'),
                elevation: 8,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                  side: BorderSide(color: cs.error.withValues(alpha: 0.35)),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 22,
                    vertical: 26,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          color: cs.errorContainer.withValues(alpha: 0.7),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.timer_outlined,
                          size: 30,
                          color: cs.error,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        S.skipNoticeTitle,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        S.skipNoticeBody(_skipNoticeSessionMin),
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          height: 1.45,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: cs.secondaryContainer,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          S.skipNoticeAutoClose(_secondsLeft),
                          key: const Key('checkpoint-countdown-text'),
                          textAlign: TextAlign.center,
                          style: theme.textTheme.labelLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: cs.onSecondaryContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
