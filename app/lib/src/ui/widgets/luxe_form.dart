import 'dart:ui' show ImageFilter;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../theme.dart';
import '../../tr.dart';
import 'confirm_dialog.dart';
import 'glass_card.dart';

/// Compact toggle, same as tijdschema / account (not the Material yellow pill).
class LuxeOnOffSwitch extends StatelessWidget {
  const LuxeOnOffSwitch({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return CupertinoSwitch(
      value: value,
      onChanged: onChanged,
      activeTrackColor: LuxeColors.brass,
    );
  }
}

/// Filled soft box used by Settings and Technische configuratie.
InputDecoration luxeFilledDecoration({
  String? hint,
  String? helper,
  String? error,
  Widget? suffixIcon,
  int helperMaxLines = 2,
}) =>
    InputDecoration(
      hintText: hint,
      helperText: error == null ? helper : null,
      helperMaxLines: helperMaxLines,
      errorText: error,
      errorMaxLines: 2,
      suffixIcon: suffixIcon,
      floatingLabelBehavior: FloatingLabelBehavior.never,
      filled: true,
      fillColor: LuxeColors.surface.withValues(alpha: 0.8),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: LuxeColors.brass, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Colors.redAccent, width: 1),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Colors.redAccent, width: 1.5),
      ),
    );

class LuxeFieldLabel extends StatelessWidget {
  const LuxeFieldLabel(this.label, {super.key, this.tooltip});
  final String label;
  /// Uitleg via het brass-i (zelfde dialoog als bij apparaten).
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final tip = tooltip?.trim();
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Flexible(
            child: Text(
              tr(context, label),
              style: Theme.of(context).textTheme.labelMedium,
            ),
          ),
          if (tip != null && tip.isNotEmpty)
            LuxeInfoIconButton(
              title: label,
              body: tip,
              compact: true,
            ),
        ],
      ),
    );
  }
}

/// Vervaagt en blokkeert [child] zolang [locked]; [reason] blijft leesbaar
/// eronder staan.
class LuxeLockedBlur extends StatelessWidget {
  const LuxeLockedBlur({
    super.key,
    required this.locked,
    required this.reason,
    required this.child,
  });

  final bool locked;
  final String reason;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!locked) return child;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(
          child: IgnorePointer(
            child: Opacity(
              opacity: 0.55,
              child: ImageFiltered(
                imageFilter: ImageFilter.blur(sigmaX: 2.5, sigmaY: 2.5),
                child: child,
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Icon(Icons.lock_outline, size: 14, color: LuxeColors.inkSoft),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                tr(context, reason),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: LuxeColors.inkSoft,
                    ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Compact brass switch on the right — same as tijdschema / account.
class LuxeSwitchRow extends StatelessWidget {
  const LuxeSwitchRow({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.infoTitle,
    this.infoBody,
    this.beforeSwitch,
  });

  final String title;
  final String? subtitle;
  /// Lange uitleg in het brass-i i.p.v. een dikke subtitel.
  final String? infoTitle;
  final String? infoBody;
  final bool value;
  final ValueChanged<bool>? onChanged;
  /// Staat direct links van de schakelaar, zodat die rechts uitlijnt.
  final Widget? beforeSwitch;

  @override
  Widget build(BuildContext context) {
    final info = (infoBody != null && infoBody!.trim().isNotEmpty)
        ? LuxeInfoIconButton(
            title: infoTitle ?? title,
            body: infoBody!,
            compact: true,
          )
        : null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 4, 0, 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        tr(context, title),
                        style: Theme.of(context).textTheme.bodyLarge,
                      ),
                    ),
                    if (info != null) info,
                  ],
                ),
                if (subtitle != null && subtitle!.trim().isNotEmpty) ...[
                  const SizedBox(height: 1),
                  Text(
                    tr(context, subtitle!),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ],
            ),
          ),
          if (beforeSwitch != null) ...[
            const SizedBox(width: 8),
            beforeSwitch!,
            const SizedBox(width: 12),
          ],
          LuxeOnOffSwitch(
            value: value,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

class LuxeNavRow extends StatelessWidget {
  const LuxeNavRow({
    super.key,
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.trailing,
    this.selected = false,
    this.rounded = false,
    this.selectedTextMatchesIcon = false,
    this.leading,
    this.onSecondaryTap,
  });

  final IconData icon;
  /// Vervangt [icon] als de rij een eigen tekening nodig heeft, zoals een verdieping.
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final bool selected;
  final bool rounded;
  /// Dark mode: geselecteerde titel en subtitel in dezelfde kleur als het icoon.
  final bool selectedTextMatchesIcon;
  final Widget Function(Color color)? leading;
  final VoidCallback onTap;
  /// Rechtermuisklik, met de schermpositie van de klik.
  final ValueChanged<Offset>? onSecondaryTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final selectedFill =
        isDark ? LuxeColors.surfaceDarkElev : LuxeColors.surfaceDim;
    final iconColor = selected ? LuxeColors.brass : LuxeColors.ink;
    final selectedLabelColor =
        selected && isDark && selectedTextMatchesIcon ? iconColor : null;
    final radius = rounded
        ? const BorderRadius.all(LuxeRadius.sm)
        : BorderRadius.zero;
    final titleBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tr(context, title),
          style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selectedLabelColor,
              ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        if (subtitle != null && subtitle!.trim().isNotEmpty) ...[
          const SizedBox(height: 1),
          Text(
            tr(context, subtitle!),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: selectedLabelColor,
                ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ],
    );
    return Padding(
      padding: rounded
          ? const EdgeInsets.symmetric(horizontal: 6, vertical: 2)
          : EdgeInsets.zero,
      child: Material(
        color: selected ? selectedFill : Colors.transparent,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: Row(
          children: [
            Expanded(
              child: InkWell(
                onTap: onTap,
                onSecondaryTapUp: onSecondaryTap == null
                    ? null
                    : (details) => onSecondaryTap!(details.globalPosition),
                borderRadius: radius,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 11, 4, 11),
                  child: Row(
                    children: [
                      leading?.call(iconColor) ??
                          Icon(
                            icon,
                            color: iconColor,
                            size: 20,
                          ),
                      const SizedBox(width: 12),
                      Expanded(child: titleBlock),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: trailing ??
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: LuxeColors.inkSoft,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Zelfde knop als in de IP-pagina’s: KNX, Lutron, energie, alarm, intercom.
class LuxePrimaryButton extends StatelessWidget {
  const LuxePrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.busy = false,
    this.icon,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool busy;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final spinner = SizedBox(
      width: 18,
      height: 18,
      child: CircularProgressIndicator(
        strokeWidth: 2,
        color: Theme.of(context).colorScheme.onPrimary,
      ),
    );
    final shown = tr(context, label);
    if (icon == null || busy) {
      return FilledButton(
        onPressed: busy ? null : onPressed,
        child: busy ? spinner : Text(shown),
      );
    }
    return FilledButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 18),
      label: Text(shown),
    );
  }
}

class LuxeAddRow extends StatelessWidget {
  const LuxeAddRow({super.key, required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 10, 4, 8),
        child: Row(
          children: [
            Icon(Icons.add_rounded, size: 20, color: LuxeColors.brassDeep),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                tr(context, label),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodyLarge,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class LuxeListCard extends StatelessWidget {
  const LuxeListCard({super.key, required this.child, this.padding});

  /// Zelfde linker/rechter inset als instellingen- en installer-tegels.
  /// Sticky headers op die schermen gebruiken deze waarde als [horizontalInset].
  static const double hPad = 22;

  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(hPad, 5, hPad, 9),
      child: GlassCard(
        padding: padding ?? const EdgeInsets.fromLTRB(16, 12, 14, 12),
        radius: 18,
        child: child,
      ),
    );
  }
}

/// Title with the brass “i” directly beside the words, not at the row’s end.
class LuxeInfoHeading extends StatelessWidget {
  const LuxeInfoHeading({
    super.key,
    required this.title,
    required this.infoTitle,
    required this.infoBody,
    this.style,
  });

  final String title;
  final String infoTitle;
  final String infoBody;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Flexible(
          child: Text(
            tr(context, title),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: style ?? Theme.of(context).textTheme.titleLarge,
          ),
        ),
        const SizedBox(width: 4),
        LuxeInfoIconButton(title: infoTitle, body: infoBody),
      ],
    );
  }
}

/// Pulls a [LuxeInfoIconButton] out of [trailing] so it can sit on the title.
({Widget? info, Widget? actions}) splitTitleInfo(Widget? trailing) {
  if (trailing is LuxeInfoIconButton) {
    return (info: trailing, actions: null);
  }
  if (trailing is Row && trailing.children.isNotEmpty) {
    final kids = List<Widget>.of(trailing.children);
    final index = kids.indexWhere((w) => w is LuxeInfoIconButton);
    if (index >= 0) {
      final info = kids.removeAt(index);
      if (kids.isEmpty) return (info: info, actions: null);
      return (
        info: info,
        actions: Row(mainAxisSize: MainAxisSize.min, children: kids),
      );
    }
  }
  return (info: null, actions: trailing);
}

/// Section header matching Settings: icon + small-caps title + optional hint.
class LuxeSectionTitle extends StatelessWidget {
  const LuxeSectionTitle({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final split = splitTitleInfo(trailing);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Icon(icon, color: LuxeColors.ink, size: 20),
          const SizedBox(width: 8),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        tr(context, title).toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                    ),
                    if (split.info != null) ...[
                      const SizedBox(width: 2),
                      split.info!,
                    ],
                  ],
                ),
                if (subtitle != null && subtitle!.trim().isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    tr(context, subtitle!),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w400,
                          color: LuxeColors.inkSoft,
                        ),
                  ),
                ],
              ],
            ),
          ),
          if (split.actions != null) ...[
            const SizedBox(width: 8),
            split.actions!,
          ],
        ],
      ),
    );
  }
}

/// Nested editor block (WTW-knop, AC-modus) — same glass as Settings rows.
class LuxeInsetCard extends StatelessWidget {
  const LuxeInsetCard({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GlassCard(
        radius: 14,
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        shadows: const [],
        child: child,
      ),
    );
  }
}
