import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:firebase_core/firebase_core.dart';
import 'firebase_options.dart';
import 'package:lottie/lottie.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'events.dart';
import 'screens/offline_map_screen.dart';
// import 'augmentedReality.dart'; // Replaced by native AR renderer via MethodChannel
import 'about.dart';
import 'street_view.dart';
import 'settings.dart';
// Removed: direct AR launch from here; AR is launched inside OfflineMapScreen now
import 'ar_renderer/qr_scanner_page.dart';
import 'services/theme_controller.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  final cameras = await availableCameras();
  final themeController = ThemeController();
  await themeController.load();
  runApp(MyApp(cameras: cameras, themeController: themeController));
}

class MyApp extends StatelessWidget {
  final List<CameraDescription> cameras;

  final ThemeController themeController;

  const MyApp({super.key, required this.cameras, required this.themeController});

  ThemeData _buildLightTheme() {
    final base = ThemeData.light();
    final colorScheme = ColorScheme.fromSeed(seedColor: Colors.blue, brightness: Brightness.light);
    return base.copyWith(
      colorScheme: colorScheme,
      scaffoldBackgroundColor: Colors.white,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.white,
        foregroundColor: Colors.black,
        elevation: 0,
        surfaceTintColor: Colors.white,
      ),
      textTheme: base.textTheme.apply(bodyColor: Colors.black87, displayColor: Colors.black87),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: colorScheme.primary,
          foregroundColor: Colors.white,
        ),
      ),
    );
  }

  ThemeData _buildDarkTheme() {
    final base = ThemeData.dark();
    final colorScheme = ColorScheme.fromSeed(seedColor: Colors.blue, brightness: Brightness.dark);
    return base.copyWith(
      colorScheme: colorScheme,
      scaffoldBackgroundColor: const Color(0xFF121212),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFF121212),
        foregroundColor: Colors.white,
        elevation: 0,
        surfaceTintColor: Color(0xFF121212),
      ),
      cardColor: const Color(0xFF1E1E1E),
      canvasColor: const Color(0xFF121212),
      listTileTheme: const ListTileThemeData(iconColor: Colors.white70, textColor: Colors.white70),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: colorScheme.primary,
          foregroundColor: Colors.white,
        ),
      ),
      textTheme: base.textTheme.apply(bodyColor: Colors.white, displayColor: Colors.white),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: themeController,
      builder: (context, _) {
        return ThemeControllerProvider(
          controller: themeController,
          child: MaterialApp(
            title: 'PCU Maps',
            theme: _buildLightTheme(),
            darkTheme: _buildDarkTheme(),
            themeMode: themeController.mode,
            home: LocationSearchPage(cameras: cameras),
            debugShowCheckedModeBanner: false,
          ),
        );
      },
    );
  }
}

class LocationSearchPage extends StatefulWidget {
  final List<CameraDescription> cameras;

  const LocationSearchPage({super.key, required this.cameras});

  @override
  _LocationSearchPageState createState() => _LocationSearchPageState();
}

// Simple data model for the onboarding slides
class _TutorialSlide {
  final IconData icon;
  final String title;
  final String description;

  const _TutorialSlide({
    required this.icon,
    required this.title,
    required this.description,
  });
}

class _LocationSearchPageState extends State<LocationSearchPage> {
  final GlobalKey<ScaffoldState> scaffoldKey = GlobalKey<ScaffoldState>();
  final FocusNode searchFocusNode = FocusNode();
  static const String _tutorialPrefsKey = 'pcu_maps_seen_tutorial';
  static const String _tutorialVersionKey = 'pcu_maps_tutorial_version';

  @override
  void initState() {
    super.initState();
    _checkFirstRunTutorial();
  }
  Future<void> _openArRenderer() async {
    searchFocusNode.unfocus();
    if (!mounted) return;
    // Open the map; the AR button inside the map will now push AR directly.
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const OfflineMapScreen()),
    );
  }

  @override
  void dispose() {
    searchFocusNode.dispose();
    super.dispose();
  }

  void _navigateToPage(BuildContext context, Widget page) {
    searchFocusNode.unfocus();
    Navigator.push(
      context,
      PageRouteBuilder(
        pageBuilder: (context, animation, secondaryAnimation) => page,
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          const begin = Offset(1.0, 0.0);
          const end = Offset.zero;
          const curve = Curves.easeInOut;
          var tween = Tween(begin: begin, end: end).chain(CurveTween(curve: curve));
          var offsetAnimation = animation.drive(tween);
          return SlideTransition(position: offsetAnimation, child: child);
        },
      ),
    ).then((_) {
      searchFocusNode.unfocus();
    });
  }

  Future<void> _checkFirstRunTutorial() async {
    final prefs = await SharedPreferences.getInstance();
    final hasSeen = prefs.getBool(_tutorialPrefsKey) ?? false;
    final packageInfo = await PackageInfo.fromPlatform();
    final currentVersion = '${packageInfo.version}+${packageInfo.buildNumber}';
    final lastVersion = prefs.getString(_tutorialVersionKey);
    final shouldShow = !hasSeen || lastVersion != currentVersion;
    if (shouldShow && mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _showFirstRunTutorial(currentVersion);
      });
    }
  }

  Future<void> _showFirstRunTutorial(String currentVersion) async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;

    const slides = <_TutorialSlide>[
      _TutorialSlide(
        icon: Icons.map_outlined,
        title: 'Welcome to PCU Maps',
        description: 'Allow access so we can guide you around campus with interactive maps and AR.',
      ),
      _TutorialSlide(
        icon: Icons.search,
        title: 'Find Destinations',
        description: 'Browse buildings or use search, then tap Navigate to plot the best route.',
      ),
      _TutorialSlide(
        icon: Icons.my_location,
        title: 'Track Your Journey',
        description: 'Use Follow Me to keep the map centered on you as you move.',
      ),
      _TutorialSlide(
        icon: Icons.view_in_ar,
        title: 'AR Guidance',
        description: 'Switch to AR Mode and follow the live directional arrow.',
      ),
      _TutorialSlide(
        icon: Icons.celebration,
        title: 'Arrive With Confidence',
        description: 'You\'ll get a clear banner when you reach your destination.',
      ),
    ];

    final controller = PageController();
    var currentIndex = 0;
    final versionLabel = currentVersion.split('+').first;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setState) {
            const accent = Color(0xFF1D7BF6);
            const accentDark = Color(0xFF0C3E93);
            const background = Color(0xFFF2F6FF);
            final theme = Theme.of(context);
            return Dialog.fullscreen(
              backgroundColor: background,
              child: Stack(
                children: [
                  Positioned(
                    top: -140,
                    right: -90,
                    child: Container(
                      width: 280,
                      height: 280,
                      decoration: BoxDecoration(
                        color: accent.withOpacity(0.08),
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: -120,
                    left: -60,
                    child: Container(
                      width: 230,
                      height: 230,
                      decoration: BoxDecoration(
                        color: accentDark.withOpacity(0.07),
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                  SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    "Let's get you around",
                                    style: theme.textTheme.titleMedium?.copyWith(
                                      color: Colors.black87,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Your smart guide through PCU campus',
                                    style: theme.textTheme.bodySmall?.copyWith(color: Colors.black54),
                                  ),
                                ],
                              ),
                              TextButton(
                                onPressed: () => Navigator.of(dialogContext).pop(),
                                style: TextButton.styleFrom(
                                  foregroundColor: accent,
                                  textStyle: const TextStyle(fontWeight: FontWeight.w700),
                                ),
                                child: const Text('Skip'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 24),
                          Expanded(
                            child: Column(
                              children: [
                                Expanded(
                                  child: PageView.builder(
                                    controller: controller,
                                    itemCount: slides.length,
                                    onPageChanged: (index) => setState(() => currentIndex = index),
                                    itemBuilder: (context, index) {
                                      final slide = slides[index];
                                      return Column(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        children: [
                                          Container(
                                            width: double.infinity,
                                            margin: const EdgeInsets.symmetric(horizontal: 12),
                                            padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
                                            decoration: BoxDecoration(
                                              borderRadius: BorderRadius.circular(32),
                                              gradient: const LinearGradient(
                                                colors: [accent, accentDark],
                                                begin: Alignment.topLeft,
                                                end: Alignment.bottomRight,
                                              ),
                                              boxShadow: [
                                                BoxShadow(
                                                  color: accent.withOpacity(0.24),
                                                  offset: const Offset(0, 18),
                                                  blurRadius: 30,
                                                ),
                                              ],
                                            ),
                                            child: Column(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Container(
                                                  padding: const EdgeInsets.all(16),
                                                  decoration: BoxDecoration(
                                                    color: Colors.white.withOpacity(0.22),
                                                    shape: BoxShape.circle,
                                                  ),
                                                  child: Icon(slide.icon, size: 56, color: Colors.white),
                                                ),
                                                const SizedBox(height: 24),
                                                Text(
                                                  slide.title,
                                                  textAlign: TextAlign.center,
                                                  style: theme.textTheme.headlineSmall?.copyWith(
                                                    color: Colors.white,
                                                    fontWeight: FontWeight.w800,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(height: 28),
                                          Padding(
                                            padding: const EdgeInsets.symmetric(horizontal: 12),
                                            child: Text(
                                              slide.description,
                                              textAlign: TextAlign.center,
                                              style: theme.textTheme.bodyLarge?.copyWith(
                                                height: 1.6,
                                                color: Colors.black87,
                                              ),
                                            ),
                                          ),
                                        ],
                                      );
                                    },
                                  ),
                                ),
                                const SizedBox(height: 28),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: List.generate(slides.length, (index) {
                                    final isActive = index == currentIndex;
                                    return AnimatedContainer(
                                      duration: const Duration(milliseconds: 250),
                                      curve: Curves.easeOut,
                                      margin: const EdgeInsets.symmetric(horizontal: 4),
                                      height: 10,
                                      width: isActive ? 26 : 10,
                                      decoration: BoxDecoration(
                                        color: isActive ? accent : accent.withOpacity(0.2),
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                    );
                                  }),
                                ),
                                const SizedBox(height: 28),
                                Row(
                                  children: [
                                    if (currentIndex > 0)
                                      Expanded(
                                        child: OutlinedButton(
                                          onPressed: () => controller.previousPage(
                                            duration: const Duration(milliseconds: 300),
                                            curve: Curves.easeOut,
                                          ),
                                          style: OutlinedButton.styleFrom(
                                            side: BorderSide(color: accent.withOpacity(0.4)),
                                            foregroundColor: accentDark,
                                            padding: const EdgeInsets.symmetric(vertical: 16),
                                            shape: RoundedRectangleBorder(
                                              borderRadius: BorderRadius.circular(16),
                                            ),
                                          ),
                                          child: const Text('Back'),
                                        ),
                                      ),
                                    if (currentIndex > 0) const SizedBox(width: 12),
                                    Expanded(
                                      child: ElevatedButton(
                                        onPressed: () {
                                          if (currentIndex == slides.length - 1) {
                                            Navigator.of(dialogContext).pop();
                                          } else {
                                            controller.nextPage(
                                              duration: const Duration(milliseconds: 320),
                                              curve: Curves.easeOut,
                                            );
                                          }
                                        },
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: accent,
                                          foregroundColor: Colors.white,
                                          padding: const EdgeInsets.symmetric(vertical: 16),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(16),
                                          ),
                                          elevation: 0,
                                        ),
                                        child: Text(
                                          currentIndex == slides.length - 1 ? 'Start Exploring' : 'Next',
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 18),
                                Text(
                                  'PCU Maps $versionLabel',
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    color: Colors.black45,
                                    letterSpacing: 0.3,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );

    controller.dispose();
    await prefs.setBool(_tutorialPrefsKey, true);
    await prefs.setString(_tutorialVersionKey, currentVersion);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: scaffoldKey,
      endDrawer: _buildDrawer(context),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final theme = Theme.of(context);
            final onSurface = theme.colorScheme.onSurface;
            final headerStyle = theme.textTheme.headlineSmall?.copyWith(
                  color: onSurface,
                  fontWeight: FontWeight.bold,
                ) ??
                TextStyle(
                  color: onSurface,
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                );
            return SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: IntrinsicHeight(
                  child: Column(
                    children: [
                      // Header
                      Stack(
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 16.0),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Image.asset('assets/small_logo.png', height: 40),
                                const SizedBox(width: 8),
                                Text(
                                  'PCU Maps',
                                  style: headerStyle,
                                ),
                              ],
                            ),
                          ),
                          Positioned(
                            right: 16.0,
                            // Adjusted to align vertically with the logo
                            top: 12.0, // Reduced to move the menu icon up to align with logo
                            child: Container(
                              padding: EdgeInsets.zero,
                              child: IconButton(
                                icon: Icon(Icons.menu, color: onSurface.withOpacity(0.85)),
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(),
                                onPressed: () {
                                  scaffoldKey.currentState?.openEndDrawer();
                                },
                              ),
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 30),

                      // Lottie animation
                      Lottie.asset(
                        'assets/animations/animation1.json',
                        width: 350,
                        height: 300,
                        repeat: true,
                      ),

                      // Intro text
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 40.0, vertical: 12.0),
                        child: Column(
                          children: [
                            Text(
                              "Explore your campus with ease",
                              style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                              textAlign: TextAlign.center,
                            ),
                            SizedBox(height: 8),
                            Text(
                              "PCU Maps helps you navigate Philippine Christian University - Dasmariñas with Mapping and AR guidance, so you'll never get lost again",
                              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),

                      const Spacer(),

                      // Action buttons
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16.0),
                        child: Row(
                          children: [
                            Expanded(
                              child: ElevatedButton.icon(
                                icon: const Icon(Icons.map, color: Colors.white),
                                label: const Text('Maps', style: TextStyle(color: Colors.white)),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.blue,
                                  padding: const EdgeInsets.symmetric(vertical: 14),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
                                ),
                                onPressed: () {
                                  _navigateToPage(context, const OfflineMapScreen());
                                },
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: ElevatedButton.icon(
                                icon: const Icon(Icons.event, color: Colors.white),
                                label: const Text('Events', style: TextStyle(color: Colors.white)),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.blue,
                                  padding: const EdgeInsets.symmetric(vertical: 14),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
                                ),
                                onPressed: () {
                                  _navigateToPage(context, const EventsPage());
                                },
                              ),
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 12),

                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16.0),
                        child: SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            icon: Icon(Icons.qr_code_scanner, color: const Color(0xFF1E88E5)),
                            label: Text(
                              'Scan Indoor QR',
                              style: TextStyle(color: Colors.blue[600], fontWeight: FontWeight.bold),
                            ),
                            style: OutlinedButton.styleFrom(
                              side: BorderSide(color: Colors.blue[600]!),
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
                            ),
                            onPressed: () {
                              _navigateToPage(context, const ArQrScanAndSearchPage());
                            },
                          ),
                        ),
                      ),

                      const SizedBox(height: 30), // Kept consistent with the top spacing
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildDrawer(BuildContext context) {
    final theme = Theme.of(context);
    final surfaceColor = theme.colorScheme.surface;
    return Drawer(
      width: MediaQuery.of(context).size.width * 0.6,
      child: Container(
        color: surfaceColor,
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            // Increase the height of the Container by adjusting padding and adding more space for the logo
            Container(
              padding: const EdgeInsets.symmetric(vertical: 40.0), // Increased from 24.0 to 40.0
              color: surfaceColor,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.only(left: 1.0),
                  child: Image.asset('assets/logo.png', height: 80),
                ),
              ),
            ),
            _buildDrawerItem(context, Icons.home, 'Home', Colors.blue, () {
              final controller = ThemeControllerProvider.of(context);
              _navigateToPage(
                context,
                MyApp(cameras: widget.cameras, themeController: controller),
              );
            }),
            _buildDrawerItem(context, Icons.event_note, 'Events', null, () {
              _navigateToPage(context, const EventsPage());
            }),
            _buildDrawerItem(context, Icons.navigation, 'Navigation', null, () {
              _navigateToPage(context, const OfflineMapScreen());
            }),
            // Street View module entry
            _buildDrawerItem(context, Icons.streetview, 'Street View', null, () {
              _navigateToPage(context, const StreetViewPage());
            }),
            _buildDrawerItem(context, Icons.view_in_ar, 'Augmented Reality', null, () {
              _openArRenderer();
            }),
            _buildDrawerItem(context, Icons.settings, 'Settings', null, () {
              _navigateToPage(context, const SettingsPage());
            }),
            _buildDrawerItem(context, Icons.info, 'About', null, () {
              _navigateToPage(context, const AboutPage());
            }),
          ],
        ),
      ),
    );
  }

  Widget _buildDrawerItem(BuildContext context, IconData icon, String title, [Color? color, VoidCallback? onTap]) {
    final theme = Theme.of(context);
    final defaultIconColor = color ?? theme.colorScheme.onSurface.withOpacity(0.7);
    final defaultTextColor = color ?? theme.colorScheme.onSurface;
    return Container(
      color: theme.colorScheme.surface,
      child: ListTile(
        leading: Icon(icon, color: defaultIconColor),
        title: Text(
          title,
          style: TextStyle(
            color: defaultTextColor,
            fontWeight: color != null ? FontWeight.w600 : FontWeight.normal,
          ),
        ),
        onTap: () {
          Navigator.pop(context);
          if (onTap != null) onTap();
        },
      ),
    );
  }
}