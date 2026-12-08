import 'package:flutter/material.dart';
import 'package:stream_video_flutter/stream_video_flutter.dart';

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
            child: const Text('stream-video'),
          ),
        ),
      ),
    );
  }
}

Future<void> startVoice(String url, String token) async {
  final client = StreamVideo.create(
    url,
    user: User.regular(userId: 'bench-user'),
    userToken: token,
  );
  final call = client.makeCall(
    callType: StreamCallType.defaultType(),
    id: 'bench-call',
  );
  await call.join();
  await call.setMicrophoneEnabled(enabled: true);
  await call.leave();
}
