package com.yutan123.tideplugin

/** Prefer a private process when one is idle; otherwise share the least loaded one. */
internal class PluginProcessPool(size: Int) {
    private val loads = IntArray(size)

    fun acquire(): Int = loads.indices.minByOrNull { loads[it] }!!.also { loads[it]++ }

    fun release(slot: Int) {
        check(loads[slot] > 0)
        loads[slot]--
    }
}
