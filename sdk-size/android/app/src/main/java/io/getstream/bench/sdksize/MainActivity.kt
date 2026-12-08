package io.getstream.bench.sdksize

import android.app.Activity
import android.os.Bundle
import android.widget.TextView

class MainActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val view = TextView(this)
        view.text = VoiceClient.describe(applicationContext)
        setContentView(view)
    }

    override fun onStart() {
        super.onStart()
        if (intent?.getBooleanExtra("bench_start", false) == true) {
            VoiceClient.startVoice(
                context = applicationContext,
                url = intent.getStringExtra("url").orEmpty(),
                token = intent.getStringExtra("token").orEmpty(),
            )
        }
    }
}
