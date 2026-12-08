package io.getstream.bench.sdksize

import android.content.Context
import io.getstream.video.android.core.StreamVideoBuilder
import io.getstream.video.android.model.User
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch

object VoiceClient {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    fun describe(context: Context): String = "stream-video:${context.packageName}"

    fun startVoice(context: Context, url: String, token: String) {
        val client = StreamVideoBuilder(
            context = context,
            apiKey = url,
            user = User(id = "bench-user"),
            token = token,
        ).build()
        scope.launch {
            val call = client.call(type = "default", id = "bench-call")
            call.join(create = true)
            call.microphone.setEnabled(true)
            call.leave()
        }
    }
}
