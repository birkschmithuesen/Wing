# Fork core patches

Index of every fork change to upstream-owned files that is meant to go upstream.
Edits to upstream-owned files need Birk's go (see [AGENTS.md](AGENTS.md#fork-notes)).

## FCP-1: connection LED not held by pending-chat restoration

- **Files:** `lib/core/services/profile_workspace_controller.dart`,
  `test/profile_workspace_controller_test.dart`
- **Change:** `_performReconnect` calls `connectionStatus.endRecovery` before
  `_restorePendingForResource` (and so before the journal write and
  `_refreshSessions`), instead of only after them. It does so only when the
  profile has unrestored pending chats and the attempt is not a retry of a
  recovery that visibly failed (that retry keeps its progress shown to the end).
- **Upstream issue:** https://github.com/tarkilhk/Wing/issues/120
- **Upstream PR:** https://github.com/tarkilhk/Wing/pull/121
- **PR-candidate branch:** `upstream-fix/led-not-held-by-pending-restore-2`
- **Fork merge commit:** `b0dd5117`
- **Drop condition:** remove when upstream contains the behaviour that the
  connection indicator leaves Reconnecting once the socket and visible chat are
  live, without waiting for pending-chat restoration or the session refresh.
- **Card:** t_83c97b50

## FCP-2: one refused chat resume no longer fails the whole reconnect

- **Files:** `lib/core/services/profile_workspace_controller.dart`,
  `lib/core/services/workspace_connection_failure.dart`,
  `test/profile_workspace_controller_test.dart`
- **Change:** `_resumeRetainedChat` (reconnect) treats a `session.resume`
  refused as not owned (`4090` `SESSION_NOT_OWNED`) or as needing ownership
  coordination (`runtime_coordination_required`) as that one chat's refusal:
  the chat is marked attachment-refused and offline with the opening
  explanation, and the profile recovery continues instead of rethrowing into
  `failRecovery` (which made the server header read "Conversation unavailable").
  `isConversationAttachmentRefused` now also recognises `SESSION_NOT_OWNED`.
  `_restorePendingForResource` (pending-journal restore) handles the same
  refusal: the key is dropped from `_unrestoredPending` (the journal), because
  keeping it would retry on every reconnect and the post-restore "superseded"
  check would fail the recovery forever; an in-memory chat is marked
  attachment-refused. Plain `openSession` still rethrows a refusal to its
  one-shot callers (Health/Administration open, Alerts, shared-draft target);
  those never reach `failRecovery`, so they are not part of this patch.
  Not claimed: a busy display for a foreign running turn.
- **Upstream issue:** pending
- **PR-candidate branch:** `upstream-fix/reconnect-tolerates-refused-chat`
- **Drop condition:** remove when upstream's reconnect keeps the workspace
  connected and the chat readable when a retained chat's resume is refused as
  not owned.
- **Cards:** t_bda7ddf0, t_c68f7d17, t_d5e5e717

## FCP-3: lost `session.create` reply (t_9104e6af)

Logic in `lib/fork/lost_create.dart`; marked hooks:

| File | Hook | Fork module | Card |
| --- | --- | --- | --- |
| `lib/core/services/chat_browser_data.dart` | New chat error text in `BrowserActionSession.perform` catch | `lib/fork/lost_create.dart` | t_9104e6af |
| `lib/core/services/profile_workspace_controller.dart` | `_createOwnedChat` calls `LostCreate.create` instead of `gateway.createSession` | `lib/fork/lost_create.dart` | t_9104e6af |
| `lib/core/services/profile_workspace_controller.dart` | `_replaceExpiredDraftRuntime` calls `LostCreate.create` instead of `gateway.createSession` | `lib/fork/lost_create.dart` | t_2ec64718 |
