package io.getstream.bench.rnsize

import android.content.Context

object NativeBridge {
    fun describe(context: Context): String = "baseline:${context.packageName}"
}
