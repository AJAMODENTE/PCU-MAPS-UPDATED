import 'package:flutter/material.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Events',
      theme: ThemeData(
        primarySwatch: Colors.blue,
      ),
      home: const EventsPage(),
      debugShowCheckedModeBanner: false,
    );
  }
}

class CollegePage extends StatelessWidget {
  const CollegePage({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('College Page'),
      ),
      body: const Center(
        child: Text('Welcome to the College Page'),
      ),
    );
  }
}

class SHSPage extends StatelessWidget {
  const SHSPage({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Senior High School Page'),
      ),
      body: const Center(
        child: Text('Welcome to the Senior High School Page'),
      ),
    );
  }
}

class JHSPage extends StatelessWidget {
  const JHSPage({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Junior High School Page'),
      ),
      body: const Center(
        child: Text('Welcome to the Junior High School Page'),
      ),
    );
  }
}

class EventsPage extends StatelessWidget {
  const EventsPage({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            backgroundColor: Colors.white,
            elevation: 0,
            pinned: true, // Keeps the AppBar visible while scrolling
            centerTitle: true,
            title: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Image.asset(
                  'assets/small_logo.png',
                  height: 40,
                  errorBuilder: (context, error, stackTrace) => Container(
                    height: 40,
                    width: 40,
                    decoration: const BoxDecoration(
                      color: Colors.blue,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.waves, color: Colors.white),
                  ),
                ),
                const SizedBox(width: 8),
                const Text(
                  'EVENTS',
                  style: TextStyle(
                    color: Colors.black,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
          SliverList(
            delegate: SliverChildListDelegate(
              [
                Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // School Category Buttons
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          _buildSchoolCategoryButton(
                            context,
                            'College',
                            'assets/college_logo.png',
                            () {
                              Navigator.push(context, MaterialPageRoute(builder: (context) => const CollegePage()));
                            },
                          ),
                          _buildSchoolCategoryButton(
                            context,
                            'SHS',
                            'assets/shs_logo.png',
                            () {
                              Navigator.push(context, MaterialPageRoute(builder: (context) => const SHSPage()));
                            },
                          ),
                          _buildSchoolCategoryButton(
                            context,
                            'JHS',
                            'assets/jhs_logo.png',
                            () {
                              Navigator.push(context, MaterialPageRoute(builder: (context) => const JHSPage()));
                            },
                          ),
                        ],
                      ),

                      const SizedBox(height: 24),

                      // Incoming Events header
                      const Text(
                        'Incoming Events',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),

                      const SizedBox(height: 16),

                      // Event Cards
                      ...List.generate(5, (index) {
                        return Column(
                          children: [
                            _buildEventCard(
                              title: 'Intramurals 2025 ${index + 1}',
                              category: 'Senior Highschool ${index + 1}',
                              imagePath: 'assets/event_image_${index + 1}.png',
                              description: '𝙒𝙝𝙤 𝙬𝙞𝙡𝙡 𝙘𝙤𝙣𝙦𝙪𝙚𝙧 𝙩𝙝𝙚 𝙘𝙧𝙤𝙬𝙙? 𝙒𝙝𝙤 𝙬𝙞𝙡𝙡 𝙩𝙖𝙠𝙚 𝙩𝙝𝙚 𝙩𝙧𝙞𝙪𝙢𝙥𝙝? 𝙒𝙝𝙤 𝙬𝙞𝙡𝙡 𝙡𝙚𝙖𝙫𝙚 𝙖 𝙡𝙚𝙜𝙖𝙘𝙮?.',
                              logoPath: 'assets/event_logo_${index + 1}.png',
                              backgroundColor: Colors.grey.shade100,
                            ),
                            const SizedBox(height: 16),
                          ],
                        );
                      }),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSchoolCategoryButton(BuildContext context, String name, String imagePath, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          Container(
            height: 60,
            width: 60,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: Colors.blue,
                width: 2,
              ),
              image: DecorationImage(
                image: AssetImage(imagePath),
                fit: BoxFit.cover,
                onError: (exception, stackTrace) => const Placeholder(),
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(30),
              child: Image.asset(
                imagePath,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) => Container(
                  decoration: BoxDecoration(
                    color: Colors.blue.shade200,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.school, color: Colors.white, size: 30),
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            name,
            style: const TextStyle(
              color: Colors.black,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEventCard({
    required String title,
    required String category,
    required String imagePath,
    required String description,
    required String logoPath,
    required Color backgroundColor,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(10),
        boxShadow: [
          BoxShadow(
            color: Colors.grey.withOpacity(0.3),
            spreadRadius: 1,
            blurRadius: 3,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Event Header with Logo
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: Row(
              children: [
                Container(
                  height: 30,
                  width: 30,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    image: DecorationImage(
                      image: AssetImage(logoPath),
                      fit: BoxFit.cover,
                      onError: (exception, stackTrace) => const Icon(
                        Icons.image_not_supported,
                        color: Colors.grey,
                        size: 20,
                      ),
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(15),
                    child: Image.asset(
                      logoPath,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) => Container(
                        decoration: BoxDecoration(
                          color: Colors.blue.shade200,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.school, color: Colors.white, size: 15),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      category,
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.grey.shade700,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // Event Image
          Image.asset(
            imagePath,
            width: double.infinity,
            height: 150,
            fit: BoxFit.cover,
            errorBuilder: (context, error, stackTrace) => Container(
              width: double.infinity,
              height: 150,
              color: Colors.grey.shade300,
              child: const Center(
                child: Icon(Icons.image_not_supported, size: 50, color: Colors.grey),
              ),
            ),
          ),

          // Event Description
          Padding(
            padding: const EdgeInsets.all(12.0),
            child: Text(
              description,
              style: const TextStyle(fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}