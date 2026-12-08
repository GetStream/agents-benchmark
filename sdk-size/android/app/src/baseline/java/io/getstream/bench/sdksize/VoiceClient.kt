package io.getstream.bench.sdksize

import android.content.Context

object VoiceClient {
    fun describe(context: Context): String = "baseline:${context.packageName}"

    fun startVoice(context: Context, url: String, token: String) {
        // No-op baseline
    }
}
