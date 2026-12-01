package com.yutan123.skytide

// Standalone JVM test; compile alongside TideAutoBackupRotation.kt.
fun main() {
    val pkg = "com.yutan123.skytide.dev"
    fun entry(id: Long, filename: String, created: Long = id) =
        checkNotNull(TideAutoBackupRotation.entry(id, filename, pkg, pkg, created, 100))

    val nov30Old = entry(4, "SkyTide-backup-2026-11-30.zip", 4)
    val nov30New = entry(5, "SkyTide-backup-2026-11-30 (1).zip", 4)
    val nov28 = entry(3, "SkyTide-backup-2026-11-28.zip")
    val nov26 = entry(2, "SkyTide-backup-2026-11-26.zip")
    val nov24 = entry(1, "SkyTide-backup-2026-11-24.zip")
    val five = listOf(nov26, nov30Old, nov24, nov28, nov30New)
    check(TideAutoBackupRotation.newestFirst(five) == listOf(nov30New, nov30Old, nov28, nov26, nov24))
    check(TideAutoBackupRotation.expired(five, 3) == listOf(nov30Old, nov24))
    check(TideAutoBackupRotation.expired(five, 1) == listOf(nov30Old, nov28, nov26, nov24))
    check(TideAutoBackupRotation.expired(five, 1000) == listOf(nov30Old))

    val timed = entry(6, "SkyTide-backup-2026-11-30_140307009.zip")
    check(TideAutoBackupRotation.expired(five + timed, 3) == listOf(nov30New, nov30Old, nov24))
    check(TideAutoBackupRotation.dayOf("SkyTide-backup-2026-11-30_140307009 (2).zip") == timed.day)
    check(TideAutoBackupRotation.dayOf("SkyTide-backup-2026-11-31.zip") == null)
    check(TideAutoBackupRotation.dayOf("skytide_backup_1796043600000.zip") == null)
    check(TideAutoBackupRotation.entry(7, timed.name, "com.yutan123.skytide", pkg, 1, 100) == null)
    check(TideAutoBackupRotation.entry(7, timed.name, null, pkg, 1, 100) == null)
    println("Automatic backup rotation checks passed.")
}
