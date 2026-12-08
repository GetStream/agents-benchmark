import 'package:flutter/material.dart';

void main() => runApp(const BenchApp());

class BenchApp extends StatelessWidget {
  const BenchApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        body: Center(
          child: ElevatedButton(
            onPressed: () => startVoice('', ''),
            child: const Text('baseline'),
          ),
        ),
      ),
    );
  }
}

Future<void> startVoice(String url, String token) async {
  // No-op baseline
}
