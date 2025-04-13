import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
// Import the respective pages
import 'events.dart';
import 'navigation.dart';
import 'augmentedReality.dart';
import 'settings.dart';
import 'about.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final cameras = await availableCameras();
  runApp(MyApp(cameras: cameras));
}

class MyApp extends StatelessWidget {
  final List<CameraDescription> cameras;

  const MyApp({Key? key, required this.cameras}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ECU Maps',
      theme: ThemeData(
        primarySwatch: Colors.blue,
        scaffoldBackgroundColor: Colors.white,
      ),
      home: LocationSearchPage(cameras: cameras),
      debugShowCheckedModeBanner: false,
    );
  }
}

class LocationSearchPage extends StatefulWidget {
  final List<CameraDescription> cameras;

  const LocationSearchPage({Key? key, required this.cameras}) : super(key: key);

  @override
  _LocationSearchPageState createState() => _LocationSearchPageState();
}

class _LocationSearchPageState extends State<LocationSearchPage> {
  final GlobalKey<ScaffoldState> scaffoldKey = GlobalKey<ScaffoldState>();
  final FocusNode searchFocusNode = FocusNode();

  @override
  void dispose() {
    searchFocusNode.dispose();
    super.dispose();
  }

  void _navigateToPage(BuildContext context, Widget page) {
    // Close the keyboard and remove focus before navigating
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
      // Ensure the keyboard is closed and focus is removed when returning
      searchFocusNode.unfocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: scaffoldKey,
      endDrawer: _buildDrawer(context),
      body: SafeArea(
        child: Column(
          children: [
            Stack(
              children: [
                // Logo and title centered
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Image.asset(
                        'assets/small_logo.png', // Change this path as needed
                        height: 40,
                      ),
                      const SizedBox(width: 8),
                      const Text(
                        'PCU Maps',
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                          color: Colors.black,
                        ),
                      ),
                    ],
                  ),
                ),
                // Hamburger menu at the top-right
                Positioned(
                  right: 16.0,
                  top: 8.0,
                  child: IconButton(
                    icon: Icon(Icons.menu, color: Colors.grey[800]),
                    onPressed: () {
                      scaffoldKey.currentState?.openEndDrawer();
                    },
                  ),
                ),
              ],
            ),

            // Search bar
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.grey[100],
                  borderRadius: BorderRadius.circular(50),
                ),
                child: Row(
                  children: [
                    const SizedBox(width: 16),
                    Icon(Icons.search, color: Colors.grey[600]),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        focusNode: searchFocusNode, // Attach the FocusNode
                        decoration: InputDecoration(
                          hintText: 'Search Location',
                          hintStyle: TextStyle(color: Colors.grey[500]),
                          border: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(vertical: 15),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            const Spacer(),

            // Bottom buttons
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16.0),
              child: Row(
                children: [
                  // AR Button
                  Expanded(
                    child: ElevatedButton.icon(
                      icon: const Icon(Icons.view_in_ar, color: Colors.white),
                      label: const Text(
                        'AR',
                        style: TextStyle(color: Colors.white),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.blue,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(30),
                        ),
                      ),
                      onPressed: () {
                        _navigateToPage(context, AugmentedRealityPage(cameras: widget.cameras));
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  // Events Button
                  Expanded(
                    child: ElevatedButton.icon(
                      icon: const Icon(Icons.event, color: Colors.white),
                      label: const Text(
                        'Events',
                        style: TextStyle(color: Colors.white),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.blue,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(30),
                        ),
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

            // Open Map Button
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16.0),
              child: SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  icon: Icon(Icons.location_on_outlined, color: Colors.blue[600]),
                  label: Text(
                    'Open Map',
                    style: TextStyle(
                      color: Colors.blue[600],
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: Colors.blue[600]!),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(30),
                    ),
                  ),
                  onPressed: () {
                    _navigateToPage(context, NavigationPage());
                  },
                ),
              ),
            ),

            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }

  Widget _buildDrawer(BuildContext context) {
    return Drawer(
      width: MediaQuery.of(context).size.width * 0.6, // Set drawer width to 60% of the screen
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          DrawerHeader(
            decoration: const BoxDecoration(
              color: Colors.white,
            ),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.only(left: 1.0),
                child: Image.asset(
                  'assets/logo.png',
                  height: 80,
                ),
              ),
            ),
          ),
          _buildDrawerItem(context, Icons.home, 'Home', Colors.blue, () {
            _navigateToPage(context, MyApp(cameras: widget.cameras));
          }),
          _buildDrawerItem(context, Icons.event_note, 'Events', null, () {
            _navigateToPage(context, const EventsPage());
          }),
          _buildDrawerItem(context, Icons.navigation, 'Navigation', null, () {
            _navigateToPage(context, NavigationPage());
          }),
          _buildDrawerItem(context, Icons.view_in_ar, 'Augmented reality', null, () {
            _navigateToPage(context, AugmentedRealityPage(cameras: widget.cameras));
          }),
          _buildDrawerItem(context, Icons.settings, 'Settings', null, () {
            _navigateToPage(context, SettingsPage());
          }),
          _buildDrawerItem(context, Icons.info, 'About', null, () {
            _navigateToPage(context, const AboutPage());
          }),
        ],
      ),
    );
  }

  Widget _buildDrawerItem(BuildContext context, IconData icon, String title, [Color? color, VoidCallback? onTap]) {
    return ListTile(
      leading: Icon(icon, color: color ?? Colors.black54),
      title: Text(
        title,
        style: TextStyle(
          color: color ?? Colors.black87,
          fontWeight: color != null ? FontWeight.w500 : FontWeight.normal,
        ),
      ),
      onTap: () {
        Navigator.pop(context);
        if (onTap != null) onTap();
      },
    );
  }
}