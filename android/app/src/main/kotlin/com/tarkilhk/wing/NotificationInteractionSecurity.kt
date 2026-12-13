package com.tarkilhk.wing

import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID

/** Strict decoding at native intent/storage boundaries; malformed data is discarded. */
internal object NotificationInteractionSchema {
    fun contentTap(data: Map<*, *>): JSONObject {
        val payload = data["payload"] as String
        val group = payload.isNotEmpty() && JSONObject(payload).has("room")
        return action(data, "", !group)
    }

    fun opensMain(value: JSONObject, hasLiveEngine: Boolean): Boolean =
        value.getString("choice").isEmpty() || value.getBoolean("review") || !hasLiveEngine

    fun action(data: Map<*, *>, choice: String, review: Boolean): JSONObject =
        JSONObject().put("payload", data["payload"]).put("choice", choice).put("review", review)
            .put("command", (data["expanded"] as String).take(800))
            .put("chat", data["chat"]).put("revision", data["revision"]).put("notification_id", data["id"])

    fun approvalPreview(command: String, largeText: Boolean): String {
        val preview = command.lineSequence().first().take(if (largeText) 60 else 120)
        return if (preview.length < command.length) "$preview…" else preview
    }

    fun visibleActions(data: Map<*, *>, largeText: Boolean): List<String> {
        val choices = data["choices"] as? List<*> ?: emptyList<String>()
        if (data["kind"] != "approval" || data["preview"] != true || choices.isEmpty()) {
            return if ((data["pending"] as? String).orEmpty().isNotEmpty()) listOf("review") else emptyList()
        }
        if (data["submitting"] == true) return emptyList()
        val command = data["expanded"] as String
        val needsReview = command.length > 40 || command.contains('\n') ||
            command.isBlank() || command.endsWith("…") || largeText
        return buildList {
            if (!needsReview && choices.contains("once")) add("once")
            if (needsReview || choices.any { it == "session" || it == "always" }) add("review")
            if (choices.contains("deny")) add("deny")
        }
    }

    const val maxChars = 64 * 1024
    private val choices = setOf("", "once", "session", "always", "deny")

    fun parse(raw: String?): JSONObject? = try {
        if (raw == null || raw.length > maxChars) null else {
            val value = JSONObject(raw)
            if (valid(value)) value else null
        }
    } catch (_: Exception) { null }

    private fun string(value: JSONObject, key: String, limit: Int, nonempty: Boolean = false): Boolean {
        val item = value.opt(key)
        return item is String && item.length <= limit && (!nonempty || item.isNotEmpty())
    }

    private fun valid(value: JSONObject): Boolean {
        if (value.opt("dismiss") == true) {
            return value.keys().asSequence().all { it in setOf("dismiss", "chat", "revision", "interaction_id") } &&
                string(value, "chat", 16 * 1024, true) && string(value, "revision", 2048, true) &&
                (!value.has("interaction_id") || string(value, "interaction_id", 36, true))
        }
        if (!value.keys().asSequence().all { it in setOf("payload", "choice", "review", "command", "chat", "revision", "notification_id") } ||
            !string(value, "payload", 32 * 1024) || value.opt("choice") !in choices ||
            value.opt("review") !is Boolean) return false
        if (!string(value, "command", 800)) return false
        if (value.has("notification_id") && value.opt("notification_id") !is Int) return false
        for (key in listOf("chat", "revision")) {
            if (value.has(key) && !value.isNull(key) && !string(value, key, if (key == "chat") 16 * 1024 else 2048)) return false
        }
        val payload = value.getString("payload")
        if (payload.isEmpty()) return value.getString("choice").isEmpty()
        val target = JSONObject(payload)
        if (!listOf("connection", "connection_identity").all { string(target, it, 4096, true) }) return false
        if (target.has("room")) {
            if (!string(target, "room", 4096, true) || target.has("session") || target.has("profile") ||
                value.getString("choice") !in setOf("", "once", "deny")) return false
        } else if (!listOf("profile", "session").all { string(target, it, 4096, true) }) return false
        val focus = target.optJSONObject("focus")
        if (focus != null) {
            if (target.has("room")) {
                when (focus.opt("kind")) {
                    "answer" -> if (value.getString("choice").isNotEmpty() || value.getBoolean("review")) return false
                    "approval" -> {
                        val identity = try { JSONArray(focus.optString("id")) } catch (_: Exception) { return false }
                        if (identity.length() != 4 || !(0..2).all { identity.opt(it) is String && identity.getString(it).isNotEmpty() } ||
                            identity.opt(3) !is Int || identity.getInt(3) < 1) return false
                    }
                    else -> return false
                }
            }
            if (focus.opt("kind") !in setOf("answer", "side", "background", "approval", "question", "secure", "status") ||
                !string(focus, "id", 4096, true)) return false
            if (focus.has("message_id") && focus.opt("message_id") !is Int && focus.opt("message_id") !is Long) return false
        } else if (target.has("focus") || (target.has("room") &&
            (value.getString("choice").isNotEmpty() || value.getBoolean("review")))) return false
        return value.getString("choice").isEmpty() || focus?.opt("kind") == "approval"
    }
}

/** Opaque interaction authorizations and bounded conversation shortcut identities.
 * Decisions and activity handoffs are single-use. Shortcut tokens only navigate;
 * the Dart router revalidates their captured connection before opening a chat.
 */
internal class NotificationHandleStore(
    private val read: () -> String?,
    private val write: (String) -> Boolean,
    private val now: () -> Long = System::currentTimeMillis,
    // Runs deferred persistence off the caller's thread. Null persists inline.
    private val background: ((() -> Unit) -> Unit)? = null,
) {
    companion object {
        const val actionPurpose = "action"
        const val mainPurpose = "main"
        const val navigationPurpose = "navigation"
        const val dismissPurpose = "dismiss"
        private const val maxHandles = 512
        private const val maxStoredChars = 512 * 1024
        // Stores written before the tighter bound are still read once, then trimmed.
        private const val legacyStoredChars = 4 * 1024 * 1024
        private val tokenPattern = Regex("[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}")
    }

    // Cached JSON is never mutated; changes replace entries so snapshots stay immutable.
    private class Entry(val json: JSONObject) {
        val chars = json.toString().length + 1
        fun value(): JSONObject = json.getJSONObject("value")
    }

    // Lock order: writeLock, then this. Notification rendering only takes this.
    private val writeLock = Any()
    private var cache: List<Entry>? = null
    private var revision = 0L
    private var persistedRevision = 0L

    private fun load(): List<Entry> = try {
        val raw = read()
        if (raw == null || raw.length > legacyStoredChars) emptyList() else {
            val array = JSONArray(raw)
            if (array.length() > maxHandles) emptyList() else bound((0 until array.length()).mapNotNull { index ->
                val entry = array.optJSONObject(index) ?: return@mapNotNull null
                val expires = entry.opt("expires")
                if (expires !is Long && expires !is Int) return@mapNotNull null
                val value = entry.optJSONObject("value") ?: return@mapNotNull null
                if (!tokenPattern.matches(entry.optString("token")) ||
                    entry.opt("purpose") !in setOf(actionPurpose, mainPurpose, dismissPurpose, navigationPurpose) ||
                    entry.opt("notification") !is Int || entry.getLong("expires") <= now() ||
                    NotificationInteractionSchema.parse(value.toString()) == null) null else Entry(entry)
            }.toMutableList())
        }
    } catch (_: Exception) { emptyList() }

    /** Storage is parsed once per process; expired handles are pruned on every access. */
    private fun entries(): MutableList<Entry> {
        val time = now()
        return (cache ?: load().also { cache = it }).filterTo(mutableListOf<Entry>()) { it.json.getLong("expires") > time }
    }

    private fun bound(entries: MutableList<Entry>): MutableList<Entry> {
        while (entries.size > maxHandles) entries.removeAt(0)
        var total = entries.sumOf { it.chars } + 1
        while (total > maxStoredChars && entries.size > 1) total -= entries.removeAt(0).chars
        return entries
    }

    private fun serialise(entries: List<Entry>): String = JSONArray(entries.map { it.json }).toString()

    // Caller holds this. Deferred mode answers before the disk write lands.
    private fun persist(entries: List<Entry>): Boolean {
        val schedule = background ?: return persistNow(entries)
        cache = entries
        revision++
        schedule { flush() }
        return true
    }

    // Caller holds this. Failed writes leave the cached state untouched.
    private fun persistNow(entries: List<Entry>): Boolean {
        if (!write(serialise(entries))) return false
        cache = entries
        revision++
        persistedRevision = revision
        return true
    }

    /** Writes the newest cached state once; queued duplicates become no-ops. */
    fun flush(): Boolean = synchronized(writeLock) {
        val (target, snapshot) = synchronized(this) {
            if (persistedRevision == revision) return true
            revision to cache.orEmpty()
        }
        val written = write(serialise(snapshot))
        if (written) synchronized(this) { persistedRevision = maxOf(persistedRevision, target) }
        written
    }

    /** Parses storage now so the first render does not; call from the writer thread. */
    @Synchronized fun warm() { entries() }

    @Synchronized fun issue(notification: Int, purpose: String, value: JSONObject): String? {
        if (purpose !in setOf(actionPurpose, mainPurpose, dismissPurpose, navigationPurpose) || NotificationInteractionSchema.parse(value.toString()) == null) return null
        if (purpose == navigationPurpose && value.optString("choice").isNotEmpty()) return null
        val entries = entries()
        if (purpose == navigationPurpose) {
            val index = entries.indexOfFirst {
                it.json.optString("purpose") == navigationPurpose && it.json.optInt("notification") == notification &&
                    it.value().optString("chat") == value.optString("chat")
            }
            if (index >= 0) {
                val existing = JSONObject(entries[index].json.toString()).put("value", JSONObject(value.toString()))
                entries[index] = Entry(existing)
                return if (persist(bound(entries))) existing.getString("token") else null
            }
        }
        val token = UUID.randomUUID().toString()
        val ttl = if (purpose == mainPurpose) 5 * 60 * 1000L else 7 * 24 * 60 * 60 * 1000L
        entries.add(Entry(JSONObject().put("token", token).put("purpose", purpose).put("notification", notification)
            .put("expires", if (purpose == navigationPurpose) Long.MAX_VALUE else now() + ttl)
            .put("value", JSONObject(value.toString()))))
        return if (persist(bound(entries))) token else null
    }

    fun consume(token: String?, purpose: String): JSONObject? {
        if (token == null || token.length != 36 || !tokenPattern.matches(token)) return null
        return synchronized(writeLock) {
            synchronized(this) {
                val entries = entries()
                val index = entries.indexOfFirst { it.json.optString("token") == token && it.json.optString("purpose") == purpose }
                if (index < 0) return null
                val entry = entries.removeAt(index)
                // Never deliver an action unless its deletion is durably acknowledged.
                if (persistNow(entries)) JSONObject(entry.value().toString()) else null
            }
        }
    }

    @Synchronized fun readNavigation(token: String?): JSONObject? {
        if (token == null || token.length != 36 || !tokenPattern.matches(token)) return null
        return entries().firstOrNull {
            it.json.optString("token") == token && it.json.optString("purpose") == navigationPurpose &&
                it.value().optString("choice").isEmpty()
        }?.let { JSONObject(it.value().toString()) }
    }

    // Android can capture a PendingIntent before replacement, then start its
    // activity after replacement. Navigation carries no decision authority and
    // must survive both sides of that handoff. Tokens stay bounded/single-use.
    private fun navigation(entry: Entry): Boolean =
        entry.json.optString("purpose") in setOf(actionPurpose, mainPurpose) &&
            entry.value().optString("choice").isEmpty()

    private fun retainNavigation(entry: Entry): Entry {
        if (!navigation(entry) || entry.json.optString("purpose") != actionPurpose) return entry
        val expires = minOf(entry.json.getLong("expires"), now() + 5 * 60 * 1000L)
        if (expires == entry.json.getLong("expires")) return entry
        return Entry(JSONObject(entry.json.toString()).put("expires", expires))
    }

    @Synchronized fun invalidate(notification: Int): Boolean =
        persist(entries().mapNotNull { entry ->
            when {
                entry.json.optInt("notification") != notification || entry.json.optString("purpose") == navigationPurpose -> entry
                navigation(entry) -> retainNavigation(entry)
                else -> null
            }
        })

    @Synchronized fun replace(notification: Int, payload: String?, revision: String?): Boolean =
        persist(entries().mapNotNull { entry ->
            when {
                entry.json.optInt("notification") != notification || entry.json.optString("purpose") == navigationPurpose -> entry
                navigation(entry) -> retainNavigation(entry)
                // Locked approval review still requires the exact revision.
                entry.json.optString("purpose") == mainPurpose &&
                    entry.value().optString("payload") == payload &&
                    entry.value().optString("revision") == revision -> entry
                else -> null
            }
        })
}

/** The slice of SharedPreferences the notification stores need; a seam for JVM tests. */
internal interface StringPreferences {
    fun getString(key: String): String?
    /** Synchronous and durable (`commit()`), so it must only run on a writer thread. */
    fun commitString(key: String, value: String): Boolean
}

/** Handle persistence runs on [writer]; callers never serialise or commit on their own thread. */
internal fun notificationHandleStore(prefs: StringPreferences, writer: java.util.concurrent.Executor) =
    NotificationHandleStore(
        read = { prefs.getString("handles") },
        write = { prefs.commitString("handles", it) },
        background = { flush -> writer.execute { flush() } },
    )

/** Pending-dismissal persistence runs on [writer], same as the handle store. */
internal fun pendingDismissalQueue(prefs: StringPreferences, writer: java.util.concurrent.Executor) =
    PendingDismissalQueue(
        read = { prefs.getString("pending") },
        write = { prefs.commitString("pending", it) },
        background = { flush -> writer.execute { flush() } },
    )

/**
 * Dismissals that must reach Dart even across process death. The queue is parsed
 * once and kept in memory; every change replaces the whole list and the newest
 * state is flushed to storage in order, so an acknowledge can never be undone by
 * an older queued write.
 */
internal class PendingDismissalQueue(
    private val read: () -> String?,
    private val write: (String) -> Boolean,
    // Runs deferred persistence off the caller's thread. Null persists inline.
    private val background: ((() -> Unit) -> Unit)? = null,
) {
    private companion object {
        const val maxEntries = 512
        const val maxStoredChars = NotificationInteractionSchema.maxChars * maxEntries
    }

    private val writeLock = Any()
    private var cache: List<JSONObject>? = null
    private var revision = 0L
    private var persistedRevision = 0L

    private fun load(): List<JSONObject> = try {
        val raw = read() ?: "[]"
        if (raw.length > maxStoredChars) emptyList() else {
            val source = JSONArray(raw)
            (0 until minOf(source.length(), maxEntries)).mapNotNull { index ->
                NotificationInteractionSchema.parse(source.optJSONObject(index)?.toString())
                    ?.takeIf { it.opt("dismiss") == true }
            }
        }
    } catch (_: Exception) { emptyList() }

    private fun current(): List<JSONObject> = cache ?: load().also { cache = it }

    /** Parses storage now so the first caller does not; call from the writer thread. */
    @Synchronized fun warm() { current() }

    @Synchronized fun pending(): List<JSONObject> = current().map { JSONObject(it.toString()) }

    /** Adds [value] unless the queue is full; the write lands on the writer thread. */
    @Synchronized fun add(value: JSONObject): Boolean {
        val entries = current()
        if (entries.size >= maxEntries) return false
        return persist(entries + JSONObject(value.toString()))
    }

    @Synchronized fun acknowledge(interactionId: Any?): Boolean {
        val entries = current()
        val remaining = entries.filter { it.optString("interaction_id") != interactionId }
        return remaining.size == entries.size || persist(remaining)
    }

    // Caller holds this.
    private fun persist(entries: List<JSONObject>): Boolean {
        val schedule = background
        if (schedule == null) {
            if (!write(JSONArray(entries).toString())) return false
            cache = entries
            revision++
            persistedRevision = revision
            return true
        }
        cache = entries
        revision++
        schedule { flush() }
        return true
    }

    /** Writes the newest state once; queued duplicates become no-ops. */
    fun flush(): Boolean = synchronized(writeLock) {
        val (target, snapshot) = synchronized(this) {
            if (persistedRevision == revision) return true
            revision to cache.orEmpty()
        }
        val written = write(JSONArray(snapshot).toString())
        if (written) synchronized(this) { persistedRevision = maxOf(persistedRevision, target) }
        written
    }
}

/** External shares must carry a read grant and resolve to a different app's provider. */
internal object ExternalShareUriPolicy {
    fun allows(scheme: String?, authority: String?, providerPackage: String?, ownPackage: String, granted: Boolean): Boolean =
        scheme == "content" && !authority.isNullOrBlank() && !authority.contains('@') &&
            !providerPackage.isNullOrBlank() && providerPackage != ownPackage && granted
}
