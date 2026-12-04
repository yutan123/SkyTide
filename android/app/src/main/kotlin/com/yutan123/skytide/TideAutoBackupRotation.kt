package com.yutan123.skytide

import java.time.LocalDate
import java.time.format.DateTimeParseException

internal object TideAutoBackupRotation {
    private val archiveName = Regex("""SkyTide-backup-(\d{4}-\d{2}-\d{2})(?:_\d{9})?(?: ?\([1-9]\d*\))?\.zip""")

    data class Entry(val id: Long, val name: String, val day: LocalDate, val created: Long, val size: Long)

    fun entry(id: Long, name: String, owner: String?, packageName: String, created: Long, size: Long): Entry? {
        if (owner != packageName) return null
        val day = dayOf(name) ?: return null
        return Entry(id, name, day, created, size)
    }

    fun dayOf(name: String): LocalDate? {
        val day = archiveName.matchEntire(name)?.groupValues?.get(1) ?: return null
        return try { LocalDate.parse(day) } catch (_: DateTimeParseException) { null }
    }

    fun newestFirst(entries: List<Entry>): List<Entry> =
        entries.sortedWith(compareByDescending<Entry> { it.day }.thenByDescending { it.created }.thenByDescending { it.id })

    fun expired(entries: List<Entry>, keep: Int): List<Entry> {
        require(keep in 1..1000)
        val ordered = newestFirst(entries)
        val retained = ordered.distinctBy { it.day }.take(keep).map { it.id }.toSet()
        // Drop duplicate dates as well as old dates; never drop the newest
        // published copy of a retained day.
        return ordered.filterNot { it.id in retained }
    }
}
