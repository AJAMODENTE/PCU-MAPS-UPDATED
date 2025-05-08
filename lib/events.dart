import 'package:flutter/material.dart';
import 'package:firebase_database/firebase_database.dart';


class EventsPage extends StatefulWidget {
  const EventsPage({super.key});

  @override
  State<EventsPage> createState() => _EventsPageState();
}

class _EventsPageState extends State<EventsPage> {
  final DatabaseReference _eventsRef = FirebaseDatabase.instance.ref('events');

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Events'),
        backgroundColor: Colors.white,
      ),
      body: StreamBuilder<DatabaseEvent>(
        stream: _eventsRef.onValue,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          if (snapshot.hasError) {
            return Center(child: Text('Error: ${snapshot.error}'));
          }

          if (!snapshot.hasData || snapshot.data!.snapshot.value == null) {
            return const Center(child: Text('No events found.'));
          }

          final data = snapshot.data!.snapshot.value as Map;
          final eventsList = data.entries.toList();

          return ListView.builder(
            itemCount: eventsList.length,
            padding: const EdgeInsets.all(10),
            itemBuilder: (context, index) {
              final event = eventsList[index].value as Map;

              final title = event['event_title'] ?? 'No Title';
              final description = event['event_description'] ?? 'No Description';
              final date = event['selected_date'] ?? 'No Date';
              final startTime = event['start_time'] ?? 'Start?';
              final endTime = event['end_time'] ?? 'End?';
              final department = event['department'] ?? 'Dept?';
              final course = event['course'] ?? 'Course?';

              return Card(
                elevation: 3,
                margin: const EdgeInsets.only(bottom: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text('📅 Date: $date'),
                      Text('⏰ Time: $startTime - $endTime'),
                      Text('🏢 Department: $department'),
                      Text('🎓 Course: $course'),
                      const SizedBox(height: 10),
                      Text(
                        description,
                        style: const TextStyle(fontSize: 16),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
