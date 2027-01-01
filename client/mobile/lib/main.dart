import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'l10n/app_localizations.dart';
import 'screens/mobile_home_screen.dart';
import 'screens/reading_options.dart';
import 'services/mobile_controller.dart';
import 'services/update_service.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  await reading.load();
  runApp(
    YourRadarApp(
      initialMode: AppThemeMode.fromKey(prefs.getString('theme')),
      initialLanguage: AppLanguage.fromKey(
        prefs.getString(AppLocalizations.storageKey),
      ),
    ),
  );
}

class YourRadarApp extends StatefulWidget {
  const YourRadarApp({
    super.key,
    this.mobileController,
    this.updateController,
    this.initialMode = AppThemeMode.paper,
    this.initialLanguage = AppLanguage.system,
  });
  final AppThemeMode initialMode;
  final AppLanguage initialLanguage;

  final MobileController? mobileController;
  final UpdateController? updateController;

  @override
  State<YourRadarApp> createState() => _YourRadarAppState();
}

class _YourRadarAppState extends State<YourRadarApp>
    with WidgetsBindingObserver {
  late AppThemeMode _themeMode;
  late AppLanguage _language;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _themeMode = widget.initialMode;
    _language = widget.initialLanguage;
    _applySystemChrome(_themeMode);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeLocales(List<Locale>? locales) {
    if (_language == AppLanguage.system && mounted) {
      setState(() {});
    }
  }

  Future<void> _setThemeMode(AppThemeMode mode) async {
    _applySystemChrome(mode);
    setState(() => _themeMode = mode);
    await (await SharedPreferences.getInstance()).setString('theme', mode.key);
  }

  Future<void> _setLanguage(AppLanguage language) async {
    if (_language == language) return;
    setState(() => _language = language);
    await (await SharedPreferences.getInstance()).setString(
      AppLocalizations.storageKey,
      language.key,
    );
  }

  void _applySystemChrome(AppThemeMode mode) {
    final p = AppPalette.forMode(mode);
    final iconBrightness = p.isDark ? Brightness.light : Brightness.dark;
    SystemChrome.setSystemUIOverlayStyle(
      SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: iconBrightness,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: iconBrightness,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Rovin',
      locale: AppLocalizations.resolveLocale(_language),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      themeAnimationDuration: const Duration(milliseconds: 180),
      scrollBehavior: const MaterialScrollBehavior().copyWith(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      ),
      debugShowCheckedModeBanner: false,
      theme: AppPalette.buildTheme(_themeMode),
      home: MobileHomeScreen(
        themeMode: _themeMode,
        onThemeModeChanged: _setThemeMode,
        language: _language,
        onLanguageChanged: _setLanguage,
        controller: widget.mobileController,
        updateController: widget.updateController,
      ),
    );
  }
}
