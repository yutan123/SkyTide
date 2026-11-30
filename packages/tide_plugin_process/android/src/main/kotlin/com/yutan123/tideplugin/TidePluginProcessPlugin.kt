package com.yutan123.tideplugin

import android.content.*
import android.os.*
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject

/** Auto-registered for UI and headless Flutter engines. The pool is shared on the Android main thread. */
class TidePluginProcessPlugin : FlutterPlugin {
    private lateinit var context: Context
    private lateinit var channel: MethodChannel
    private lateinit var coordination: MethodChannel
    private val sessions = mutableMapOf<String, Session>()
    private val handler = Handler(Looper.getMainLooper())
    companion object { private val pool = PluginProcessPool(8) }
    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "skytide.plugin.process")
        coordination = MethodChannel(binding.binaryMessenger, "skytide.plugin.coordination")
        PluginCoordination.attach(this) { id, epoch ->
            sessions.values.toList().filter { it.pluginId == id }.forEach { it.finish() }
            coordination.invokeMethod("invalidated", mapOf("id" to id, "epoch" to epoch))
        }
        coordination.setMethodCallHandler { call, result ->
            try {
                val args = call.arguments as Map<*, *>
                when (call.method) {
                    "acquire" -> PluginCoordination.acquire(this, args["key"] as String, args["ticket"] as String, result)
                    "release" -> { PluginCoordination.release(this, args["key"] as String, args["ticket"] as String); result.success(null) }
                    "epoch" -> result.success(PluginCoordination.epoch(args["id"] as String))
                    "invalidate" -> { PluginCoordination.invalidate(args["id"] as String); result.success(null) }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) { result.error("plugin_coordination", e.message, null) }
        }
        channel.setMethodCallHandler { call, result ->
            try {
                val text = call.arguments as String
                val json = JSONObject(text)
                val token = json.getString("token")
                when (call.method) {
                    "open" -> {
                        check(!sessions.containsKey(token))
                        val session = Session(token, pool.acquire(), text)
                        sessions[token] = session
                        try { session.bind(); result.success(null) }
                        catch (e: Exception) { session.finish(); throw e }
                    }
                    "send" -> {
                        val session = sessions[token] ?: error("Plugin stopped")
                        Wire.send(session.remote ?: error("Plugin not connected"), text, session.inbox)
                        result.success(null)
                    }
                    "close" -> { sessions[token]?.finish(); result.success(null) }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) { result.error("plugin_process", e.message, null) }
        }
    }
    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        sessions.values.toList().forEach { it.finish() }
        channel.setMethodCallHandler(null)
        coordination.setMethodCallHandler(null)
        PluginCoordination.detach(this)
    }
    private inner class Session(val token: String, val slot: Int, val start: String) : ServiceConnection {
        val pluginId: String = JSONObject(start).optString("pluginId")
        var remote: Messenger? = null
        private val onDeath = IBinder.DeathRecipient {
            handler.post { finish("插件执行进程退出（Binder 已断开）") }
        }
        private var bound = false
        private var done = false
        private val reader = Wire.Reader()
        private val deadline = Runnable { finish("插件独立进程启动超时（15 秒）") }
        val inbox = Messenger(Handler(Looper.getMainLooper()) { message ->
            try {
                reader.read(message, { text ->
                    if (done) return@read
                    val event = JSONObject(text)
                    if (event.optString("type") == "ready") {
                        handler.removeCallbacks(deadline)
                    }
                    event.put("token", token)
                    channel.invokeMethod("event", event.toString())
                }, { finish("插件独立进程 IPC 读取失败") })
            } catch (_: Exception) { finish("插件独立进程 IPC 消息无效") }
            true
        })
        fun bind() {
            val intent = Intent().setClassName(context, "com.yutan123.tideplugin.PluginSlot$slot")
            bound = context.bindService(intent, this, Context.BIND_AUTO_CREATE)
            check(bound) { "Cannot bind plugin process" }
            handler.postDelayed(deadline, 15000)
        }
        override fun onServiceConnected(name: ComponentName, binder: IBinder) {
            if (done) return
            try {
                remote = Messenger(binder)
                binder.linkToDeath(onDeath, 0)
                Wire.send(remote!!, start, inbox)
            } catch (_: Exception) {
                finish("插件独立进程连接失败")
            }
        }
        override fun onServiceDisconnected(name: ComponentName) {
            finish("插件执行进程服务已断开")
        }
        override fun onBindingDied(name: ComponentName) {
            finish("插件执行进程服务绑定已失效")
        }
        override fun onNullBinding(name: ComponentName) {
            finish("插件执行进程服务未提供 Binder")
        }
        fun finish(reason: String? = null) {
            if (done) return
            done = true
            handler.removeCallbacks(deadline)
            reader.close()
            remote?.let {
                runCatching { it.send(Message.obtain(null, PluginProcessService.CLOSE_SESSION).apply {
                    replyTo = inbox
                }) }
                runCatching { it.binder.unlinkToDeath(onDeath, 0) }
            }
            remote = null
            if (bound) runCatching { context.unbindService(this) }
            bound = false
            pool.release(slot)
            sessions.remove(token)
            if (reason != null) channel.invokeMethod("event", JSONObject()
                .put("token", token).put("type", "fatal")
                .put("error", reason).toString())
        }
    }
}
