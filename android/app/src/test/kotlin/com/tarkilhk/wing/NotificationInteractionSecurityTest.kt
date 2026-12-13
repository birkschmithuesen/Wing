package com.tarkilhk.wing

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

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

    // --- Mutation-killing tests for the off-main-thread persistence (t_63bc7a27) ---

    private fun bigAction(): JSONObject {
        val target = JSONObject(action().getString("payload"))
            .put("profile", "p".repeat(4000)).put("session", "s".repeat(4000)).put("connection", "c".repeat(4000))
        return action().put("payload", target.toString())
    }

    /** A stored handle array of at least [minChars] characters whose entries are all valid. */
    private fun storedHandles(minChars: Int): Pair<String, List<String>> {
        val tokens = mutableListOf<String>()
        val array = JSONArray()
        while (array.toString().length < minChars) {
            val token = java.util.UUID.randomUUID().toString()
            tokens.add(token)
            array.put(JSONObject().put("token", token).put("purpose", NotificationHandleStore.actionPurpose)
                .put("notification", tokens.size).put("expires", 10_000_000L).put("value", bigAction()))
        }
        return array.toString() to tokens
    }

    @Test fun consumeWritesItsDeletionBeforeDeliveryEvenWhenPersistenceIsDeferred() {
        var persisted: String? = null
        var allowWrite = true
        val queued = mutableListOf<() -> Unit>()
        val store = NotificationHandleStore({ persisted }, { if (allowWrite) persisted = it; allowWrite },
            background = { queued.add(it) })
        val token = store.issue(42, NotificationHandleStore.actionPurpose, action())!!
        assertTrue(queued.isNotEmpty())
        assertNotNull(store.consume(token, NotificationHandleStore.actionPurpose))
        // Still queued, yet the deletion already landed (not merely scheduled).
        assertEquals("[]", persisted)
        val failing = store.issue(42, NotificationHandleStore.actionPurpose, action())!!
        allowWrite = false
        assertNull("An unacknowledged deletion must not deliver", store.consume(failing, NotificationHandleStore.actionPurpose))
    }

    @Test fun failedDeferredWriteIsRetriedByTheNextFlush() {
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
        assertTrue("The failed write must not be recorded as persisted", persisted.orEmpty().contains(token))
    }

    @Test fun staleQueuedFlushCannotRestoreATokenConsumedWhileItWrites() {
        var persisted: String? = null
        val queued = mutableListOf<() -> Unit>()
        val consumed = CountDownLatch(1)
        val inFlush = CountDownLatch(1)
        val firstWrite = AtomicBoolean(true)
        val store = NotificationHandleStore({ persisted }, {
            // The queued flush writes its (stale) snapshot slowly; a consume races it.
            if (Thread.currentThread().name == "flusher" && firstWrite.getAndSet(false)) {
                inFlush.countDown()
                consumed.await(400, TimeUnit.MILLISECONDS)
            }
            persisted = it
            true
        }, background = { queued.add(it) })
        val token = store.issue(42, NotificationHandleStore.actionPurpose, action())!!
        val flusher = Thread({ queued.forEach { it() } }, "flusher").apply { start() }
        assertTrue(inFlush.await(5, TimeUnit.SECONDS))
        val consumer = Thread({
            store.consume(token, NotificationHandleStore.actionPurpose)
            consumed.countDown()
        }, "consumer").apply { start() }
        flusher.join(5000)
        consumer.join(5000)
        assertFalse("A stale snapshot must not resurrect a consumed handle", persisted.orEmpty().contains(token))
    }

    @Test fun storeLargerThanTheCurrentBoundButWithinLegacyLimitIsStillRead() {
        val (raw, tokens) = storedHandles(600 * 1024)
        assertTrue(raw.length > 512 * 1024 && raw.length < 4 * 1024 * 1024)
        var persisted: String? = raw
        val store = NotificationHandleStore({ persisted }, { persisted = it; true }, { 1000L })
        assertNotNull(store.consume(tokens.last(), NotificationHandleStore.actionPurpose))
        assertTrue(persisted!!.length <= 512 * 1024)
    }

    @Test fun legacyStoreIsTrimmedToTheBoundOnTheFirstWriteOfAnyKind() {
        val (raw, _) = storedHandles(2 * 1024 * 1024)
        var persisted: String? = raw
        val store = NotificationHandleStore({ persisted }, { persisted = it; true }, { 1000L })
        // invalidate() does not bound by itself; only the legacy read does.
        assertTrue(store.invalidate(-1))
        assertTrue(persisted!!.length <= 512 * 1024)
        assertTrue(JSONArray(persisted).length() > 0)
    }

    @Test fun handleStoreWritesNeverRunOnTheCallingThread() {
        var persisted: String? = null
        val writeThreads = java.util.Collections.synchronizedList(mutableListOf<Thread>())
        val prefs = object : StringPreferences {
            override fun getString(key: String) = persisted
            override fun commitString(key: String, value: String): Boolean {
                writeThreads.add(Thread.currentThread()); persisted = value; return true
            }
        }
        val writer = Executors.newSingleThreadExecutor()
        val store = notificationHandleStore(prefs, writer)
        assertNotNull(store.issue(42, NotificationHandleStore.actionPurpose, action()))
        writer.shutdown()
        assertTrue(writer.awaitTermination(5, TimeUnit.SECONDS))
        assertEquals(1, writeThreads.size)
        assertNotSame(Thread.currentThread(), writeThreads[0])
    }

    @Test fun warmParsesStorageOnceSoLaterOperationsDoNotRead() {
        var reads = 0
        val store = NotificationHandleStore({ reads++; null }, { true })
        store.warm()
        store.issue(42, NotificationHandleStore.actionPurpose, action())
        assertEquals(1, reads)
    }

    private fun dismissal(chat: String = "scoped-chat") = JSONObject().put("dismiss", true).put("chat", chat)
        .put("revision", "rev").put("interaction_id", java.util.UUID.randomUUID().toString())

    @Test fun pendingDismissalsPersistOffTheCallingThreadAndSurviveRestart() {
        var persisted: String? = null
        val writeThreads = java.util.Collections.synchronizedList(mutableListOf<Thread>())
        val prefs = object : StringPreferences {
            override fun getString(key: String) = persisted
            override fun commitString(key: String, value: String): Boolean {
                writeThreads.add(Thread.currentThread()); persisted = value; return true
            }
        }
        val writer = Executors.newSingleThreadExecutor()
        val queue = pendingDismissalQueue(prefs, writer)
        val first = dismissal("one")
        val second = dismissal("two")
        assertTrue(queue.add(first))
        assertTrue(queue.add(second))
        assertEquals(2, queue.pending().size)
        writer.shutdown()
        assertTrue(writer.awaitTermination(5, TimeUnit.SECONDS))
        assertTrue(writeThreads.isNotEmpty())
        assertTrue(writeThreads.none { it === Thread.currentThread() })
        val restarted = PendingDismissalQueue({ persisted }, { true })
        assertEquals(listOf("one", "two"), restarted.pending().map { it.getString("chat") })
    }

    @Test fun acknowledgeAfterAddIsNeverUndoneByAnOlderQueuedWrite() {
        var persisted: String? = null
        val queued = mutableListOf<() -> Unit>()
        val queue = PendingDismissalQueue({ persisted }, { persisted = it; true }, background = { queued.add(it) })
        val first = dismissal("one")
        val second = dismissal("two")
        queue.add(first)
        queue.add(second)
        queue.acknowledge(first.getString("interaction_id"))
        assertNull(persisted)
        queued.forEach { it() }
        assertEquals(listOf("two"), JSONArray(persisted).let { a -> (0 until a.length()).map { a.getJSONObject(it).getString("chat") } })
        assertEquals(listOf("two"), queue.pending().map { it.getString("chat") })
        assertTrue(queue.acknowledge("unknown"))
        assertEquals(1, queue.pending().size)
    }

    @Test fun pendingDismissalsAreBoundedAndInvalidStoredEntriesDropped() {
        val stored = JSONArray().put(dismissal("keep")).put(JSONObject().put("dismiss", true).put("chat", "no revision"))
            .put(action()).toString()
        val queue = PendingDismissalQueue({ stored }, { true })
        assertEquals(listOf("keep"), queue.pending().map { it.getString("chat") })
        repeat(511) { assertTrue(queue.add(dismissal("c$it"))) }
        assertFalse(queue.add(dismissal("overflow")))
        assertEquals(512, queue.pending().size)
        assertTrue(PendingDismissalQueue({ "{" }, { true }).pending().isEmpty())
    }

    @Test fun failedPendingDismissalWriteIsRetriedByTheNextFlush() {
        var persisted: String? = null
        var allowWrite = false
        val queued = mutableListOf<() -> Unit>()
        val queue = PendingDismissalQueue({ persisted }, { if (allowWrite) persisted = it; allowWrite }, background = { queued.add(it) })
        queue.add(dismissal("one"))
        queued.forEach { it() }
        assertNull(persisted)
        allowWrite = true
        assertTrue(queue.flush())
        assertTrue(persisted.orEmpty().contains("one"))
    }
}
