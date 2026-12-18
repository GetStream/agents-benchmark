package io.getstream.bench.rnsize

import android.content.Context
import androidx.browser.auth.AuthTabIntent
import org.webrtc.PeerConnectionFactory

object NativeBridge {
    fun describe(context: Context): String {
        val opts = PeerConnectionFactory.InitializationOptions.builder(context).createInitializationOptions()
        PeerConnectionFactory.initialize(opts)
        // The agents RN SDK's tool-call sign-in opens an Auth Tab (androidx.browser 1.9.0).
        val authTab = AuthTabIntent.Builder().build()
        return "stream-agents-voice:${authTab.intent.action}"
    }
}
