package com.yutan123.tideplugin

import android.app.Service
import android.content.Intent
import android.os.*
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject

/** One FlutterEngine per service process, one Dart isolate and QuickJS engine per session. */
open class PluginProcessService : Service() {
    companion object { internal const val CLOSE_SESSION = 2 }
    private var engine: FlutterEngine? = null
    private var channel: MethodChannel? = null
    private var booted = false
    private var destroyed = false
    private val handler = Handler(Looper.getMainLooper())
    private val owners = mutableMapOf<IBinder, Session>()
    private val tokens = mutableMapOf<String, Session>()
    private val messenger = Messenger(Handler(Looper.getMainLooper()) { message ->
        val reply = message.replyTo
        if (destroyed || reply == null) {
            if (message.what != CLOSE_SESSION) Wire.discard(message)
        } else {
            val current = owners[reply.binder]
            if (message.what == CLOSE_SESSION) {
                current?.close()
            } else {
                val session = current ?: Session(reply).also { owners[reply.binder] = it }
                session.read(message)
            }
        }
        true
    })
    override fun onBind(intent: Intent): IBinder = messenger.binder

    private fun ensureEngine() {
        if (engine != null) return
        val loader = FlutterInjector.instance().flutterLoader()
        loader.startInitialization(applicationContext)
        loader.ensureInitializationComplete(applicationContext, null)
        // Do not register application plugins in an untrusted execution process.
        val flutter = FlutterEngine(applicationContext, null, false)
        val bridge = MethodChannel(flutter.dartExecutor.binaryMessenger, "skytide.plugin.worker")
        engine = flutter
        channel = bridge
        try {
            bridge.setMethodCallHandler { call, result ->
                when (call.method) {
                    "boot" -> {
                        booted = true
                        result.success(null)
                        tokens.values.toList().forEach { it.flushStart() }
                    }
                    "event" -> {
                        try {
                            val text = call.arguments as String
                            val token = JSONObject(text).getString("token")
                            tokens[token]?.event(text)
                            result.success(null)
                        } catch (_: Exception) {
                            result.error("ipc", "Invalid plugin event", null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
            flutter.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint(
                loader.findAppBundlePath(), "package:skytide/main.dart", "tidePluginProcessMain"))
        } catch (e: Exception) {
            destroyEngine()
            throw e
        }
    }

    private inner class Session(private val reply: Messenger) {
        private val reader = Wire.Reader()
        private val onDeath = IBinder.DeathRecipient { handler.post { close() } }
        private var token: String? = null
        private var pendingStart: String? = null
        private var dispatched = false
        private var linked = false
        private var closed = false

        fun read(message: Message) {
            try {
                // Read/own the pipe even if the owner dies while we attach the death listener.
                reader.read(message, { text -> if (!closed) receive(text) }, { fail("插件执行进程 IPC 读取失败") })
                if (!linked) {
                    reply.binder.linkToDeath(onDeath, 0)
                    linked = true
                }
            } catch (_: Exception) { fail("插件执行进程 IPC 消息无效") }
        }

        private fun receive(text: String) {
            val json = JSONObject(text)
            val id = json.getString("token")
            val op = json.getString("op")
            if (op == "start") {
                check(token == null && !tokens.containsKey(id))
                token = id
                tokens[id] = this
                pendingStart = text
                try { ensureEngine() }
                catch (e: Exception) {
                    fail("插件执行进程启动失败：${e.message ?: e.javaClass.simpleName}")
                    return
                }
                flushStart()
            } else {
                check(id == token && dispatched && (op == "call" || op == "resolve"))
                channel?.invokeMethod("command", text)
            }
        }

        fun flushStart() {
            if (!booted || closed) return
            val text = pendingStart ?: return
            pendingStart = null
            dispatched = true
            channel?.invokeMethod("command", text)
        }

        fun event(text: String) {
            try {
                val event = JSONObject(text)
                if (event.optString("type") == "ready") {
                    event.put("workerPid", android.os.Process.myPid())
                }
                Wire.send(reply, event.toString())
            }
            catch (_: Exception) { close() }
        }

        private fun fail(reason: String) {
            if (!closed) event(JSONObject().put("type", "fatal").put("environment", true).put("error", reason).toString())
            close()
        }

        fun close() {
            if (closed) return
            closed = true
            reader.close()
            if (linked) runCatching { reply.binder.unlinkToDeath(onDeath, 0) }
            owners.remove(reply.binder)
            val id = token ?: return
            tokens.remove(id)
            pendingStart = null
            if (dispatched) channel?.invokeMethod("command", JSONObject()
                .put("op", "close").put("token", id).toString())
        }
    }

    private fun destroyEngine(graceful: Boolean = false) {
        channel?.setMethodCallHandler(null)
        channel = null
        booted = false
        val flutter = engine
        engine = null
        if (flutter != null) {
            // Let the queued close messages dispose QuickJS before destroying
            // the root isolate. A new binding can create its own engine meanwhile.
            if (graceful) handler.postDelayed({ flutter.destroy() }, 2250)
            else flutter.destroy()
        }
    }

    override fun onDestroy() {
        destroyed = true
        owners.values.toList().forEach { it.close() }
        destroyEngine(graceful = booted)
        super.onDestroy()
    }
}
class PluginSlot0 : PluginProcessService()
class PluginSlot1 : PluginProcessService()
class PluginSlot2 : PluginProcessService()
class PluginSlot3 : PluginProcessService()
class PluginSlot4 : PluginProcessService()
class PluginSlot5 : PluginProcessService()
class PluginSlot6 : PluginProcessService()
class PluginSlot7 : PluginProcessService()
