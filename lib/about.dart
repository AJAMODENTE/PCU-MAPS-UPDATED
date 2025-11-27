import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'; // Import for rootBundle

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Blank Page',
      theme: ThemeData(
        primarySwatch: Colors.blue,
      ),
      home: const AboutPage(),
    );
  }
}

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textColor = colorScheme.onSurface;
    final linkStyle = TextStyle(
      color: colorScheme.primary,
      decoration: TextDecoration.underline,
    );
    final avatarBackground = colorScheme.surfaceContainerHighest;
    final defaultTextStyle =
        theme.textTheme.bodyMedium?.copyWith(color: textColor) ?? TextStyle(color: textColor);
    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: AppBar(
        title: const Text('About'),
        centerTitle: true,
      ),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: DefaultTextStyle(
          style: defaultTextStyle,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const SizedBox(height: 20),
              Column(
                children: [
                  Image.asset(
                    'assets/logo.png',
                    height: 100,
                  ),
                  const SizedBox(height: 10),
                ],
              ),
              const Spacer(),
              Column(
                children: [
                  Text(
                    'Developed by:',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: textColor,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _DeveloperTile(
                        name: 'Amodente',
                        imagePath: 'assets/amodente.jpg',
                        avatarBackground: avatarBackground,
                        textStyle: theme.textTheme.bodyMedium?.copyWith(color: textColor),
                      ),
                      _DeveloperTile(
                        name: 'Partoza',
                        imagePath: 'assets/partoza.jpg',
                        avatarBackground: avatarBackground,
                        textStyle: theme.textTheme.bodyMedium?.copyWith(color: textColor),
                      ),
                      _DeveloperTile(
                        name: 'Salviejo',
                        imagePath: 'assets/salviejo.jpg',
                        avatarBackground: avatarBackground,
                        textStyle: theme.textTheme.bodyMedium?.copyWith(color: textColor),
                      ),
                      _DeveloperTile(
                        name: 'Tolentino',
                        imagePath: 'assets/tolentino.jpg',
                        avatarBackground: avatarBackground,
                        textStyle: theme.textTheme.bodyMedium?.copyWith(color: textColor),
                      ),
                    ],
                  ),
                  const SizedBox(height: 30),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      GestureDetector(
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => const TermsPage(),
                            ),
                          );
                        },
                        child: Text('Terms and Condition', style: linkStyle),
                      ),
                      const SizedBox(height: 5),
                      GestureDetector(
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => const PrivacyPolicyPage(),
                            ),
                          );
                        },
                        child: Text('Privacy Policy', style: linkStyle),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }
}

class _DeveloperTile extends StatelessWidget {
  final String name;
  final String imagePath;
  final Color avatarBackground;
  final TextStyle? textStyle;

  const _DeveloperTile({
    required this.name,
    required this.imagePath,
    required this.avatarBackground,
    required this.textStyle,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        CircleAvatar(
          radius: 30,
          backgroundImage: AssetImage(imagePath),
          backgroundColor: avatarBackground,
        ),
        const SizedBox(height: 5),
        Text(name, style: textStyle),
      ],
    );
  }
}

// Terms and Conditions Page
class TermsPage extends StatelessWidget {
  const TermsPage({super.key});

  Future<String> _loadTermsContent() async {
    return await rootBundle.loadString('assets/terms-and-conditions.txt'); // Load asset
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: AppBar(title: const Text('Terms and Condition')),
      body: FutureBuilder<String>(
        future: _loadTermsContent(),
        builder: (context, snapshot) {
          final bodyStyle = theme.textTheme.bodyMedium;
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          } else if (snapshot.hasError) {
            return Center(child: Text('Error loading terms.', style: bodyStyle));
          } else {
            return SingleChildScrollView(
              padding: const EdgeInsets.all(16.0),
              child: Text(snapshot.data ?? '', style: bodyStyle),
            );
          }
        },
      ),
    );
  }
}

// Privacy Policy Page
class PrivacyPolicyPage extends StatelessWidget {
  const PrivacyPolicyPage({super.key});

  Future<String> _loadPrivacyPolicyContent() async {
    return await rootBundle.loadString('assets/privacy-policy.txt'); // Load asset
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: AppBar(title: const Text('Privacy Policy')),
      body: FutureBuilder<String>(
        future: _loadPrivacyPolicyContent(),
        builder: (context, snapshot) {
          final bodyStyle = theme.textTheme.bodyMedium;
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          } else if (snapshot.hasError) {
            return Center(child: Text('Error loading privacy policy.', style: bodyStyle));
          } else {
            return SingleChildScrollView(
              padding: const EdgeInsets.all(16.0),
              child: Text(snapshot.data ?? '', style: bodyStyle),
            );
          }
        },
      ),
    );
  }
}