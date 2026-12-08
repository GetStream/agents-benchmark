package io.getstream.bench.rnsize

import android.content.Context
import com.twilio.audioswitch.AudioSwitch
import livekit.org.webrtc.PeerConnectionFactory

object NativeBridge {
    fun describe(context: Context): String {
        val opts = PeerConnectionFactory.InitializationOptions.builder(context).createInitializationOptions()
        PeerConnectionFactory.initialize(opts)
        val audio = AudioSwitch(context)
        return "livekit:${audio.javaClass.simpleName}"
    }
}
