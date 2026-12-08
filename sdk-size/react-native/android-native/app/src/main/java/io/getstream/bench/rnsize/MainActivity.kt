package io.getstream.bench.rnsize

import android.app.Activity
import android.os.Bundle
import android.widget.TextView

class MainActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val tv = TextView(this)
        val bundleSize = assets.open("index.android.bundle").use { it.readBytes().size }
        tv.text = "${NativeBridge.describe(applicationContext)}:$bundleSize"
        setContentView(tv)
    }
}
