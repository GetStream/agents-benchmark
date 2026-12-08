import 'package:flutter/material.dart';
import 'package:livekit_client/livekit_client.dart';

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
            child: const Text('livekit'),
          ),
        ),
      ),
    );
  }
}

Future<void> startVoice(String url, String token) async {
  final room = Room();
  await room.connect(url, token);
  await room.localParticipant?.setMicrophoneEnabled(true);
  await room.disconnect();
}
