import 'package:flutter/material.dart';

import '../../theme.dart';

/// Eén bevestigingsknop onder het codepaneel.
class AlarmConfirmAction {
  const AlarmConfirmAction({
    required this.label,
    required this.onPressed,
    this.secondary = false,
  });

  final String label;
  final VoidCallback? onPressed;
  /// Minder nadruk — contextuele acties (force-arm, alarm wissen).
  final bool secondary;
}

/// Codepaneel: neutrale pin-punten en knoppen (geen rood/groen tijdens intoetsen).
class AlarmPinSection extends StatelessWidget {
  const AlarmPinSection({
    super.key,
    required this.pin,
    required this.busy,
    required this.feedback,
    required this.canConfirm,
    required this.onDigit,
    required this.onBackspace,
    required this.actions,
  });

  final String pin;
  final bool busy;
  final String? feedback;
  final bool canConfirm;
  final ValueChanged<String> onDigit;
  final VoidCallback onBackspace;
  final List<AlarmConfirmAction> actions;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 320),
      child: Column(
        children: [
          Container(
            height: 52,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            decoration: BoxDecoration(
              color: LuxeColors.surfaceDim,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: LuxeColors.line),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < pin.length; i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: LuxeColors.ink,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (feedback != null) ...[
            const SizedBox(height: 12),
            Text(
              feedback!,
              style: const TextStyle(
                color: Color(0xFFD64545),
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
              textAlign: TextAlign.center,
            ),
          ],
          const SizedBox(height: 16),
          AlarmNumPad(onDigit: onDigit, onBackspace: onBackspace),
          const SizedBox(height: 16),
          for (var i = 0; i < actions.length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            _ConfirmButton(
              action: actions[i],
              busy: busy,
              canConfirm: canConfirm,
            ),
          ],
        ],
      ),
    );
  }
}

class _ConfirmButton extends StatelessWidget {
  const _ConfirmButton({
    required this.action,
    required this.busy,
    required this.canConfirm,
  });

  final AlarmConfirmAction action;
  final bool busy;
  final bool canConfirm;

  @override
  Widget build(BuildContext context) {
    final enabled = canConfirm && !busy && action.onPressed != null;
    final secondary = action.secondary;
    final accent = secondary ? LuxeColors.inkSoft : LuxeColors.brass;

    return SizedBox(
      width: double.infinity,
      height: secondary ? 48 : 54,
      child: Material(
        color: LuxeColors.surfaceDim,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: enabled ? action.onPressed : null,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: enabled
                    ? (secondary ? LuxeColors.line : LuxeColors.brass)
                    : LuxeColors.line,
                width: enabled && !secondary ? 2 : 1,
              ),
            ),
            alignment: Alignment.center,
            child: busy
                ? SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: accent,
                    ),
                  )
                : Text(
                    action.label,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: secondary ? 14 : 15,
                      fontWeight: FontWeight.w700,
                      color: enabled ? LuxeColors.ink : LuxeColors.inkSoft,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

class AlarmNumPad extends StatelessWidget {
  const AlarmNumPad({
    super.key,
    required this.onDigit,
    required this.onBackspace,
  });

  final ValueChanged<String> onDigit;
  final VoidCallback onBackspace;

  @override
  Widget build(BuildContext context) {
    const rows = [
      ['1', '2', '3'],
      ['4', '5', '6'],
      ['7', '8', '9'],
      ['', '0', '⌫'],
    ];

    return Column(
      children: rows.map((row) {
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            children: row.map((key) {
              final isEmpty = key.isEmpty;
              final isBack = key == '⌫';
              return Expanded(
                child: isEmpty
                    ? const SizedBox()
                    : Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: _PadKey(
                          label: key,
                          isBackspace: isBack,
                          onTap: isBack ? onBackspace : () => onDigit(key),
                        ),
                      ),
              );
            }).toList(),
          ),
        );
      }).toList(),
    );
  }
}

class _PadKey extends StatelessWidget {
  const _PadKey({
    required this.label,
    required this.isBackspace,
    required this.onTap,
  });

  final String label;
  final bool isBackspace;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: LuxeColors.surfaceDim,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          height: 52,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: LuxeColors.line),
          ),
          alignment: Alignment.center,
          child: isBackspace
              ? Icon(Icons.backspace_outlined,
                  size: 20, color: LuxeColors.inkSoft)
              : Text(
                  label,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                    color: LuxeColors.ink,
                  ),
                ),
        ),
      ),
    );
  }
}
