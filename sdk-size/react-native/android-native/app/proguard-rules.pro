-keep class io.getstream.bench.rnsize.** { *; }
# Retain WebRTC JNI classes as RN modules do via consumer proguard rules
-keep class org.webrtc.** { *; }
-keep class livekit.org.webrtc.** { *; }
