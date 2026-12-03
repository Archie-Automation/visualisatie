import 'package:flutter/material.dart';

import '../../theme.dart';
import '../responsive.dart';
import 'back_pill.dart';
import 'confirm_dialog.dart';
import 'luxe_backdrop.dart';

/// Pinned-style header for function/category screens — matches [RoomScreen] layout.
class FunctionScreenHeader extends StatelessWidget {
  const FunctionScreenHeader({
    super.key,
    required this.onBack,
    required this.title,
    this.subtitle,
    this.subtitleFontSize,
    this.trailing,
    this.titleLeading,
    this.titleTrailing,
    this.titleBar,
    this.horizontalInset,
  });

  final VoidCallback onBack;
  final String title;
  final String? subtitle;
  final double? subtitleFontSize;
  final Widget? trailing;

  /// Optional control left of the title (e.g. partition prev chevron).
  final Widget? titleLeading;

  /// Optional control right of the title (e.g. partition next chevron).
  final Widget? titleTrailing;

  /// When set, replaces the default title row (leading / title / trailing).
  final Widget? titleBar;

  /// Left/right inset of the header card. Alarm: [hPad] (= statusvenster).
  final double? horizontalInset;

  @override
  Widget build(BuildContext context) {
    final isPhone = context.isPhone;
    final backSize = HeaderIconButton.size;
    final titleFont = isPhone ? 18.0 : 20.0;

    // Binnen de tegel: ruimte zodat terugknop niet tegen de rand zit.
    final inset = isPhone ? 12.0 : 16.0;
    return StickyHeaderSurface(
      height: context.roomStickyHeaderExtent,
      horizontalInset: horizontalInset,
      child: Padding(
        padding: EdgeInsets.fromLTRB(inset, 8, inset, 8),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Padding(
              padding: EdgeInsets.symmetric(horizontal: backSize + 10),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (subtitle != null &&
                      subtitle!.trim().isNotEmpty) ...[
                    Text(
                      subtitle!.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: subtitleFontSize ?? (isPhone ? 10 : 11),
                        fontWeight: FontWeight.w600,
                        letterSpacing: subtitleFontSize == null ? 0.9 : 0.55,
                        color: LuxeColors.inkSoft,
                        height: 1.3,
                      ),
                    ),
                    SizedBox(height: 3),
                  ],
                  if (titleBar != null)
                    titleBar!
                  else
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (titleLeading != null) titleLeading!,
                        Flexible(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: titleFont,
                              fontWeight: FontWeight.w700,
                              color: LuxeColors.ink,
                              height: 1.25,
                            ),
                          ),
                        ),
                        if (titleTrailing != null) titleTrailing!,
                        if (trailing is LuxeInfoIconButton) ...[
                          const SizedBox(width: 4),
                          trailing!,
                        ],
                      ],
                    ),
                ],
              ),
            ),
            if (trailing != null && trailing is! LuxeInfoIconButton)
              Align(
                alignment: Alignment.centerRight,
                child: trailing!,
              ),
            // Last = top for hit-testing — first tap must register.
            Align(
              alignment: Alignment.centerLeft,
              child: BackPill(onTap: onBack),
            ),
          ],
        ),
      ),
    );
  }
}
