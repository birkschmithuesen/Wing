package com.tarkilhk.wing

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class NotificationInteractionSecurityTest {
    @Test fun conversationShortcutsCannotCarryPermissionAuthority() {
        var persisted: String? = null
        val store = NotificationHandleStore({ persisted }, { persisted = it; true })
        assertNull(store.issue(42, NotificationHandleStore.navigationPurpose, action("once")))
        val navigation = store.issue(42, NotificationHandleStore.navigationPurpose, action("", true))!!
        assertEquals("", store.readNavigation(navigation)!!.getString("choice"))
        assertNotNull(store.readNavigation(navigation))
        store.replace(42, "new revision", "new revision")
        assertEquals(navigation, store.issue(42, NotificationHandleStore.navigationPurpose, action("", true)))
        store.invalidate(42)
        assertNotNull(store.readNavigation(navigation))
        val decision = store.issue(42, NotificationHandleStore.actionPurpose, action("once"))!!
        assertNull(store.readNavigation(decision))
        assertNull(store.readNavigation("forged"))
    }

    @Test fun longApprovalPreviewsLeaveRoomForPlatformActions() {
        val command = "x".repeat(1000)
        assertEquals("x".repeat(120) + "…", NotificationInteractionSchema.approvalPreview(command, false))
        assertEquals("x".repeat(60) + "…", NotificationInteractionSchema.approvalPreview(command, true))
        assertEquals("echo first…", NotificationInteractionSchema.approvalPreview("echo first\necho second", false))
        assertEquals("echo ready", NotificationInteractionSchema.approvalPreview("echo ready", true))
    }

    @Test fun platformActionsNeverGrantHiddenOrTruncatedCommands() {
        fun actions(command: String = "echo ready", choices: List<String> = listOf("once", "deny"),
            preview: Boolean = true, busy: Boolean = false, large: Boolean = false) =
            NotificationInteractionSchema.visibleActions(mapOf("kind" to "approval", "preview" to preview,
                "expanded" to command, "choices" to choices, "submitting" to busy, "pending" to "1 approval"), large)
        assertEquals(listOf("once", "deny"), actions())
        assertEquals(listOf("once", "review", "deny"), actions(choices = listOf("once", "session", "always", "deny")))
        for (command in listOf("", "echo\nnext", "x".repeat(41), "echo…")) {
            assertEquals(listOf("review", "deny"), actions(command))
        }
        assertEquals(listOf("review", "deny"), actions(large = true))
        assertEquals(listOf("review"), actions(preview = false))
        assertEquals(emptyList<String>(), actions(busy = true))
    }

    @Test fun bodyTapCapturedByAndroidSurvivesReplacementBeforeActionActivityStarts() {
        var persisted: String? = null
        val store = NotificationHandleStore({ persisted }, { persisted = it; true })
        val original = action("", true)
        val body = store.issue(42, NotificationHandleStore.actionPurpose, original)!!
        val decision = store.issue(42, NotificationHandleStore.actionPurpose, action("once"))!!
        assertTrue(store.replace(42, original.getString("payload"), "next-revision"))
        assertEquals(original.toString(), store.consume(body, NotificationHandleStore.actionPurpose)?.toString())
        assertNull(store.consume(decision, NotificationHandleStore.actionPurpose))
    }

    @Test fun replacedBodyTapHasABoundedHandoffWindow() {
        var persisted: String? = null
        var time = 1000L
        val store = NotificationHandleStore({ persisted }, { persisted = it; true }, { time })
        val body = store.issue(42, NotificationHandleStore.actionPurpose, action("", true))!!
        store.invalidate(42)
        time += 4 * 60 * 1000
        store.invalidate(42)
        time += 60 * 1000
        assertNull(store.consume(body, NotificationHandleStore.actionPurpose))
    }

    @Test fun acceptedBodyTapSurvivesReadCancellationButPermissionChoicesDoNot() {
        var persisted: String? = null
        fun store() = NotificationHandleStore({ persisted }, { persisted = it; true })
        val navigation = store().issue(42, NotificationHandleStore.mainPurpose, action("", true))!!
        val decision = store().issue(42, NotificationHandleStore.mainPurpose, action("once", true))!!
        val privateAction = store().issue(42, NotificationHandleStore.actionPurpose, action("", true))!!
        assertTrue(store().invalidate(42))
        assertNotNull(store().consume(navigation, NotificationHandleStore.mainPurpose))
        assertNull(store().consume(navigation, NotificationHandleStore.mainPurpose))
        assertNull(store().consume(decision, NotificationHandleStore.mainPurpose))
        assertNotNull(store().consume(privateAction, NotificationHandleStore.actionPurpose))
    }

    @Test fun tappedConversationSurvivesANewerReplyBeforeMainResumes() {
        for (group in listOf(false, true)) {
            var persisted: String? = null
            fun store() = NotificationHandleStore({ persisted }, { persisted = it; true })
            val target = JSONObject().put("connection", "host").put("connection_identity", "owner")
                .put("focus", JSONObject().put("kind", "answer").put("id", "17"))
            if (group) target.put("room", "room-one")
            else target.put("profile", "default").put("session", "chat-one")
            val data = mapOf("payload" to target.toString(), "expanded" to "First reply",
                "chat" to "scoped-chat", "revision" to "answer:17", "id" to 42)
            val tap = NotificationInteractionSchema.contentTap(data)
            val action = store().issue(42, NotificationHandleStore.actionPurpose, tap)!!
            val delivered = store().consume(action, NotificationHandleStore.actionPurpose)!!
            val handoff = store().issue(42, NotificationHandleStore.mainPurpose, delivered)!!
            target.getJSONObject("focus").put("id", "18")
            assertTrue(store().replace(42, target.toString(), "answer:18"))
            assertNotNull("A newer reply must not swallow an already accepted conversation tap (group=$group)",
                store().consume(handoff, NotificationHandleStore.mainPurpose))
        }
    }

    @Test fun renderedGroupReplyCanIssueItsContentTapHandle() {
        val target = JSONObject().put("connection", "host").put("connection_identity", "owner")
            .put("room", "room-one").put("focus", JSONObject().put("kind", "answer").put("id", "17"))
        val data = mapOf("payload" to target.toString(), "expanded" to "Shared reply",
            "chat" to "room-one", "revision" to "answer:17", "id" to 42)
        var persisted: String? = null
        val store = NotificationHandleStore({ persisted }, { persisted = it; true })
        val tap = NotificationInteractionSchema.contentTap(data)
        val token = store.issue(42, NotificationHandleStore.actionPurpose, tap)
        assertNotNull("Android must be able to post a group reply with its real content tap", token)
        val delivered = store.consume(token, NotificationHandleStore.actionPurpose)!!
        assertFalse(delivered.getBoolean("review"))
        assertEquals("", delivered.getString("choice"))
        assertTrue(NotificationInteractionSchema.opensMain(delivered, true))
        assertTrue(NotificationInteractionSchema.opensMain(delivered, false))
        val mainToken = store.issue(42, NotificationHandleStore.mainPurpose, delivered)!!
        val reached = store.consume(mainToken, NotificationHandleStore.mainPurpose)!!
        assertEquals("room-one", JSONObject(reached.getString("payload")).getString("room"))
        assertNull(store.consume(token, NotificationHandleStore.actionPurpose))
        assertNull(store.consume(mainToken, NotificationHandleStore.mainPurpose))
    }

    @Test fun contentNavigationAndDirectDecisionsChooseTheirActivityHost() {
        val data = mapOf("payload" to action().getString("payload"), "expanded" to "echo ready",
            "chat" to "scoped-chat", "revision" to "approval:request-one", "id" to 42)
        val tap = NotificationInteractionSchema.contentTap(data)
        assertNotNull(NotificationInteractionSchema.parse(tap.toString()))
        assertTrue(tap.getBoolean("review"))
        assertTrue(NotificationInteractionSchema.opensMain(tap, true))
        for (choice in listOf("once", "session", "deny")) {
            val decision = NotificationInteractionSchema.action(data, choice, false)
            assertNotNull(NotificationInteractionSchema.parse(decision.toString()))
            assertFalse(NotificationInteractionSchema.opensMain(decision, true))
            assertTrue(NotificationInteractionSchema.opensMain(decision, false))
        }
        val permanentReview = NotificationInteractionSchema.action(data, "always", true)
        assertTrue(NotificationInteractionSchema.opensMain(permanentReview, true))
    }

    @Test fun localTestAlertCanIssueItsUntargetedContentTapHandle() {
        val data = mapOf("payload" to "", "expanded" to "Local alerts are working on this device.",
            "id" to 214600)
        var persisted: String? = null
        val store = NotificationHandleStore({ persisted }, { persisted = it; true })
        val tap = NotificationInteractionSchema.contentTap(data)
        assertNotNull(store.issue(214600, NotificationHandleStore.actionPurpose, tap))
        assertTrue(NotificationInteractionSchema.opensMain(tap, true))
    }

    @Test fun groupRepliesKeepRoomIdentityWithoutGainingDecisionAuthority() {
        val target = JSONObject().put("connection", "host").put("connection_identity", "owner")
            .put("room", "room-one").put("focus", JSONObject().put("kind", "answer").put("id", "17"))
        val value = action("", false).put("payload", target.toString())
        assertNotNull(NotificationInteractionSchema.parse(value.toString()))
        for (choice in listOf("once", "session", "always", "deny")) {
            assertNull(NotificationInteractionSchema.parse(JSONObject(value.toString()).put("choice", choice).toString()))
        }
        assertNull(NotificationInteractionSchema.parse(JSONObject(value.toString()).put("review", true).toString()))
        target.put("session", "private-worker")
        assertNull(NotificationInteractionSchema.parse(value.put("payload", target.toString()).toString()))
        target.remove("session")
        target.getJSONObject("focus").put("kind", "approval")
        assertNull(NotificationInteractionSchema.parse(value.put("payload", target.toString()).toString()))
    }
    @Test fun groupApprovalsAdmitOnlyFencedOneTimeOrDenyActions() {
        val target = JSONObject().put("connection", "host").put("connection_identity", "owner")
            .put("room", "room-one").put("focus", JSONObject().put("kind", "approval")
                .put("id", JSONArray().put("task").put("member").put("request").put(2).toString()))
        for (choice in listOf("", "once", "deny")) {
            val value = action(choice, false).put("payload", target.toString())
            assertNotNull(NotificationInteractionSchema.parse(value.toString()))
            assertNotNull(NotificationInteractionSchema.parse(value.put("review", true).toString()))
        }
        for (choice in listOf("session", "always")) {
            assertNull(NotificationInteractionSchema.parse(action(choice).put("payload", target.toString()).toString()))
        }
        target.getJSONObject("focus").put("id", JSONArray().put("task").put("member").put("request").put(0).toString())
        assertNull(NotificationInteractionSchema.parse(action().put("payload", target.toString()).toString()))
    }

    private fun action(choice: String = "once", review: Boolean = false): JSONObject {
        val target = JSONObject().put("connection", "host").put("connection_identity", "credential-owner")
            .put("profile", "default").put("session", "chat-one")
            .put("focus", JSONObject().put("kind", "approval").put("id", "request-one"))
        return JSONObject().put("payload", target.toString()).put("choice", choice).put("review", review)
            .put("command", "echo ready")
            .put("chat", "scoped-chat").put("revision", "approval:request-one").put("notification_id", 42)
    }

    @Test fun malformedInputsAreDiscardedWithoutThrowing() {
        for (raw in listOf(null, "", "{", "[]", "null", "false", "x".repeat(NotificationInteractionSchema.maxChars + 1))) {
            assertNull(NotificationInteractionSchema.parse(raw))
        }
        for ((key, value) in listOf("payload" to 1, "choice" to true, "choice" to "grant", "review" to "false", "command" to false, "command" to "x".repeat(801), "chat" to JSONArray(), "revision" to false)) {
            assertNull(NotificationInteractionSchema.parse(action().put(key, value).toString()))
        }
        assertNull(NotificationInteractionSchema.parse(action().put("unexpected", true).toString()))
        assertNull(NotificationInteractionSchema.parse(action().put("payload", "x".repeat(32 * 1024 + 1)).toString()))
        assertNull(NotificationInteractionSchema.parse(action().put("payload", "{").toString()))
        val target = JSONObject(action().getString("payload")).put("connection_identity", JSONObject.NULL)
        assertNull(NotificationInteractionSchema.parse(action().put("payload", target.toString()).toString()))
        target.put("connection_identity", "owner").put("focus", JSONObject().put("kind", "approval").put("id", 13))
        assertNull(NotificationInteractionSchema.parse(action().put("payload", target.toString()).toString()))
    }

    @Test fun allChoicesKeepTheirExactTargetAndReviewPolicyAcrossProcessRestart() {
        for (choice in listOf("", "once", "session", "always", "deny")) {
            for (review in listOf(false, true)) {
                var persisted: String? = null
                fun store() = NotificationHandleStore({ persisted }, { persisted = it; true })
                val source = action(choice, review)
                val token = store().issue(42, NotificationHandleStore.actionPurpose, source)!!
                source.put("choice", "deny").put("review", !review)
                    .put("payload", action().getString("payload").replace("chat-one", "chat-two"))
                    .put("revision", "different-revision")
                // The public main entry cannot accept a notification's private-action token.
                assertNull(store().consume(token, NotificationHandleStore.mainPurpose))
                val delivered = store().consume(token, NotificationHandleStore.actionPurpose)!!
                assertEquals(choice, delivered.getString("choice"))
                assertEquals(review, delivered.getBoolean("review"))
                assertEquals("approval:request-one", delivered.getString("revision"))
                assertEquals("request-one", JSONObject(delivered.getString("payload")).getJSONObject("focus").getString("id"))
                assertEquals("chat-one", JSONObject(delivered.getString("payload")).getString("session"))
                assertNull(store().consume(token, NotificationHandleStore.actionPurpose))
            }
        }
    }

    @Test fun publicHandoffsAreBoundSingleUseAndExpire() {
        var persisted: String? = null
        var time = 1000L
        fun store() = NotificationHandleStore({ persisted }, { persisted = it; true }, { time })
        val token = store().issue(42, NotificationHandleStore.mainPurpose, action("session", true))!!
        assertNull(store().consume("forged", NotificationHandleStore.mainPurpose))
        assertNull(store().consume(action().toString(), NotificationHandleStore.mainPurpose))
        assertNull(store().consume(java.util.UUID.randomUUID().toString(), NotificationHandleStore.mainPurpose))
        assertEquals("session", store().consume(token, NotificationHandleStore.mainPurpose)!!.getString("choice"))
        assertNull(store().consume(token, NotificationHandleStore.mainPurpose))
        val expired = store().issue(42, NotificationHandleStore.mainPurpose, action())!!
        time += 5 * 60 * 1000
        assertNull(store().consume(expired, NotificationHandleStore.mainPurpose))
    }

    @Test fun replacementAndCancellationRevokeOnlyTheirNotification() {
        var persisted: String? = null
        val store = NotificationHandleStore({ persisted }, { persisted = it; true })
        val old = store.issue(42, NotificationHandleStore.actionPurpose, action())!!
        val other = store.issue(43, NotificationHandleStore.actionPurpose, action())!!
        val main = store.issue(42, NotificationHandleStore.mainPurpose, action())!!
        assertTrue(store.invalidate(42))
        assertNull(store.consume(old, NotificationHandleStore.actionPurpose))
        assertNull(store.consume(main, NotificationHandleStore.mainPurpose))
        assertNotNull(store.consume(other, NotificationHandleStore.actionPurpose))
    }

    @Test fun storageFailureNeverDeliversAndCorruptStorageIsRecoverable() {
        var persisted: String? = "{"
        var allowWrite = true
        val store = NotificationHandleStore({ persisted }, { if (allowWrite) persisted = it; allowWrite })
        val token = store.issue(42, NotificationHandleStore.actionPurpose, action())!!
        allowWrite = false
        assertNull(store.consume(token, NotificationHandleStore.actionPurpose))
        assertNull(store.issue(42, NotificationHandleStore.mainPurpose, action()))
        allowWrite = true
        assertNotNull(store.consume(token, NotificationHandleStore.actionPurpose))
        persisted = JSONArray().put(JSONObject().put("expires", "tomorrow")).toString()
        assertNull(store.consume(token, NotificationHandleStore.actionPurpose))
        assertNotNull(store.issue(42, NotificationHandleStore.actionPurpose, action()))
    }

    @Test fun sameTargetRerenderPreservesLockedMainReviewButNewTargetRevokesIt() {
        var persisted: String? = null
        val store = NotificationHandleStore({ persisted }, { persisted = it; true })
        val value = action("once", true)
        val privateAction = store.issue(42, NotificationHandleStore.actionPurpose, value)!!
        val lockedReview = store.issue(42, NotificationHandleStore.mainPurpose, value)!!
        assertTrue(store.replace(42, value.getString("payload"), value.getString("revision")))
        assertNull(store.consume(privateAction, NotificationHandleStore.actionPurpose))
        assertTrue(store.consume(lockedReview, NotificationHandleStore.mainPurpose)!!.getBoolean("review"))
        val obsoleteReview = store.issue(42, NotificationHandleStore.mainPurpose, value)!!
        assertTrue(store.replace(42, value.getString("payload"), "new-revision"))
        assertNull(store.consume(obsoleteReview, NotificationHandleStore.mainPurpose))
    }

    @Test fun boundedStorageEvictsOldHandlesAndSchemaRejectsInvalidGrant() {
        var persisted: String? = null
        val store = NotificationHandleStore({ persisted }, { persisted = it; true })
        val first = store.issue(42, NotificationHandleStore.actionPurpose, action())!!
        repeat(512) { assertNotNull(store.issue(it, NotificationHandleStore.actionPurpose, action())) }
        assertEquals(512, JSONArray(persisted).length())
        assertNull(store.consume(first, NotificationHandleStore.actionPurpose))
        assertNull(store.issue(42, NotificationHandleStore.actionPurpose, action().put("review", "false")))
    }

    @Test fun handleStoreParsesStorageOnceAndPrunesExpiredHandles() {
        var persisted: String? = null
        var reads = 0
        var time = 1000L
        val store = NotificationHandleStore({ reads++; persisted }, { persisted = it; true }, { time })
        val expiring = store.issue(42, NotificationHandleStore.mainPurpose, action())!!
        repeat(20) { assertTrue(store.replace(43, null, null)); assertNotNull(store.issue(43, NotificationHandleStore.actionPurpose, action())) }
        assertTrue(store.invalidate(43))
        assertEquals(1, reads)
        time += 5 * 60 * 1000
        assertNotNull(store.issue(44, NotificationHandleStore.actionPurpose, action()))
        assertFalse(persisted!!.contains(expiring))
        assertEquals(1, JSONArray(persisted).length())
    }

    @Test fun deferredWriterPersistsOffTheCallerAndRoundTripsAcrossRestart() {
        var persisted: String? = null
        var writes = 0
        val queued = mutableListOf<() -> Unit>()
        val store = NotificationHandleStore({ persisted }, { writes++; persisted = it; true },
            background = { queued.add(it) })
        val token = store.issue(42, NotificationHandleStore.actionPurpose, action())!!
        val navigation = store.issue(42, NotificationHandleStore.navigationPurpose, action("", true))!!
        assertTrue(store.replace(42, action().getString("payload"), "approval:request-one"))
        assertEquals(0, writes)
        assertNull(persisted)
        queued.forEach { it() }
        queued.clear()
        // Coalesced: later tasks see the newest state already persisted.
        assertEquals(1, writes)
        val restarted = NotificationHandleStore({ persisted }, { persisted = it; true })
        assertEquals("chat-one", JSONObject(restarted.readNavigation(navigation)!!.getString("payload")).getString("session"))
        assertNull(restarted.consume(token, NotificationHandleStore.actionPurpose))
    }

    @Test fun deferredWriterNeverResurrectsAConsumedHandle() {
        var persisted: String? = null
        val queued = mutableListOf<() -> Unit>()
        fun store() = NotificationHandleStore({ persisted }, { persisted = it; true }, background = { queued.add(it) })
        val live = store()
        val token = live.issue(42, NotificationHandleStore.actionPurpose, action())!!
        // Consumption is durable before delivery, even with writes still queued.
        assertNotNull(live.consume(token, NotificationHandleStore.actionPurpose))
        assertFalse(persisted.orEmpty().contains(token))
        queued.forEach { it() }
        assertFalse(persisted.orEmpty().contains(token))
        assertNull(store().consume(token, NotificationHandleStore.actionPurpose))
        assertNull(live.consume(token, NotificationHandleStore.actionPurpose))
    }

    @Test fun storedHandlesStayFarBelowAMegabyte() {
        var persisted: String? = null
        val store = NotificationHandleStore({ persisted }, { persisted = it; true })
        val target = JSONObject(action().getString("payload"))
            .put("profile", "p".repeat(4000)).put("session", "s".repeat(4000)).put("connection", "c".repeat(4000))
        val large = action().put("payload", target.toString())
        var last = ""
        repeat(200) { last = store.issue(it, NotificationHandleStore.actionPurpose, large)!! }
        assertTrue(persisted!!.length <= 512 * 1024)
        assertNotNull(store.consume(last, NotificationHandleStore.actionPurpose))
    }

    @Test fun consumeWritesTheRemovalDurablyEvenWhileDeferredWritesAreQueued() {
        var persisted: String? = null
        var allowWrite = true
        val queued = mutableListOf<() -> Unit>()
        val store = NotificationHandleStore({ persisted }, { if (allowWrite) persisted = it; allowWrite },
            background = { queued.add(it) })
        val token = store.issue(42, NotificationHandleStore.actionPurpose, action())!!
        queued.forEach { it() }
        queued.clear()
        assertTrue(persisted!!.contains(token))
        val other = store.issue(43, NotificationHandleStore.actionPurpose, action())!!
        assertNotNull(store.consume(token, NotificationHandleStore.actionPurpose))
        // Nothing queued has run: only a synchronous write can have removed it.
        assertFalse(persisted!!.contains(token))
        allowWrite = false
        assertNull("A failed durable write must never deliver",
            store.consume(other, NotificationHandleStore.actionPurpose))
    }

    @Test fun failedDeferredFlushIsRetriedByTheNextFlush() {
        var persisted: String? = null
        var allowWrite = false
        val queued = mutableListOf<() -> Unit>()
        val store = NotificationHandleStore({ persisted }, { if (allowWrite) persisted = it; allowWrite },
            background = { queued.add(it) })
        val token = store.issue(42, NotificationHandleStore.actionPurpose, action())!!
        queued.forEach { it() }
        queued.clear()
        assertNull(persisted)
        allowWrite = true
        assertTrue(store.flush())
        assertTrue(persisted.orEmpty().contains(token))
    }

    @Test fun staleQueuedFlushCannotRestoreATokenConsumedDuringItsWrite() {
        val persisted = java.util.concurrent.atomic.AtomicReference<String?>(null)
        val blockNextWrite = java.util.concurrent.atomic.AtomicBoolean(false)
        val flushWriting = java.util.concurrent.CountDownLatch(1)
        val release = java.util.concurrent.CountDownLatch(1)
        val queued = mutableListOf<() -> Unit>()
        val store = NotificationHandleStore({ persisted.get() }, { value ->
            if (blockNextWrite.compareAndSet(true, false)) {
                flushWriting.countDown()
                release.await(10, java.util.concurrent.TimeUnit.SECONDS)
            }
            persisted.set(value)
            true
        }, background = { queued.add(it) })
        val token = store.issue(42, NotificationHandleStore.actionPurpose, action())!!
        blockNextWrite.set(true)
        // The flush snapshots the state that still holds the token, then blocks inside write.
        val flusher = Thread { queued.forEach { it() } }.apply { start() }
        assertTrue(flushWriting.await(10, java.util.concurrent.TimeUnit.SECONDS))
        val consumed = java.util.concurrent.atomic.AtomicReference<JSONObject?>(null)
        val consumer = Thread { consumed.set(store.consume(token, NotificationHandleStore.actionPurpose)) }.apply { start() }
        // Either consume waits for the in-flight flush (BLOCKED) or it raced past it (TERMINATED).
        val deadline = System.currentTimeMillis() + 10_000
        while (consumer.state != Thread.State.BLOCKED && consumer.state != Thread.State.TERMINATED &&
            System.currentTimeMillis() < deadline) Thread.sleep(1)
        release.countDown()
        flusher.join(10_000)
        consumer.join(10_000)
        assertNotNull(consumed.get())
        assertFalse("The stale flush must not land after the consume", persisted.get().orEmpty().contains(token))
    }

    private fun storedHandles(count: Int): Pair<String, List<String>> {
        val target = JSONObject(action().getString("payload"))
            .put("profile", "p".repeat(4000)).put("session", "s".repeat(4000)).put("connection", "c".repeat(4000))
        val value = action().put("payload", target.toString())
        val tokens = List(count) { java.util.UUID.randomUUID().toString() }
        val expires = System.currentTimeMillis() + 60 * 60 * 1000L
        val raw = JSONArray().apply {
            tokens.forEachIndexed { index, token ->
                put(JSONObject().put("token", token).put("purpose", NotificationHandleStore.actionPurpose)
                    .put("notification", index).put("expires", expires).put("value", JSONObject(value.toString())))
            }
        }.toString()
        return raw to tokens
    }

    @Test fun storeWrittenUnderTheOldFourMegabyteBoundIsStillRead() {
        val (raw, tokens) = storedHandles(50)
        assertTrue(raw.length > 512 * 1024 && raw.length < 4 * 1024 * 1024)
        var persisted: String? = raw
        val store = NotificationHandleStore({ persisted }, { persisted = it; true })
        assertNotNull("A still-valid handle from a pre-bound store must stay usable",
            store.consume(tokens.last(), NotificationHandleStore.actionPurpose))
        assertTrue(persisted!!.length <= 512 * 1024)
    }

    @Test fun legacyStoreIsTrimmedToTheNewBoundOnItsFirstWrite() {
        val (raw, tokens) = storedHandles(300)
        assertTrue(raw.length > 3 * 1024 * 1024 && raw.length <= 4 * 1024 * 1024)
        var persisted: String? = raw
        val store = NotificationHandleStore({ persisted }, { persisted = it; true })
        // replace and invalidate do not bound by themselves; the trim must happen on load.
        assertTrue(store.replace(9999, null, null))
        assertTrue(persisted!!.length <= 512 * 1024)
        assertNotNull(store.consume(tokens.last(), NotificationHandleStore.actionPurpose))
    }

    private class RecordingWriter {
        val threads = java.util.Collections.synchronizedList(mutableListOf<Thread>())
        val values = java.util.concurrent.ConcurrentHashMap<String, String>()
        val executor: java.util.concurrent.ExecutorService = java.util.concurrent.Executors.newSingleThreadExecutor()
        /** Fake prefs: reads/commits one slot per key and records the committing thread. */
        val prefs: NotificationPrefs = object : NotificationPrefs {
            override fun getString(key: String): String? = values[key]
            override fun commitString(key: String, value: String): Boolean {
                threads.add(Thread.currentThread()); values[key] = value; return true
            }
        }
        fun drain() { executor.submit {}.get(10, java.util.concurrent.TimeUnit.SECONDS) }
    }

    @Test fun productionHandleStoreWritesOnTheWriterThreadOnly() {
        val writer = RecordingWriter()
        try {
            val store = deferredHandleStore(writer.prefs, writer.executor)
            val token = store.issue(42, NotificationHandleStore.actionPurpose, action())!!
            assertTrue(store.replace(43, null, null))
            assertTrue(store.invalidate(44))
            writer.drain()
            assertTrue(writer.threads.isNotEmpty())
            assertFalse("issue/replace/invalidate must not write on the caller",
                writer.threads.contains(Thread.currentThread()))
            assertTrue(writer.values.getValue("handles").contains(token))
        } finally { writer.executor.shutdownNow() }
    }

    private fun dismissal(id: String) = JSONObject().put("dismiss", true).put("chat", "scoped-chat")
        .put("revision", "rev").put("interaction_id", id)

    @Test fun productionDismissalQueueWritesOnTheWriterThreadOnly() {
        val writer = RecordingWriter()
        try {
            val queue = deferredDismissalQueue(writer.prefs, writer.executor)
            queue.add(dismissal("a"))
            queue.acknowledge("missing")
            writer.drain()
            assertTrue(writer.threads.isNotEmpty())
            assertFalse("Dismissal persistence must not write on the caller",
                writer.threads.contains(Thread.currentThread()))
            assertEquals("a", JSONArray(writer.values.getValue("pending")).getJSONObject(0).getString("interaction_id"))
        } finally { writer.executor.shutdownNow() }
    }

    // m14a/q14a: ChatNotifications gets both stores from productionNotificationStores only.
    @Test fun productionNotificationStoresNeverCommitOnTheCallerThread() {
        val writer = RecordingWriter()
        try {
            val stores = productionNotificationStores(writer.prefs, writer.executor)
            val token = stores.handles.issue(42, NotificationHandleStore.actionPurpose, action())!!
            assertTrue(stores.handles.replace(43, null, null))
            assertTrue(stores.handles.invalidate(44))
            stores.dismissals.add(dismissal("a"))
            stores.dismissals.acknowledge("a")
            writer.drain()
            assertTrue(writer.threads.isNotEmpty())
            assertFalse("Stores built for ChatNotifications must not commit on the caller",
                writer.threads.contains(Thread.currentThread()))
            assertTrue(writer.values.getValue("handles").contains(token))
            assertTrue(writer.values.containsKey("pending"))
        } finally { writer.executor.shutdownNow() }
    }

    // m14a/q14a at the call site: ChatNotifications must not construct the stores itself.
    @Test fun chatNotificationsBuildsStoresOnlyThroughTheProductionSeam() {
        val source = java.io.File("src/main/kotlin/com/tarkilhk/wing/ChatNotifications.kt")
        assertTrue("run from the android/app module dir", source.isFile)
        val text = source.readText()
        assertTrue(text.contains("productionNotificationStores("))
        assertFalse("direct store construction bypasses the deferred writer", text.contains("NotificationHandleStore("))
        assertFalse("direct queue construction bypasses the deferred writer", text.contains("PendingDismissalQueue("))
        assertFalse(text.contains("deferredHandleStore("))
        assertFalse(text.contains("deferredDismissalQueue("))
    }

    @Test fun failedDismissalFlushIsRetriedByTheNextFlush() {
        var persisted: String? = null
        var allowWrite = false
        val queued = mutableListOf<() -> Unit>()
        val queue = PendingDismissalQueue({ persisted }, { if (allowWrite) persisted = it; allowWrite }) { queued.add(it) }
        queue.add(dismissal("a"))
        queued.forEach { it() }
        queued.clear()
        assertNull(persisted)
        allowWrite = true
        assertTrue(queue.flush())
        assertEquals("a", JSONArray(persisted).getJSONObject(0).getString("interaction_id"))
    }

    // q7: the guard, not the parser, must reject an oversized blob. Trailing whitespace keeps
    // the JSON valid, so without the guard the leading dismissal would be parsed and returned.
    @Test fun oversizedDismissalStorageIsDiscardedWithoutParsing() {
        val max = NotificationInteractionSchema.maxChars * 512
        val entry = JSONArray().put(dismissal("a")).toString()
        val within = entry + " ".repeat(max - entry.length)
        val oversized = within + " "
        assertEquals(max, within.length)
        assertEquals(listOf("a"), PendingDismissalQueue({ within }, { true }) { it() }.all().map { it.getString("interaction_id") })
        assertEquals(emptyList<JSONObject>(), PendingDismissalQueue({ oversized }, { true }) { it() }.all())
    }

    @Test fun pendingDismissalsSurviveRestartAndKeepAcknowledgementOrder() {
        var persisted: String? = null
        var writes = 0
        val queued = mutableListOf<() -> Unit>()
        fun queue() = PendingDismissalQueue({ persisted }, { writes++; persisted = it; true }) { queued.add(it) }
        val live = queue()
        live.add(dismissal("a"))
        live.add(dismissal("b"))
        live.acknowledge("a")
        assertEquals(0, writes)
        assertEquals(listOf("b"), live.all().map { it.getString("interaction_id") })
        queued.forEach { it() }
        queued.clear()
        assertEquals(1, writes)
        assertEquals(listOf("b"), queue().all().map { it.getString("interaction_id") })
        // An acknowledgement queued after an add removes it even before either write runs.
        live.add(dismissal("c"))
        live.acknowledge("b")
        live.acknowledge("c")
        queued.forEach { it() }
        assertEquals(emptyList<String>(), queue().all().map { it.getString("interaction_id") })
    }

    @Test fun pendingDismissalQueueDiscardsInvalidStorageAndStaysBounded() {
        var persisted: String? = JSONArray().put(dismissal("a")).put(action()).put(JSONObject().put("dismiss", "yes")).toString()
        val queued = mutableListOf<() -> Unit>()
        val queue = PendingDismissalQueue({ persisted }, { persisted = it; true }) { queued.add(it) }
        assertEquals(listOf("a"), queue.all().map { it.getString("interaction_id") })
        queue.all().first().put("interaction_id", "mutated")
        assertEquals("a", queue.all().first().getString("interaction_id"))
        repeat(600) { queue.add(dismissal("x$it")) }
        assertEquals(512, queue.all().size)
        queued.forEach { it() }
        assertEquals(512, JSONArray(persisted).length())
        assertEquals(emptyList<JSONObject>(), PendingDismissalQueue({ "{" }, { true }) { it() }.all())
    }

    @Test fun dismissalsAreSchemaChecked() {
        val dismissal = JSONObject().put("dismiss", true).put("chat", "scoped-chat").put("revision", "rev")
        assertNotNull(NotificationInteractionSchema.parse(dismissal.toString()))
        var persisted: String? = null
        val store = NotificationHandleStore({ persisted }, { persisted = it; true })
        val token = store.issue(42, NotificationHandleStore.dismissPurpose, dismissal)!!
        assertNull(store.consume(token, NotificationHandleStore.mainPurpose))
        assertTrue(store.consume(token, NotificationHandleStore.dismissPurpose)!!.getBoolean("dismiss"))
        assertNull(store.consume(token, NotificationHandleStore.dismissPurpose))
        assertNull(NotificationInteractionSchema.parse(dismissal.put("choice", "once").toString()))
        assertNotNull(NotificationInteractionSchema.parse(JSONObject().put("payload", "").put("choice", "").put("review", true).put("command", "").toString()))
    }
}
