# Keep the benchmark entrypoint so R8 retains the real voice call wiring
# without disabling R8 minification or shrinking of unused SDK internals.
-keep class io.getstream.bench.sdksize.MainActivity { *; }
-keep class io.getstream.bench.sdksize.VoiceClient { *; }
