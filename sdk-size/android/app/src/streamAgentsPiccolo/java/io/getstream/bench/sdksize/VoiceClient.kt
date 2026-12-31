package io.getstream.bench.sdksize

import android.content.Context
import io.getstream.agents.android.core.StreamAgents
import io.getstream.agents.android.core.User
import io.getstream.agents.android.voice.VoiceSession
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch

object VoiceClient {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    fun describe(context: Context): String = "stream-agents-piccolo:${context.packageName}"

    fun startVoice(context: Context, url: String, token: String) {
        val agents = StreamAgents(apiKey = url, context = context)
        agents.setUser(User(id = "bench-user"), token)
        scope.launch {
            val voice = VoiceSession.start(context, agents)
            voice.join()
            voice.setMuted(false)
            voice.leave()
            agents.close()
        }
    }
}
