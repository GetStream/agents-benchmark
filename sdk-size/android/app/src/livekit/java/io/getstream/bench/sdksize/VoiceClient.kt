package io.getstream.bench.sdksize

import android.content.Context
import io.livekit.android.LiveKit
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch

object VoiceClient {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    fun describe(context: Context): String = "livekit:${context.packageName}"

    fun startVoice(context: Context, url: String, token: String) {
        val room = LiveKit.create(appContext = context)
        scope.launch {
            room.connect(url = url, token = token)
            room.localParticipant.setMicrophoneEnabled(true)
            room.disconnect()
        }
    }
}
