import 'package:flutter/material.dart';
import 'package:camera/camera.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final cameras = await availableCameras();
  runApp(MyApp(cameras: cameras));
}

class MyApp extends StatelessWidget {
  final List<CameraDescription> cameras;

  const MyApp({super.key, required this.cameras});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Blank Page',
      theme: ThemeData(
        primarySwatch: Colors.blue,
      ),
      home: AugmentedRealityPage(cameras: cameras),
    );
  }
}

class AugmentedRealityPage extends StatefulWidget {
  final List<CameraDescription> cameras;

  const AugmentedRealityPage({Key? key, required this.cameras}) : super(key: key);

  @override
  State<AugmentedRealityPage> createState() => _AugmentedRealityPageState();
}

class _AugmentedRealityPageState extends State<AugmentedRealityPage> {
  late CameraController _cameraController;
  bool _isCameraInitialized = false;

  @override
  void initState() {
    super.initState();
    _initializeCamera();
  }

  Future<void> _initializeCamera() async {
    _cameraController = CameraController(
      widget.cameras.first,
      ResolutionPreset.high,
    );
    await _cameraController.initialize();
    setState(() {
      _isCameraInitialized = true;
    });
  }

  @override
  void dispose() {
    _cameraController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Augmented Reality'),
      ),
      body: _isCameraInitialized
          ? CameraPreview(_cameraController)
          : const Center(child: CircularProgressIndicator()),
    );
  }
}