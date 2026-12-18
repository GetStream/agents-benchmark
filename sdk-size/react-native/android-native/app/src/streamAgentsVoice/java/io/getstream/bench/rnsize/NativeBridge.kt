package io.getstream.bench.rnsize

import android.content.Context
import android.net.Uri
import androidx.browser.auth.AuthTabIntent
import org.webrtc.PeerConnectionFactory

object NativeBridge {
    fun describe(context: Context): String {
        val opts = PeerConnectionFactory.InitializationOptions.builder(context).createInitializationOptions()
        PeerConnectionFactory.initialize(opts)
        // @stream-io/stream-agents-react-native opens agent tool sign-ins in an Auth Tab.
        val signIn = AuthTabIntent.Builder().build()
        return "stream-agents-voice:${signIn.intent.action}:${Uri.EMPTY}"
    }
}
