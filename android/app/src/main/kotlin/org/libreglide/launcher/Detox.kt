package org.libreglide.launcher

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.os.SystemClock
import android.provider.Settings
import android.util.Base64
import java.security.MessageDigest
import java.security.SecureRandom
import java.util.Calendar
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.PBEKeySpec

/**
 * Digital detox: which apps are blocked and when, plus the PIN.
 *
 * The configuration is written by Flutter ([sync]); the PIN, instead, passes
 * through Flutter in clear text no longer than necessary, and only its hash
 * is stored here (PBKDF2 with a random salt). Everything stays on the phone.
 */
object Detox {
    private const val PREFS = "libreglide_detox"
    private const val ITERATIONS = 60_000

    /** App unlocked with the PIN: it stays unlocked until the user leaves it. */
    @Volatile
    var unlockedPackage: String? = null

    /** Package the lock screen is currently shown for. */
    @Volatile
    var showingFor: String? = null

    private fun prefs(context: Context): SharedPreferences =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun sync(context: Context, config: Map<String, Any?>) {
        prefs(context).edit()
            .putBoolean("enabled", config["enabled"] == true)
            .putBoolean("allDay", config["allDay"] != false)
            .putInt("start", (config["start"] as? Number)?.toInt() ?: (22 * 60))
            .putInt("end", (config["end"] as? Number)?.toInt() ?: (7 * 60))
            .putBoolean("unlockable", config["unlockable"] != false)
            .putBoolean("lockNew", config["lockNew"] == true)
            .putLong("newSince", (config["newSince"] as? Number)?.toLong() ?: Long.MAX_VALUE)
            .putStringSet("packages", (config["packages"] as? List<*>)?.mapNotNull { it as? String }?.toSet() ?: emptySet())
            .apply()
        if (config["enabled"] != true) unlockedPackage = null
    }

    fun unlockable(context: Context): Boolean = prefs(context).getBoolean("unlockable", true)

    /** Minute of the day when detox ends, or null if it lasts all day. */
    fun endMinutes(context: Context): Int? {
        val p = prefs(context)
        return if (p.getBoolean("allDay", true)) null else p.getInt("end", 7 * 60)
    }

    /** Whether blocking is active right now (enabled and within the schedule). */
    fun activeNow(context: Context): Boolean {
        val p = prefs(context)
        if (!p.getBoolean("enabled", false) || !hasPin(context)) return false
        if (p.getBoolean("allDay", true)) return true
        val now = Calendar.getInstance().let { it.get(Calendar.HOUR_OF_DAY) * 60 + it.get(Calendar.MINUTE) }
        val start = p.getInt("start", 22 * 60)
        val end = p.getInt("end", 7 * 60)
        return when {
            start == end -> true
            start < end -> now in start until end
            else -> now >= start || now < end // spans midnight
        }
    }

    fun isLockedNow(context: Context, packageName: String): Boolean {
        if (packageName == context.packageName || !activeNow(context)) return false
        val p = prefs(context)
        if (p.getStringSet("packages", emptySet())!!.contains(packageName)) return true
        return p.getBoolean("lockNew", false) &&
            installedSince(context, packageName, p.getLong("newSince", Long.MAX_VALUE))
    }

    /**
     * An app installed during detox, from any source (Play Store on the web,
     * another store, adb): blocked right away, before Flutter adds it to the
     * list, and even if libreGLIDE isn't running. System apps are left out,
     * as in Flutter (newDetoxApps). Not cached: an app reinstalled during
     * detox gets a new install time.
     */
    private fun installedSince(context: Context, packageName: String, since: Long): Boolean = try {
        val pm = context.packageManager
        val info = pm.getPackageInfo(packageName, 0)
        val flags = info.applicationInfo?.flags ?: 0
        val system = (flags and (ApplicationInfo.FLAG_SYSTEM or ApplicationInfo.FLAG_UPDATED_SYSTEM_APP)) != 0
        // On a new phone the Play Store reinstalls the apps after libreGLIDE:
        // in its first day nothing is new, even before Flutter starts.
        val ownInstall = pm.getPackageInfo(context.packageName, 0).firstInstallTime
        !system && info.firstInstallTime >= maxOf(since, ownInstall + RESTORE_GRACE)
    } catch (e: PackageManager.NameNotFoundException) {
        // Not visible to libreGLIDE (no launcher icon): left alone.
        false
    }

    /** After a restore on a new phone, apps installed this long are not new. */
    private const val RESTORE_GRACE = 24L * 60 * 60 * 1000

    /**
     * Settings restored from another phone: its PIN attempt counters and its
     * new-app anchor don't apply here (Flutter sends the anchor right after).
     */
    fun forgetDeviceState(context: Context) {
        prefs(context).edit()
            .remove("fails")
            .remove("lockedUntil")
            .putLong("newSince", Long.MAX_VALUE)
            .apply()
        unlockedPackage = null
    }

    /**
     * Shows the lock screen; after unlocking it opens [target] (an activity)
     * or [shortcut] (an app shortcut id), if given.
     */
    fun showLock(context: Context, packageName: String, target: ComponentName? = null, shortcut: String? = null) {
        showingFor = packageName
        context.startActivity(
            Intent(context, DetoxLockActivity::class.java)
                .putExtra(DetoxLockActivity.EXTRA_PACKAGE, packageName)
                .putExtra(DetoxLockActivity.EXTRA_TARGET, target?.flattenToString())
                .putExtra(DetoxLockActivity.EXTRA_SHORTCUT, shortcut)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_NO_ANIMATION),
        )
    }

    fun serviceEnabled(context: Context): Boolean {
        val mine = ComponentName(context, DetoxService::class.java)
        val enabled = Settings.Secure.getString(context.contentResolver, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES)
            ?: return false
        return enabled.split(':').any { ComponentName.unflattenFromString(it) == mine }
    }

    // region PIN
    fun hasPin(context: Context): Boolean = prefs(context).contains("pinHash")

    fun setPin(context: Context, pin: String) {
        val salt = ByteArray(16).also { SecureRandom().nextBytes(it) }
        prefs(context).edit()
            .putString("pinSalt", Base64.encodeToString(salt, Base64.NO_WRAP))
            .putString("pinHash", Base64.encodeToString(hash(pin, salt), Base64.NO_WRAP))
            .putInt("fails", 0)
            .putLong("lockedUntil", 0)
            .apply()
    }

    fun clearPin(context: Context) {
        prefs(context).edit().remove("pinHash").remove("pinSalt").apply()
    }

    /**
     * Checks the PIN. Returns 0 if correct, -1 if wrong, or the milliseconds
     * to wait after too many failed attempts.
     */
    fun checkPin(context: Context, pin: String): Long {
        val p = prefs(context)
        val wait = p.getLong("lockedUntil", 0) - SystemClock.elapsedRealtime()
        // After a reboot the elapsed-time clock restarts: a wait longer than
        // the maximum is ignored.
        if (wait in 1..MAX_WAIT) return wait
        val salt = Base64.decode(p.getString("pinSalt", null) ?: return -1, Base64.NO_WRAP)
        val expected = Base64.decode(p.getString("pinHash", null) ?: return -1, Base64.NO_WRAP)
        if (MessageDigest.isEqual(hash(pin, salt), expected)) {
            p.edit().putInt("fails", 0).putLong("lockedUntil", 0).apply()
            return 0
        }
        val fails = p.getInt("fails", 0) + 1
        val edit = p.edit().putInt("fails", fails)
        if (fails >= 5) {
            // 30 seconds, then doubled on every failure (at most one hour).
            val delay = minOf(30_000L shl minOf(fails - 5, 7), MAX_WAIT)
            edit.putLong("lockedUntil", SystemClock.elapsedRealtime() + delay)
            edit.apply()
            return delay
        }
        edit.apply()
        return -1
    }

    private const val MAX_WAIT = 60 * 60 * 1000L

    private fun hash(pin: String, salt: ByteArray): ByteArray {
        val spec = PBEKeySpec(pin.toCharArray(), salt, ITERATIONS, 256)
        return try {
            SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256").generateSecret(spec).encoded
        } finally {
            spec.clearPassword()
        }
    }
    // endregion

    /**
     * Sensitive system apps that can be blocked even though they have no
     * launcher icon: installer/uninstaller, Settings, Play Store.
     */
    val SENSITIVE_PACKAGES = listOf(
        "com.android.settings",
        "com.google.android.packageinstaller",
        "com.android.packageinstaller",
        "com.android.vending",
    )
}
