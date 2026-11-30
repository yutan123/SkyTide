package com.yutan123.tideplugin

/** Run as a JVM smoke test with PluginProcessPool.kt; Android is not required. */
fun main() {
    val pool = PluginProcessPool(8)
    val first = List(8) { pool.acquire() }
    check(first == (0..7).toList())
    val second = List(8) { pool.acquire() }
    check(second == first)
    val others = List(9) { pool.acquire() }
    check(others == first + 0)
    (first + second + others).forEach(pool::release)
    check(List(8) { pool.acquire() } == first)
    pool.release(7)
    check(pool.acquire() == 7)
    println("Plugin process pool: 25 concurrent allocations and reuse passed")
}
