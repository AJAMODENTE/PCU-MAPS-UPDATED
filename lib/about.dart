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
  const AboutPage({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        title: const Text('About', style: TextStyle(color: Colors.black)),
        centerTitle: true,
        iconTheme: const IconThemeData(color: Colors.black),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            const SizedBox(height: 20),
            // Logo and Title
            Column(
              children: [
                Image.asset(
                  'assets/logo.png', // Replace with your logo image path
                  height: 100, // Increased size
                ),
                const SizedBox(height: 10),
              ],
            ),
            const Spacer(),
            // Developed By Section
            Column(
              children: [
                const Text(
                  'Developed by:',
                  style: TextStyle(
                    color: Colors.black,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    Column(
                      children: [
                        CircleAvatar(
                          radius: 30,
                          backgroundImage: const AssetImage('assets/amodente.jpg'), // Replace with Amodente's image path
                          backgroundColor: Colors.grey.shade300,
                        ),
                        const SizedBox(height: 5),
                        const Text(
                          'Amodente',
                          style: TextStyle(color: Colors.black, fontSize: 14),
                        ),
                      ],
                    ),
                    Column(
                      children: [
                        CircleAvatar(
                          radius: 30,
                          backgroundImage: const AssetImage('assets/partoza.jpg'), // Replace with Partoza's image path
                          backgroundColor: Colors.grey.shade300,
                        ),
                        const SizedBox(height: 5),
                        const Text(
                          'Partoza',
                          style: TextStyle(color: Colors.black, fontSize: 14),
                        ),
                      ],
                    ),
                    Column(
                      children: [
                        CircleAvatar(
                          radius: 30,
                          backgroundImage: const AssetImage('assets/salviejo.jpg'), // Replace with Salviejo's image path
                          backgroundColor: Colors.grey.shade300,
                        ),
                        const SizedBox(height: 5),
                        const Text(
                          'Salviejo',
                          style: TextStyle(color: Colors.black, fontSize: 14),
                        ),
                      ],
                    ),
                    Column(
                      children: [
                        CircleAvatar(
                          radius: 30,
                          backgroundImage: const AssetImage('assets/tolentino.jpg'), // Replace with Tolentino's image path
                          backgroundColor: Colors.grey.shade300,
                        ),
                        const SizedBox(height: 5),
                        const Text(
                          'Tolentino',
                          style: TextStyle(color: Colors.black, fontSize: 14),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 30),
                // Terms and Conditions and Privacy Policy Links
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
                      child: const Text(
                        'Terms and Condition',
                        style: TextStyle(
                          color: Colors.blue,
                          fontSize: 16,
                          decoration: TextDecoration.underline,
                        ),
                      ),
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
                      child: const Text(
                        'Privacy Policy',
                        style: TextStyle(
                          color: Colors.blue,
                          fontSize: 16,
                          decoration: TextDecoration.underline,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }
}

// Terms and Conditions Page
class TermsPage extends StatelessWidget {
  const TermsPage({Key? key}) : super(key: key);

  Future<String> _loadTermsContent() async {
    return await rootBundle.loadString('assets/terms-and-conditions.txt'); // Load asset
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Terms and Condition'),
      ),
      body: FutureBuilder<String>(
        future: _loadTermsContent(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          } else if (snapshot.hasError) {
            return const Center(child: Text('Error loading terms.'));
          } else {
            return SingleChildScrollView(
              padding: const EdgeInsets.all(16.0),
              child: Text(snapshot.data ?? ''),
            );
          }
        },
      ),
    );
  }
}

// Privacy Policy Page
class PrivacyPolicyPage extends StatelessWidget {
  const PrivacyPolicyPage({Key? key}) : super(key: key);

  Future<String> _loadPrivacyPolicyContent() async {
    return await rootBundle.loadString('assets/privacy-policy.txt'); // Load asset
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Privacy Policy'),
      ),
      body: FutureBuilder<String>(
        future: _loadPrivacyPolicyContent(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          } else if (snapshot.hasError) {
            return const Center(child: Text('Error loading privacy policy.'));
          } else {
            return SingleChildScrollView(
              padding: const EdgeInsets.all(16.0),
              child: Text(snapshot.data ?? ''),
            );
          }
        },
      ),
    );
  }
}