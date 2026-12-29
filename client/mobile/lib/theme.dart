import 'package:material_ui/material_ui.dart';

enum AppThemeMode {
  paper('paper', '日间白'),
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

  /// Neutral remaining / retained / featured funnel bar colors for both paper and dark themes.
  Color get funnelGray =>
      isDark ? const Color(0xFF47433E) : const Color(0xFFDADAD7);
  Color get funnelBlue =>
      isDark ? const Color(0xFF928A7F) : const Color(0xFF858580);
  Color get funnelGreen =>
      isDark ? const Color(0xFFEDE6D9) : const Color(0xFF191918);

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

  static AppPalette forMode(AppThemeMode mode) =>
      mode == AppThemeMode.paper ? paper : dark;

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
      splashFactory: InkRipple.splashFactory,
      splashColor: p.accentSoft,
      highlightColor: p.ink.withValues(alpha: .045),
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
          minimumSize: const Size.square(48),
          foregroundColor: p.ink,
        ),
      ),
      iconTheme: IconThemeData(color: p.secondary, size: 23),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(84, 44),
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(68, 44),
          side: BorderSide(color: p.hairline),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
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
