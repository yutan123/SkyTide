package com.yutan123.tideplugin

import io.flutter.plugin.common.MethodChannel

/** Run on the main looper, or on the JVM with lightweight platform stubs. */
object PluginCoordinationCheck {
    @JvmStatic
    fun main(args: Array<String>) {
        val foreground = Any()
        val background = Any()
        for (key in listOf(
            "plugin-reply-delivery:bot",
            "plugin-generation:bot",
            "plugin-tasks:plugin",
            "lifecycle",
            "storage:plugin",
            "chat:bot",
        )) {
            val first = Acquisition()
            val second = Acquisition()
            PluginCoordination.acquire(foreground, key, "first", first)
            PluginCoordination.acquire(background, key, "second", second)
            check(first.granted && !second.granted) { "Expected exclusive ownership for $key" }
            PluginCoordination.release(foreground, key, "first")
            check(second.granted) { "Expected the waiting engine to acquire $key" }
            PluginCoordination.release(background, key, "second")
        }
        check(runCatching {
            PluginCoordination.acquire(foreground, "unknown:bot", "invalid", Acquisition())
        }.exceptionOrNull() is IllegalArgumentException)
        println("Plugin coordination: all host lock types serialize across engines")
    }

    private class Acquisition : MethodChannel.Result {
        var granted = false
            private set

        override fun success(result: Any?) {
            check(!granted)
            granted = true
        }

        override fun error(errorCode: String, errorMessage: String?, errorDetails: Any?) {
            error("$errorCode: $errorMessage")
        }

        override fun notImplemented() = error("acquire not implemented")
    }
}
