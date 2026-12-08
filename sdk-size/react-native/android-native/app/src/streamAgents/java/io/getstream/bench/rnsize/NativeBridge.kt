package io.getstream.bench.rnsize

import android.content.Context
import androidx.lifecycle.ProcessLifecycleOwner
import org.webrtc.PeerConnectionFactory

object NativeBridge {
    fun describe(context: Context): String {
        val opts = PeerConnectionFactory.InitializationOptions.builder(context).createInitializationOptions()
        PeerConnectionFactory.initialize(opts)
        return "stream-agents:${ProcessLifecycleOwner.get().lifecycle.currentState}"
    }
}
