import 'package:flutter/material.dart';
import 'omr_processor.dart';
import 'screens/camera_screen.dart';
import 'screens/result_screen.dart';

void main() {
  runApp(const OmrApp());
}

class OmrApp extends StatelessWidget {
  const OmrApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Offline OMR Scanner',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple),
        useMaterial3: true,
      ),
      home: const HomeScreen(),
      debugShowCheckedModeBanner: false,
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool _isLoadingSample = false;

  Future<void> _useSampleSheet() async {
    setState(() => _isLoadingSample = true);

    try {
      // Generate a realistic filled sample sheet (student who got 4/5)
      final samplePath = await OmrProcessor.generateSampleSheet(fillCorrect: false);
      final result = await OmrProcessor.processSheet(samplePath);
      if (mounted) {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => ResultScreen(result: result)),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Sample processing failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoadingSample = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Offline OMR Scanner'),
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
      ),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Icon(Icons.document_scanner, size: 120, color: Colors.deepPurple),
            const SizedBox(height: 24),
            Text(
              'Scan & Grade\nBubble Sheets Offline',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            const Text(
              'Fully offline • No internet required\nBased on classical computer vision (OpenCV)',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, color: Colors.grey),
            ),
            const SizedBox(height: 48),

            ElevatedButton.icon(
              icon: const Icon(Icons.camera_alt),
              label: const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Text('Scan with Camera', style: TextStyle(fontSize: 18)),
              ),
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const CameraScreen()),
                );
              },
            ),

            const SizedBox(height: 16),

            OutlinedButton.icon(
              icon: _isLoadingSample
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.image),
              label: Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  _isLoadingSample ? 'Generating & Grading Sample...' : 'Try with Sample Sheet',
                  style: const TextStyle(fontSize: 18),
                ),
              ),
              onPressed: _isLoadingSample ? null : _useSampleSheet,
            ),

            const SizedBox(height: 32),

            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('How it works (offline):', style: TextStyle(fontWeight: FontWeight.bold)),
                    SizedBox(height: 8),
                    Text('1. Capture or load photo of printed OMR sheet'),
                    Text('2. Detect paper corners & correct perspective'),
                    Text('3. Threshold & locate answer bubbles'),
                    Text('4. Count filled bubbles per question'),
                    Text('5. Compare to answer key → instant score'),
                    SizedBox(height: 8),
                    Text('Works completely on-device using OpenCV.', style: TextStyle(fontSize: 12, color: Colors.grey)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
