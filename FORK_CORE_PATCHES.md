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

## FCP-2: lost `session.create` reply (t_9104e6af)

Logic in `lib/fork/lost_create.dart`; marked hooks:

| File | Hook | Fork module | Card |
| --- | --- | --- | --- |
| `lib/core/services/chat_browser_data.dart` | New chat error text in `BrowserActionSession.perform` catch | `lib/fork/lost_create.dart` | t_9104e6af |
| `lib/core/services/profile_workspace_controller.dart` | `_createOwnedChat` calls `LostCreate.create` instead of `gateway.createSession` | `lib/fork/lost_create.dart` | t_9104e6af |
| `lib/core/services/profile_workspace_controller.dart` | `_replaceExpiredDraftRuntime` calls `LostCreate.create` instead of `gateway.createSession` | `lib/fork/lost_create.dart` | t_2ec64718 |
