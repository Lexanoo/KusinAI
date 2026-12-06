import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'data/models.dart';
import 'data/recipe_store.dart';
import 'logic/appearance.dart';
import 'logic/auth.dart';
import 'logic/cloud.dart';
import 'logic/cooking_session.dart';
import 'logic/lang.dart';
import 'logic/notify.dart';
import 'logic/updates.dart';
import 'logic/voice.dart';
import 'screens/ai_cooking_screen.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/recipe_detail_screen.dart';
import 'screens/search_screen.dart';
import 'screens/top_charts_screen.dart';
import 'screens/saved_recipes_screen.dart';
import 'screens/splash_screen.dart';
import 'theme.dart';
import 'widgets/bottom_nav.dart';
import 'widgets/ui.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  runApp(const KusinAIApp());
}

class KusinAIApp extends StatelessWidget {
  const KusinAIApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: appearance,
      builder: (context, mode, _) => MaterialApp(
        title: 'KusinAI',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Palette.light),
        darkTheme: buildTheme(Palette.dark),
        themeMode: mode,
        // Respect the phone's text-size setting, within limits the layouts are built for
        builder: (context, child) => MediaQuery.withClampedTextScaling(minScaleFactor: 0.9, maxScaleFactor: 1.15, child: child!),
        home: const AppShell(),
      ),
    );
  }
}

enum Screen { splash, login, home, search, topCharts, recipeDetail, ai, saved, profile }

/// The bottom bar's tabs, left to right.
const _tabOrder = [Screen.home, Screen.search, Screen.ai, Screen.saved, Screen.profile];
final _tabScreens = _tabOrder.toSet();

/// How each screen enters, matching the design prototype's transitions.
enum _Enter { fade, zoom, left, right, up, tabFromLeft, tabFromRight }

const _enter = {
  Screen.splash: _Enter.fade,
  Screen.login: _Enter.zoom,
  Screen.home: _Enter.left,
  Screen.search: _Enter.right,
  Screen.topCharts: _Enter.right,
  Screen.recipeDetail: _Enter.right,
  Screen.ai: _Enter.up,
  Screen.saved: _Enter.right,
  Screen.profile: _Enter.right,
};

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with WidgetsBindingObserver {
  Screen _screen = Screen.splash;
  Recipe? _selectedRecipe;
  Recipe? _cookingRecipe;
  /// Saved recipes, kept per account on this phone (and in the cloud).
  List<String> _savedIds = [];

  String get _account => auth.user?.email ?? 'guest';

  void _loadSaved() => setState(() => _savedIds = Prefs.savedRecipes(_account));

  /// The recipe list for whoever is signed in: cached cloud recipes and their AI recipes now, then
  /// a fresh download.
  void _loadRecipes() {
    RecipeStore.load(_account);
    Cloud.loadRecipes();
  }

  void _onRecipes() {
    if (mounted) setState(() {});
  }
  Screen _prevScreen = Screen.home;

  @override
  void initState() {
    super.initState();
    // Settings, sign-in and device voices load while the splash screen plays
    _prefsReady = Prefs.load()
      ..then((_) {
        loadAppearance();
        initVoices();
        CookingSession.instance.load();
      });
    initNotifications();
    _authReady = auth.init();
    // The account's data from other phones: saved recipes here; other screens read Prefs as they build
    Cloud.changes.addListener(_loadSaved);
    RecipeStore.changes.addListener(_onRecipes);
    WidgetsBinding.instance.addObserver(this);
  }

  /// Back in the app: a cloud sync that failed earlier (offline at launch) gets another go.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _screen != Screen.splash && _screen != Screen.login) Cloud.syncIfNeeded();
  }

  @override
  void dispose() {
    Cloud.changes.removeListener(_loadSaved);
    RecipeStore.changes.removeListener(_onRecipes);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  late final Future<void> _authReady;
  late final Future<void> _prefsReady;

  /// After the splash: straight to Home if they're still signed in from last time.
  void _afterSplash() => Future.wait([_authReady, _prefsReady]).then((_) async {
        // Without "Remember me", last time's sign-in doesn't carry over
        if (auth.user != null && !Prefs.rememberMe) await auth.signOut();
        // Confirmed their email since last time? (Otherwise Login shows the "Verify your email" step.)
        if (needsEmailVerification(auth.user)) await auth.refreshVerified();
        final signedIn = auth.user != null && !needsEmailVerification(auth.user);
        RecipeStore.load(_account);
        CookingSession.instance.reloadForAccount();
        if (!mounted) return;
        _loadSaved();
        signedIn ? Cloud.sync() : Cloud.loadRecipes();
        _navigate(signedIn ? Screen.home : Screen.login);
        // A newer version on the KusinAI website? Offered once the first screen is up
        checkForUpdate(context);
      });

  /// Where Home and Saved were scrolled to (and Home's filters), kept while you move between screens.
  /// A new sign-in starts fresh, at the top.
  PageStorageBucket _scrollMemory = PageStorageBucket();

  Future<void> _logout() async {
    await auth.signOut();
    Cloud.isAdmin.value = false;
    _loadRecipes();
    CookingSession.instance.reloadForAccount();
    _scrollMemory = PageStorageBucket();
    if (mounted) _navigate(Screen.login);
  }

  /// The screen shown before this one, for the tab-to-tab slide direction.
  Screen _cameFrom = Screen.splash;

  void _navigate(Screen to, [Screen? from]) => setState(() {
        if (from != null) _prevScreen = from;
        if (to != _screen) _cameFrom = _screen;
        _screen = to;
      });

  /// Between two tabs the new screen slides in from the side its tab is on; otherwise each screen's own entrance.
  _Enter get _entrance {
    final to = _tabOrder.indexOf(_screen), from = _tabOrder.indexOf(_cameFrom);
    if (to < 0 || from < 0 || to == from) return _enter[_screen]!;
    return to > from ? _Enter.tabFromRight : _Enter.tabFromLeft;
  }

  void _recipeSelect(Recipe recipe) {
    _selectedRecipe = recipe;
    _navigate(Screen.recipeDetail, _screen);
  }

  /// An AI recipe they just had written is kept (on this phone and in their account) once they save or cook it.
  void _keepIfAi(Recipe? recipe) {
    if (recipe == null || !recipe.isAi || RecipeStore.byId(recipe.id) != null) return;
    RecipeStore.keep(recipe);
    Cloud.saveMyRecipe(recipe);
  }

  void _startCooking(Recipe recipe) {
    _keepIfAi(recipe);
    _cookingRecipe = recipe;
    _navigate(Screen.ai, Screen.recipeDetail);
  }

  void _toggleSave(String id) {
    final save = !_savedIds.contains(id);
    if (save && _selectedRecipe?.id == id) _keepIfAi(_selectedRecipe);
    setState(() => _savedIds = save ? [..._savedIds, id] : _savedIds.where((x) => x != id).toList());
    Prefs.setSavedRecipes(_account, _savedIds);
    Cloud.setSaved(id, save);
  }

  void _navNavigate(String tab) {
    if (tab == 'ai') {
      _cookingRecipe = null;
      _navigate(Screen.ai);
    } else {
      _navigate(switch (tab) { 'home' => Screen.home, 'search' => Screen.search, 'charts' => Screen.topCharts, 'saved' => Screen.saved, _ => Screen.profile });
    }
  }

  /// Leaving AI Cooking mode (✕ or back) goes Home; a started dish waits there under "Continue cooking".
  void _leaveCooking() {
    _cookingRecipe = null;
    _navigate(Screen.home);
  }

  /// "Continue cooking" on Home: back into AI Cooking mode with the saved dish.
  void _resumeCooking() {
    _cookingRecipe = CookingSession.instance.state?.recipe;
    _navigate(Screen.ai, Screen.home);
  }

  /// Android back follows each screen's own back arrow; from Home or Login it leaves the app.
  void _onBack() {
    if (BackInterceptors.handle()) return;
    switch (_screen) {
      case Screen.recipeDetail:
        _navigate(_prevScreen);
      case Screen.ai:
        _leaveCooking();
      case Screen.search || Screen.topCharts || Screen.saved || Screen.profile:
        _navigate(Screen.home);
      default:
        SystemNavigator.pop();
    }
  }

  String get _tabId => switch (_screen) { Screen.search => 'search', Screen.ai => 'ai', Screen.saved => 'saved', Screen.profile => 'profile', _ => 'home' };

  Widget _page() => switch (_screen) {
        Screen.splash => SplashScreen(onFinish: _afterSplash),
        Screen.login => LoginScreen(onLogin: () {
            RecipeStore.load(_account);
            CookingSession.instance.reloadForAccount();
            _loadSaved();
            Cloud.sync();
            _scrollMemory = PageStorageBucket();
            _navigate(Screen.home);
          }),
        Screen.home => HomeScreen(onRecipeSelect: _recipeSelect, onNavigate: _navNavigate, savedIds: _savedIds, onToggleSave: _toggleSave, onResumeCooking: _resumeCooking),
        Screen.recipeDetail => RecipeDetailScreen(
            recipe: _selectedRecipe!,
            onBack: () => _navigate(_prevScreen),
            onStartCooking: _startCooking,
            isSaved: _savedIds.contains(_selectedRecipe!.id),
            onToggleSave: _toggleSave,
          ),
        Screen.ai => AICookingScreen(
            recipe: _cookingRecipe,
            onBack: _leaveCooking,
            onSeeBadges: () {
              _cookingRecipe = null;
              _navigate(Screen.profile);
            },
          ),
        Screen.search => SearchScreen(onRecipeSelect: _recipeSelect, savedIds: _savedIds, onToggleSave: _toggleSave),
        Screen.topCharts => TopChartsScreen(onBack: () => _navigate(Screen.home), savedIds: _savedIds, onToggleSave: _toggleSave, onRecipeSelect: _recipeSelect),
        Screen.saved => SavedRecipesScreen(onBack: () => _navigate(Screen.home), savedIds: _savedIds, onToggleSave: _toggleSave, onRecipeSelect: _recipeSelect),
        Screen.profile => ProfileScreen(onBack: () => _navigate(Screen.home), onLogout: _logout, savedCount: _savedIds.length),
      };

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    // The keyboard: every screen but the AI stage (which lifts its own input bar) ends above it, so the
    // field being typed in scrolls into view; the tab bar steps aside while typing
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    // Light status-bar icons over the red headers and the dark AI stage
    final bars = (p.isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.light.copyWith(systemNavigationBarIconBrightness: Brightness.dark));
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: bars.copyWith(statusBarColor: Colors.transparent, systemNavigationBarColor: Colors.transparent),
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _onBack();
        },
        child: Scaffold(
          backgroundColor: _screen == Screen.ai ? Brand.stage : p.bg,
          resizeToAvoidBottomInset: false,
          body: Stack(children: [
            Positioned.fill(
              bottom: _screen == Screen.ai ? 0 : keyboard,
              child: _ScreenTransition(
                key: ValueKey(_screen == Screen.recipeDetail ? 'detail-${_selectedRecipe?.id}' : _screen.name),
                kind: _entrance,
                child: PageStorage(bucket: _scrollMemory, child: _page()),
              ),
            ),
            if (_tabScreens.contains(_screen) && keyboard == 0) Positioned(left: 0, right: 0, bottom: 0, child: BottomNav(active: _tabId, onNavigate: _navNavigate)),
          ]),
        ),
      ),
    );
  }
}

class _ScreenTransition extends StatefulWidget {
  const _ScreenTransition({super.key, required this.kind, required this.child});

  final _Enter kind;
  final Widget child;

  @override
  State<_ScreenTransition> createState() => _ScreenTransitionState();
}

class _ScreenTransitionState extends State<_ScreenTransition> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: Duration(milliseconds: widget.kind == _Enter.right ? 350 : 300))..forward();
  late final Animation<double> _p = CurvedAnimation(parent: _c, curve: const Cubic(0.4, 0, 0.2, 1));

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return AnimatedBuilder(
      animation: _p,
      child: widget.child,
      builder: (context, child) {
        final v = _p.value;
        final from = 1 - v;
        Widget out = switch (widget.kind) {
          _Enter.right => Transform.translate(offset: Offset(width * from, 0), child: child),
          _Enter.left => Transform.translate(offset: Offset(-30 * from, 0), child: child),
          _Enter.up => Transform.translate(offset: Offset(0, 40 * from), child: child),
          _Enter.tabFromRight => Transform.translate(offset: Offset(width * 0.25 * from, 0), child: child),
          _Enter.tabFromLeft => Transform.translate(offset: Offset(-width * 0.25 * from, 0), child: child),
          _Enter.zoom => Transform.scale(scale: 0.96 + 0.04 * v, child: child),
          _Enter.fade => child!,
        };
        if (widget.kind != _Enter.right) out = Opacity(opacity: v, child: out);
        return out;
      },
    );
  }
}
