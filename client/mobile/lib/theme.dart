import 'package:material_ui/material_ui.dart';

enum AppThemeMode {
  paper('paper', '纸白'),
  sand('sand', '暖米'),
  dark('dark', '炭黑');

  const AppThemeMode(this.key, this.label);
  final String key;
  final String label;

  static AppThemeMode fromKey(String? key) =>
      AppThemeMode.values.firstWhere((e) => e.key == key, orElse: () => paper);
}

/// Editorial semantic color tokens inspired by RedPen's PaperTheme (page & dark).
/// Every screen reads from `AppPalette.of(context)` so monochrome light and dark modes
/// stay completely harmonious.
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.brightness,
    required this.canvas,
    required this.sidebar,
    required this.surface,
    required this.surfaceElevated,
    required this.hairline,
    required this.ink,
    required this.secondary,
    required this.muted,
    required this.accent,
    required this.accentSoft,
    required this.emerald,
    required this.coral,
    required this.amber,
    required this.selectionFill,
  });

  final Brightness brightness;
  final Color canvas;
  final Color sidebar;
  final Color surface;
  final Color surfaceElevated;
  final Color hairline;
  final Color ink;
  final Color secondary;
  final Color muted;
  final Color accent;
  final Color accentSoft;
  final Color emerald;
  final Color coral;
  final Color amber;
  final Color selectionFill;

  bool get isDark => brightness == Brightness.dark;

  /// Semantic gray / blue / green funnel bar colors for both paper and dark themes.
  Color get funnelGray =>
      isDark ? const Color(0xFF334152) : const Color(0xFFD0C7B7);
  Color get funnelBlue =>
      isDark ? const Color(0xFF4F9BE0) : const Color(0xFF2F709A);
  Color get funnelGreen =>
      isDark ? const Color(0xFF4CC38A) : const Color(0xFF356448);

  Color get summary => Color.lerp(ink, secondary, .68)!;

  /// Day edition.
  static const AppPalette paper = AppPalette(
    brightness: Brightness.light,
    canvas: Color(0xFFFFFFFF),
    sidebar: Color(0xFFF8F8F7),
    surface: Color(0xFFFFFFFF),
    surfaceElevated: Color(0xFFEEEEED),
    hairline: Color(0xFFE2E2DF),
    ink: Color(0xFF191918),
    secondary: Color(0xFF343432),
    muted: Color(0xFF70706C),
    accent: Color(0xFF191918),
    accentSoft: Color(0x14191918),
    emerald: Color(0xFF207953),
    coral: Color(0xFF962E24),
    amber: Color(0xFF94651F),
    selectionFill: Color(0xFFEEEEED),
  );

  static const AppPalette sand = AppPalette(
    brightness: Brightness.light,
    canvas: Color(0xFFF6F0E4),
    sidebar: Color(0xFFEDE6D8),
    surface: Color(0xFFEFE8DA),
    surfaceElevated: Color(0xFFE6DEC9),
    hairline: Color(0xFFDCD3C2),
    ink: Color(0xFF2B2621),
    secondary: Color(0xFF5A5248),
    muted: Color(0xFF766B5E),
    accent: Color(0xFF145A70),
    accentSoft: Color(0x1A145A70),
    emerald: Color(0xFF356448),
    coral: Color(0xFF962E24),
    amber: Color(0xFF94651F),
    selectionFill: Color(0xFFE7DFD1),
  );

  /// Night edition.
  static const AppPalette dark = AppPalette(
    brightness: Brightness.dark,
    canvas: Color(0xFF1D1C19),
    sidebar: Color(0xFF272521),
    surface: Color(0xFF22211E),
    surfaceElevated: Color(0xFF33302B),
    hairline: Color(0xFF413D37),
    ink: Color(0xFFEDE6D9),
    secondary: Color(0xFFD7D0C4),
    muted: Color(0xFFAEA798),
    accent: Color(0xFFEDE6D9),
    accentSoft: Color(0x1FEDE6D9),
    emerald: Color(0xFF73CFAC),
    coral: Color(0xFFF07178),
    amber: Color(0xFFE5C07B),
    selectionFill: Color(0xFF37342F),
  );

  static AppPalette forMode(AppThemeMode mode) => switch (mode) {
    AppThemeMode.paper => paper,
    AppThemeMode.sand => sand,
    AppThemeMode.dark => dark,
  };

  static AppPalette of(BuildContext context) {
    final ext = Theme.of(context).extension<AppPalette>();
    if (ext != null) return ext;
    return Theme.of(context).brightness == Brightness.dark ? dark : paper;
  }

  static ThemeData buildTheme(AppThemeMode mode) {
    final p = forMode(mode);
    final isDark = p.isDark;
    final scheme = isDark
        ? ColorScheme.dark(
            surface: p.canvas,
            onSurface: p.ink,
            primary: p.accent,
            onPrimary: const Color(0xFF191918),
            secondary: p.ink,
            secondaryContainer: p.selectionFill,
            onSecondaryContainer: p.ink,
            primaryContainer: p.selectionFill,
            onPrimaryContainer: p.ink,
            onSurfaceVariant: p.secondary,
            surfaceTint: Colors.transparent,
            onSecondary: const Color(0xFF0B1812),
            error: p.coral,
            onError: const Color(0xFF1A0D0C),
            outline: p.hairline,
            outlineVariant: p.hairline,
            surfaceContainerLow: p.sidebar,
            surfaceContainer: p.surface,
            surfaceContainerHigh: p.surfaceElevated,
          )
        : ColorScheme.light(
            surface: p.canvas,
            onSurface: p.ink,
            primary: p.accent,
            onPrimary: const Color(0xFFFFFFFF),
            secondary: p.ink,
            secondaryContainer: p.selectionFill,
            onSecondaryContainer: p.ink,
            primaryContainer: p.selectionFill,
            onPrimaryContainer: p.ink,
            onSurfaceVariant: p.secondary,
            surfaceTint: Colors.transparent,
            onSecondary: const Color(0xFFFFFFFF),
            error: p.coral,
            onError: const Color(0xFFFFFFFF),
            outline: p.hairline,
            outlineVariant: p.hairline,
            surfaceContainerLow: p.sidebar,
            surfaceContainer: p.surface,
            surfaceContainerHigh: p.surfaceElevated,
          );

    return ThemeData(
      useMaterial3: true,
      brightness: p.brightness,
      colorScheme: scheme,
      extensions: [p],
      fontFamilyFallback: const ['Noto Sans CJK SC', 'sans-serif'],
      splashFactory: NoSplash.splashFactory,
      splashColor: Colors.transparent,
      highlightColor: p.ink.withValues(alpha: isDark ? .06 : .04),
      hoverColor: p.ink.withValues(alpha: isDark ? .05 : .03),
      sliderTheme: SliderThemeData(
        activeTrackColor: p.ink,
        inactiveTrackColor: Color.lerp(p.surface, p.ink, .18),
        trackHeight: 3,
        thumbColor: p.ink,
        overlayColor: p.accentSoft,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 9),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: p.ink,
        selectionColor: p.ink.withValues(alpha: .18),
        selectionHandleColor: p.ink,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: p.surface,
        surfaceTintColor: Colors.transparent,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: const Size.square(42),
          foregroundColor: p.ink,
          splashFactory: NoSplash.splashFactory,
        ),
      ),
      iconTheme: IconThemeData(color: p.secondary, size: 21),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(76, 40),
          elevation: 0,
          splashFactory: NoSplash.splashFactory,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(64, 40),
          splashFactory: NoSplash.splashFactory,
          side: BorderSide(color: p.hairline),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(splashFactory: NoSplash.splashFactory),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.sidebar,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
        hintStyle: TextStyle(color: p.muted, fontSize: 14),
        border: OutlineInputBorder(
          borderSide: BorderSide(color: p.hairline),
          borderRadius: BorderRadius.circular(10),
        ),
        enabledBorder: OutlineInputBorder(
          borderSide: BorderSide(color: p.hairline),
          borderRadius: BorderRadius.circular(10),
        ),
        focusedBorder: OutlineInputBorder(
          borderSide: BorderSide(color: p.accent, width: 1.5),
          borderRadius: BorderRadius.circular(10),
        ),
      ),

      scaffoldBackgroundColor: p.canvas,
      dividerColor: p.hairline,
      dividerTheme: DividerThemeData(
        color: p.hairline,
        thickness: 0.7,
        space: 0.7,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: p.canvas,
        foregroundColor: p.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontFamily: 'Roboto',
          fontFamilyFallback: const ['Noto Sans CJK SC', 'sans-serif'],
          color: p.ink,
          fontSize: 18,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.3,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        actionTextColor: isDark ? p.ink : p.canvas,
        backgroundColor: isDark ? p.surfaceElevated : p.ink,
        contentTextStyle: TextStyle(
          color: isDark ? p.ink : p.canvas,
          fontSize: 14,
        ),
        behavior: SnackBarBehavior.floating,
      ),
      textTheme: TextTheme(
        titleLarge: TextStyle(
          color: p.ink,
          fontSize: 20,
          fontWeight: FontWeight.w600,
          height: 1.38,
          letterSpacing: -0.3,
        ),
        titleMedium: TextStyle(
          color: p.ink,
          fontSize: 16,
          fontWeight: FontWeight.w600,
          height: 1.42,
        ),
        bodyLarge: TextStyle(color: p.ink, fontSize: 16, height: 1.72),
        bodyMedium: TextStyle(color: p.secondary, fontSize: 14, height: 1.55),
        labelMedium: TextStyle(
          color: p.muted,
          fontSize: 12,
          fontWeight: FontWeight.w500,
          letterSpacing: 0.2,
        ),
      ),
    );
  }

  @override
  AppPalette copyWith({
    Brightness? brightness,
    Color? canvas,
    Color? sidebar,
    Color? surface,
    Color? surfaceElevated,
    Color? hairline,
    Color? ink,
    Color? secondary,
    Color? muted,
    Color? accent,
    Color? accentSoft,
    Color? emerald,
    Color? coral,
    Color? amber,
    Color? selectionFill,
  }) => AppPalette(
    brightness: brightness ?? this.brightness,
    canvas: canvas ?? this.canvas,
    sidebar: sidebar ?? this.sidebar,
    surface: surface ?? this.surface,
    surfaceElevated: surfaceElevated ?? this.surfaceElevated,
    hairline: hairline ?? this.hairline,
    ink: ink ?? this.ink,
    secondary: secondary ?? this.secondary,
    muted: muted ?? this.muted,
    accent: accent ?? this.accent,
    accentSoft: accentSoft ?? this.accentSoft,
    emerald: emerald ?? this.emerald,
    coral: coral ?? this.coral,
    amber: amber ?? this.amber,
    selectionFill: selectionFill ?? this.selectionFill,
  );

  @override
  AppPalette lerp(covariant AppPalette? other, double t) {
    if (other == null) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppPalette(
      brightness: t < 0.5 ? brightness : other.brightness,
      canvas: mix(canvas, other.canvas),
      sidebar: mix(sidebar, other.sidebar),
      surface: mix(surface, other.surface),
      surfaceElevated: mix(surfaceElevated, other.surfaceElevated),
      hairline: mix(hairline, other.hairline),
      ink: mix(ink, other.ink),
      secondary: mix(secondary, other.secondary),
      muted: mix(muted, other.muted),
      accent: mix(accent, other.accent),
      accentSoft: mix(accentSoft, other.accentSoft),
      emerald: mix(emerald, other.emerald),
      coral: mix(coral, other.coral),
      amber: mix(amber, other.amber),
      selectionFill: mix(selectionFill, other.selectionFill),
    );
  }
}

Future<DateTime?> showCompactDatePicker({
  required BuildContext context,
  required DateTime initialDate,
  required DateTime firstDate,
  required DateTime lastDate,
  String? helpText,
  String? cancelText,
  String? confirmText,
}) {
  final first = DateUtils.dateOnly(firstDate);
  final last = DateUtils.dateOnly(lastDate);
  final normalized = DateUtils.dateOnly(initialDate);
  final initial = normalized.isBefore(first)
      ? first
      : normalized.isAfter(last)
      ? last
      : normalized;
  return showDialog<DateTime>(
    context: context,
    builder: (_) => _CompactDatePickerDialog(
      initialDate: initial,
      firstDate: first,
      lastDate: last,
      helpText: helpText,
      cancelText: cancelText,
      confirmText: confirmText,
    ),
  );
}

class _CompactDatePickerDialog extends StatefulWidget {
  const _CompactDatePickerDialog({
    required this.initialDate,
    required this.firstDate,
    required this.lastDate,
    this.helpText,
    this.cancelText,
    this.confirmText,
  });

  final DateTime initialDate;
  final DateTime firstDate;
  final DateTime lastDate;
  final String? helpText;
  final String? cancelText;
  final String? confirmText;

  @override
  State<_CompactDatePickerDialog> createState() =>
      _CompactDatePickerDialogState();
}

class _CompactDatePickerDialogState extends State<_CompactDatePickerDialog> {
  late DateTime _selected;
  late final TextEditingController _inputCtrl;
  final FocusNode _inputFocus = FocusNode();
  bool _inputMode = false;
  String? _inputError;

  static String _formatYmd(DateTime d) {
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$y-$m-$day';
  }

  static DateTime? _parseManualDate(
    String raw,
    MaterialLocalizations matLoc,
  ) {
    final text = raw.trim();
    if (text.isEmpty) return null;
    final ymdMatch = RegExp(
      r'^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})$',
    ).firstMatch(text);
    if (ymdMatch != null) {
      final y = int.parse(ymdMatch.group(1)!);
      final m = int.parse(ymdMatch.group(2)!);
      final d = int.parse(ymdMatch.group(3)!);
      final candidate = DateTime(y, m, d);
      if (candidate.year == y && candidate.month == m && candidate.day == d) {
        return candidate;
      }
      return null;
    }
    final compactMatch = RegExp(r'^(\d{4})(\d{2})(\d{2})$').firstMatch(text);
    if (compactMatch != null) {
      final y = int.parse(compactMatch.group(1)!);
      final m = int.parse(compactMatch.group(2)!);
      final d = int.parse(compactMatch.group(3)!);
      final candidate = DateTime(y, m, d);
      if (candidate.year == y && candidate.month == m && candidate.day == d) {
        return candidate;
      }
      return null;
    }
    final parsed = matLoc.parseCompactDate(text);
    return parsed == null ? null : DateUtils.dateOnly(parsed);
  }

  @override
  void initState() {
    super.initState();
    _selected = widget.initialDate;
    _inputCtrl = TextEditingController(text: _formatYmd(_selected));
  }

  @override
  void dispose() {
    _inputCtrl.dispose();
    _inputFocus.dispose();
    super.dispose();
  }

  DateTime? _validateInput(MaterialLocalizations matLoc) {
    final parsed = _parseManualDate(_inputCtrl.text, matLoc);
    if (parsed == null) {
      setState(() => _inputError = matLoc.invalidDateFormatLabel);
      return null;
    }
    if (parsed.isBefore(widget.firstDate) || parsed.isAfter(widget.lastDate)) {
      setState(() => _inputError = matLoc.dateOutOfRangeLabel);
      return null;
    }
    return parsed;
  }

  void _toggleMode() {
    final matLoc = MaterialLocalizations.of(context);
    if (_inputMode) {
      final parsed = _parseManualDate(_inputCtrl.text, matLoc);
      setState(() {
        if (parsed != null &&
            !parsed.isBefore(widget.firstDate) &&
            !parsed.isAfter(widget.lastDate)) {
          _selected = parsed;
        }
        _inputError = null;
        _inputMode = false;
      });
    } else {
      _inputCtrl.text = _formatYmd(_selected);
      _inputCtrl.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _inputCtrl.text.length,
      );
      setState(() {
        _inputError = null;
        _inputMode = true;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _inputMode) {
          _inputFocus.requestFocus();
        }
      });
    }
  }

  void _confirm() {
    if (_inputMode) {
      final parsed = _validateInput(MaterialLocalizations.of(context));
      if (parsed == null) return;
      Navigator.of(context).pop(parsed);
      return;
    }
    Navigator.of(context).pop(_selected);
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final matLoc = MaterialLocalizations.of(context);
    final title = widget.helpText ?? matLoc.datePickerHelpText;
    final cancelLabel = widget.cancelText ?? matLoc.cancelButtonLabel;
    final confirmLabel = widget.confirmText ?? matLoc.okButtonLabel;

    return Dialog(
      backgroundColor: p.surface,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: p.hairline, width: 0.8),
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 6, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: p.muted,
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _formatYmd(_selected),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: p.ink,
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: _inputMode
                          ? matLoc.calendarModeButtonLabel
                          : matLoc.inputDateModeButtonLabel,
                      visualDensity: VisualDensity.compact,
                      onPressed: _toggleMode,
                      icon: Icon(
                        _inputMode
                            ? Icons.calendar_today_outlined
                            : Icons.edit_outlined,
                        size: 19,
                        color: p.secondary,
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 0.7),
              if (_inputMode)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                  child: TextField(
                    controller: _inputCtrl,
                    focusNode: _inputFocus,
                    autofocus: true,
                    keyboardType: TextInputType.datetime,
                    textInputAction: TextInputAction.done,
                    style: TextStyle(
                      color: p.ink,
                      fontSize: 15,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                    decoration: InputDecoration(
                      labelText: matLoc.dateInputLabel,
                      hintText: 'YYYY-MM-DD',
                      errorText: _inputError,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 12,
                      ),
                    ),
                    onChanged: (_) {
                      if (_inputError != null) {
                        setState(() => _inputError = null);
                      }
                    },
                    onSubmitted: (_) => _confirm(),
                  ),
                )
              else
                CalendarDatePicker(
                  initialDate: _selected,
                  firstDate: widget.firstDate,
                  lastDate: widget.lastDate,
                  onDateChanged: (date) {
                    final day = DateUtils.dateOnly(date);
                    setState(() {
                      _selected = day;
                      _inputCtrl.text = _formatYmd(day);
                      _inputError = null;
                    });
                  },
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 2, 12, 10),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: Text(
                        cancelLabel,
                        style: TextStyle(color: p.secondary),
                      ),
                    ),
                    const SizedBox(width: 6),
                    FilledButton(
                      onPressed: _confirm,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(64, 36),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                      ),
                      child: Text(confirmLabel),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
