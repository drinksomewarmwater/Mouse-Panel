import 'package:flutter/material.dart';

/// Design tokens copied from the web panel (panel/index.html CSS),
/// so the app looks like the web panel instead of default Material.
///
/// Web tokens:
///   page bg #0f1419 (the app keeps its transparent scaffold over the
///   animated MicroSlats background instead), text #e6e6e6,
///   secondary #8b98a5, body #c7d0db, accent #1d9bf0,
///   link blue #a5d6ff, ok #4ade80 (badge bg #123f2a),
///   bad #f87171 (badge bg #4a1d1d), danger button #7f1d1d /
///   #fca5a5, warn #fbbf24, input bg #0b0f14, border #2a3444,
///   card bg rgba(26,34,48,0.6) + border rgba(42,52,68,0.8),
///   radius 12, stat box bg rgba(11,15,20,0.6) radius 8.
class PanelColors {
  static const Color text = Color(0xFFE6E6E6);
  static const Color textBody = Color(0xFFC7D0DB);
  static const Color secondary = Color(0xFF8B98A5);
  static const Color accent = Color(0xFF1D9BF0);
  static const Color linkBlue = Color(0xFFA5D6FF);
  static const Color ok = Color(0xFF4ADE80);
  static const Color okBg = Color(0xFF123F2A);
  static const Color bad = Color(0xFFF87171);
  static const Color badBg = Color(0xFF4A1D1D);
  static const Color dangerBg = Color(0xFF7F1D1D);
  static const Color dangerText = Color(0xFFFCA5A5);
  static const Color dangerHover = Color(0xFFB91C1C);
  static const Color warn = Color(0xFFFBBF24);
  static const Color inputBg = Color(0xFF0B0F14);
  static const Color border = Color(0xFF2A3444);
  static const Color cardBorder = Color(0xCC2A3444);
  static const Color cardBg = Color(0x991A2230);
  static const Color modalBg = Color(0xF21A2230);
  static const Color statBg = Color(0x990B0F14);
  static const Color barTrack = Color(0xFF2A3444);
  static const Color white = Colors.white;
}

/// The web panel's ThemeData. Dark only, transparent scaffold so the
/// MicroSlats background shows through every screen.
ThemeData buildPanelTheme() {
  const textTheme = TextTheme(
    // h1
    titleLarge: TextStyle(
      fontSize: 22,
      fontWeight: FontWeight.w700,
      color: PanelColors.text,
    ),
    // card h2
    titleMedium: TextStyle(
      fontSize: 17,
      fontWeight: FontWeight.w600,
      color: PanelColors.text,
    ),
    // modal title
    titleSmall: TextStyle(
      fontSize: 16,
      fontWeight: FontWeight.w600,
      color: PanelColors.text,
    ),
    bodyLarge: TextStyle(fontSize: 14, color: PanelColors.text),
    bodyMedium: TextStyle(fontSize: 14, color: PanelColors.text),
    // .meta / .sub
    bodySmall: TextStyle(fontSize: 13, color: PanelColors.secondary),
    labelLarge: TextStyle(fontSize: 14, color: PanelColors.text),
    labelMedium: TextStyle(fontSize: 13, color: PanelColors.secondary),
    labelSmall: TextStyle(fontSize: 12, color: PanelColors.secondary),
  );
  const inputBorder = OutlineInputBorder(
    borderRadius: BorderRadius.all(Radius.circular(8)),
    borderSide: BorderSide(color: PanelColors.border),
  );
  return ThemeData(
    brightness: Brightness.dark,
    useMaterial3: true,
    scaffoldBackgroundColor: Colors.transparent,
    colorScheme: const ColorScheme.dark(
      primary: PanelColors.accent,
      onPrimary: PanelColors.white,
      secondary: PanelColors.linkBlue,
      error: PanelColors.bad,
      onError: PanelColors.dangerText,
      surface: Color(0xFF1A2230),
      onSurface: PanelColors.text,
      surfaceContainerHighest: PanelColors.barTrack,
      outline: PanelColors.border,
    ),
    textTheme: textTheme,
    iconTheme: const IconThemeData(color: PanelColors.text),
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(
        fontSize: 22,
        fontWeight: FontWeight.w700,
        color: PanelColors.text,
      ),
      iconTheme: IconThemeData(color: PanelColors.text),
      actionsIconTheme: IconThemeData(color: PanelColors.text),
    ),
    cardTheme: const CardThemeData(
      color: PanelColors.cardBg,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(12)),
        side: BorderSide(color: PanelColors.cardBorder),
      ),
      margin: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    ),
    inputDecorationTheme: const InputDecorationTheme(
      filled: true,
      fillColor: PanelColors.inputBg,
      contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      border: inputBorder,
      enabledBorder: inputBorder,
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(8)),
        borderSide: BorderSide(color: PanelColors.accent),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(8)),
        borderSide: BorderSide(color: PanelColors.bad),
      ),
      labelStyle: TextStyle(fontSize: 13, color: PanelColors.secondary),
      hintStyle: TextStyle(fontSize: 14, color: PanelColors.secondary),
      errorStyle: TextStyle(fontSize: 13, color: PanelColors.bad),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: PanelColors.accent,
        foregroundColor: PanelColors.white,
        disabledBackgroundColor: PanelColors.accent.withValues(alpha: 0.5),
        disabledForegroundColor: PanelColors.white.withValues(alpha: 0.7),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        textStyle: const TextStyle(fontSize: 14),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: PanelColors.linkBlue,
        textStyle: const TextStyle(fontSize: 14),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: PanelColors.linkBlue,
        side: const BorderSide(color: PanelColors.border),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        textStyle: const TextStyle(fontSize: 13),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
        ),
      ),
    ),
    dialogTheme: const DialogThemeData(
      backgroundColor: PanelColors.modalBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(16)),
        side: BorderSide(color: PanelColors.cardBorder),
      ),
      titleTextStyle: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: PanelColors.text,
      ),
      contentTextStyle: TextStyle(fontSize: 14, color: PanelColors.textBody),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: PanelColors.modalBg,
      contentTextStyle:
          const TextStyle(fontSize: 14, color: PanelColors.text),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
      ),
      behavior: SnackBarBehavior.floating,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.all(PanelColors.white),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? PanelColors.accent
            : PanelColors.barTrack,
      ),
      trackOutlineColor:
          WidgetStateProperty.all(PanelColors.border),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: PanelColors.accent,
    ),
    dividerTheme: const DividerThemeData(
      color: PanelColors.border,
      thickness: 1,
      space: 1,
    ),
    listTileTheme: const ListTileThemeData(
      iconColor: PanelColors.text,
      titleTextStyle: TextStyle(fontSize: 14, color: PanelColors.text),
      subtitleTextStyle:
          TextStyle(fontSize: 13, color: PanelColors.secondary),
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      backgroundColor: PanelColors.accent,
      foregroundColor: PanelColors.white,
    ),
    datePickerTheme: const DatePickerThemeData(
      backgroundColor: Color(0xFF1A2230),
      headerBackgroundColor: PanelColors.accent,
      headerForegroundColor: PanelColors.white,
    ),
    textSelectionTheme: const TextSelectionThemeData(
      cursorColor: PanelColors.accent,
      selectionColor: Color(0x4D1D9BF0),
      selectionHandleColor: PanelColors.accent,
    ),
  );
}

/// A web-panel `.card`: translucent dark panel, 1px border, 12px
/// radius, 16px padding, 16px bottom margin.
class PanelCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;

  const PanelCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin = const EdgeInsets.fromLTRB(16, 0, 16, 16),
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: margin,
      padding: padding,
      decoration: const BoxDecoration(
        color: PanelColors.cardBg,
        border: Border.fromBorderSide(
          BorderSide(color: PanelColors.cardBorder),
        ),
        borderRadius: BorderRadius.all(Radius.circular(12)),
      ),
      child: child,
    );
  }
}

/// Web `.badge`: 12px pill, green when ok, red when down.
class PanelBadge extends StatelessWidget {
  final String label;
  final bool ok;

  const PanelBadge({super.key, required this.label, this.ok = true});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: ok ? PanelColors.okBg : PanelColors.badBg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          color: ok ? PanelColors.ok : PanelColors.bad,
        ),
      ),
    );
  }
}

/// One web `.stat > div` box: centered, small grey key on top,
/// 19px value below.
class StatBox extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;
  /// When true the box spans the whole row (used by 今日合计).
  final bool fullWidth;

  const StatBox({
    super.key,
    required this.label,
    required this.value,
    this.valueColor,
    this.fullWidth = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: const BoxDecoration(
        color: PanelColors.statBg,
        border: Border.fromBorderSide(
          BorderSide(color: PanelColors.cardBorder),
        ),
        borderRadius: BorderRadius.all(Radius.circular(8)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 12,
              color: PanelColors.secondary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 19,
              color: valueColor ?? PanelColors.text,
            ),
          ),
        ],
      ),
    );
  }
}

/// Web `.stat` row: boxes wrap to two per row on a narrow phone,
/// like the web panel's flex-wrap with min-width 140px.
class StatRow extends StatelessWidget {
  final List<StatBox> boxes;

  const StatRow({super.key, required this.boxes});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 560 ? 3 : 2;
        const gap = 12.0;
        final width =
            (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: boxes
              .map((b) => SizedBox(
                    width: b.fullWidth ? constraints.maxWidth : width,
                    child: b,
                  ))
              .toList(),
        );
      },
    );
  }
}

/// Web `.bar`: 8px track with an accent fill.
class PanelProgressBar extends StatelessWidget {
  final double fraction;
  final Color fillColor;

  const PanelProgressBar({
    super.key,
    required this.fraction,
    this.fillColor = PanelColors.accent,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: LinearProgressIndicator(
        value: fraction.clamp(0.0, 1.0),
        minHeight: 8,
        backgroundColor: PanelColors.barTrack,
        valueColor: AlwaysStoppedAnimation<Color>(fillColor),
      ),
    );
  }
}

/// Web `.linkbox`: dark box, light-blue 12px text, full link visible
/// (selectable, wraps instead of truncating).
class LinkBox extends StatelessWidget {
  final String text;

  const LinkBox({super.key, required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: const BoxDecoration(
        color: PanelColors.inputBg,
        border: Border.fromBorderSide(
          BorderSide(color: PanelColors.border),
        ),
        borderRadius: BorderRadius.all(Radius.circular(8)),
      ),
      child: SelectableText(
        text,
        style: const TextStyle(fontSize: 12, color: PanelColors.linkBlue),
      ),
    );
  }
}

/// A web `.perm-actions` row: full-width, left-aligned, transparent
/// with a 1px border — the panel's management-action list style.
class PanelActionButton extends StatelessWidget {
  final IconData? icon;
  final String label;
  final String? subtitle;
  final bool danger;
  final VoidCallback? onTap;

  const PanelActionButton({
    super.key,
    this.icon,
    required this.label,
    this.subtitle,
    this.danger = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = danger ? PanelColors.bad : PanelColors.text;
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        foregroundColor: color,
        backgroundColor: Colors.transparent,
        side: const BorderSide(color: PanelColors.border),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
        ),
        alignment: Alignment.centerLeft,
      ),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(label, style: const TextStyle(fontSize: 14)),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    style: const TextStyle(
                      fontSize: 12,
                      color: PanelColors.secondary,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A full-width danger button, web `button.danger` style.
class PanelDangerButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;

  const PanelDangerButton({
    super.key,
    required this.label,
    this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: PanelColors.dangerBg,
          foregroundColor: PanelColors.dangerText,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          textStyle: const TextStyle(fontSize: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
          ),
        ),
        child: Text(label),
      ),
    );
  }
}

/// A web mobile-table row: grey label on the left, value on the
/// right, 7px vertical padding.
class PanelRow extends StatelessWidget {
  final String label;
  final String value;
  final Widget? valueWidget;
  final Color? valueColor;

  const PanelRow({
    super.key,
    required this.label,
    this.value = '',
    this.valueWidget,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 13,
              color: PanelColors.secondary,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: valueWidget ??
                  Text(
                    value,
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontSize: 14,
                      color: valueColor ?? PanelColors.text,
                    ),
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A web `.card h2` section title.
class PanelSectionTitle extends StatelessWidget {
  final String title;
  final Widget? trailing;

  const PanelSectionTitle({super.key, required this.title, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w600,
              color: PanelColors.text,
            ),
          ),
        ),
        if (trailing != null) trailing!,
      ],
    );
  }
}
