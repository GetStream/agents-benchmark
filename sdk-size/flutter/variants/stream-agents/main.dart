import 'package:flutter/material.dart';
import 'package:stream_agents/stream_agents.dart';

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
            child: const Text('stream-agents'),
          ),
        ),
      ),
    );
  }
}

Future<void> startVoice(String url, String token) async {
  final agents = StreamAgents(apiKey: url);
  agents.setUser(const StreamUser(id: 'bench-user'), token: () async => token);
  final voice = await VoiceSession.start(agents, agent: 'support');
  await voice.join();
  await voice.setMuted(false);
  await voice.leave();
}
