import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:firebase_core/firebase_core.dart';
import 'firebase_options.dart';
import 'package:lottie/lottie.dart';

import 'events.dart';
import 'maps/campus_map.dart';
import 'augmentedReality.dart';
import 'settings.dart';
import 'about.dart';
import 'rooms.dart'; // Add this import

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  final cameras = await availableCameras();
  runApp(MyApp(cameras: cameras));
}

class MyApp extends StatelessWidget {
  final List<CameraDescription> cameras;

  const MyApp({super.key, required this.cameras});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PCU Maps',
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

  const LocationSearchPage({super.key, required this.cameras});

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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: scaffoldKey,
      endDrawer: _buildDrawer(context),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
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
                                const Text(
                                  'PCU Maps',
                                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: Colors.black),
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
                                icon: Icon(Icons.menu, color: Colors.grey[800]),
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
                              "PCU Maps helps you navigate Philippine Christian University - Dasmariñas with Mapping and AR guidance, so you never get lost again",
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
                                icon: const Icon(Icons.view_in_ar, color: Colors.white),
                                label: const Text('AR', style: TextStyle(color: Colors.white)),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.blue,
                                  padding: const EdgeInsets.symmetric(vertical: 14),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
                                ),
                                onPressed: () {
                                  _navigateToPage(context, AugmentedRealityPage(cameras: widget.cameras));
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
                            icon: Icon(Icons.location_on_outlined, color: Colors.blue[600]),
                            label: Text(
                              'Open Map',
                              style: TextStyle(color: Colors.blue[600], fontWeight: FontWeight.bold),
                            ),
                            style: OutlinedButton.styleFrom(
                              side: BorderSide(color: Colors.blue[600]!),
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
                            ),
                            onPressed: () {
                              _navigateToPage(context, CampusMap());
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
    return Drawer(
      width: MediaQuery.of(context).size.width * 0.6,
      child: Container(
        color: Colors.white, // Set the entire drawer background to white
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            // Increase the height of the Container by adjusting padding and adding more space for the logo
            Container(
              padding: const EdgeInsets.symmetric(vertical: 40.0), // Increased from 24.0 to 40.0
              color: Colors.white,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.only(left: 1.0),
                  child: Image.asset('assets/logo.png', height: 80),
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
              _navigateToPage(context, CampusMap());
            }),
            // Add the new Rooms menu item with door icon
            _buildDrawerItem(context, Icons.meeting_room, 'Rooms', null, () {
              _navigateToPage(context, const RoomsPage());
            }),
            _buildDrawerItem(context, Icons.view_in_ar, 'Augmented Reality', null, () {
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
      ),
    );
  }

  Widget _buildDrawerItem(BuildContext context, IconData icon, String title, [Color? color, VoidCallback? onTap]) {
    return Container(
      color: Colors.white, // Ensure each item has white background
      child: ListTile(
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
      ),
    );
  }
}
