import 'package:flutter/material.dart';

import 'services/theme_controller.dart';

void main() {
  runApp(MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Settings Page',
      home: SettingsPage(),
    );
  }
}

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  static const Map<ThemeMode, String> _modeToLabel = {
    ThemeMode.light: 'Light Mode',
    ThemeMode.dark: 'Dark Mode',
    ThemeMode.system: 'System Default',
  };

  late final Map<String, ThemeMode> _labelToMode = {
    for (final entry in _modeToLabel.entries) entry.value: entry.key,
  };

  ThemeMode _selectedMode = ThemeMode.system;
  ThemeController? _themeController;

  void _handleThemeChanged() {
    if (!mounted || _themeController == null) return;
    setState(() {
      _selectedMode = _themeController!.mode;
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final controller = ThemeControllerProvider.of(context);
    if (identical(controller, _themeController)) return;
    _themeController?.removeListener(_handleThemeChanged);
    _themeController = controller;
    _selectedMode = controller.mode;
    controller.addListener(_handleThemeChanged);
  }

  @override
  void dispose() {
    _themeController?.removeListener(_handleThemeChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dropdownValue = _modeToLabel[_selectedMode] ?? _modeToLabel[ThemeMode.system]!;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
        children: [
          Card(
            child: ListTile(
              title: const Text('Display Mode'),
              trailing: DropdownButton<String>(
                value: dropdownValue,
                items: _modeToLabel.values
                    .map((mode) => DropdownMenuItem<String>(
                          value: mode,
                          child: Text(mode),
                        ))
                    .toList(),
                onChanged: (value) {
                  if (value == null) return;
                  final selectedMode = _labelToMode[value] ?? ThemeMode.system;
                  setState(() {
                    _selectedMode = selectedMode;
                  });
                  _themeController?.update(selectedMode);
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}