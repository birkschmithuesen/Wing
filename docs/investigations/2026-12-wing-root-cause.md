# Root cause: Wing latency (about 10 s to green) and voice re-arm failures

Card t_3e27f020, 2026-12-01. Investigation only: no product change, no fix. Evidence levels: **proven** (a test, log or command output demonstrates it), **likely** (unambiguous from code, not executed), **hypothesis** (plausible, needs device evidence). `ANNAHME:` marks an assumption. Anything not measurable here says so and gives the reproduce command.

## 0. Build versus worktree (read this first)

- The phone runs **`ba4a00a1`** (in `origin/voice-offline`). The worktree base `8cfc735f` ("archive: worktree state before reclaim", t_921314f8) is NOT that build. It deletes about 600 lines of `profile_workspace_controller.dart` and 81 lines of `server_connection_status.dart`.
  - `git merge-base ba4a00a1 HEAD` returns `43f3a2fe`; `git rev-list --count 43f3a2fe..origin/voice-offline` returns `43`.
  - `git diff --stat ba4a00a1 HEAD -- lib` (task 1): `106 files changed, 1778 insertions, 6616 deletions`.
- Every `file:line` below is cited `path:line@ba4a00a1` and was checked with `git show ba4a00a1:<path>` or `git grep -n ... ba4a00a1`. Task 1 and task 2 cited `ba4a00a1` already. Task 3 cited worktree lines; those were re-mapped (see section 9, "Line reference audit"). Files byte-identical between `ba4a00a1` and HEAD (`git diff --stat ba4a00a1 HEAD`) keep their lines.
- Differences that matter for voice: `ba4a00a1` has a `loopFocus` gate (`canListen`, card t_482d3051) in `turn_listener.dart` that HEAD lacks, and the driver and screen have shifted lines. The probe test (section 5) ran on the HEAD base of the investigation branch (it is not delivered with this report); the code paths it covers (`profile_workspace_controller.dart:10230@ba4a00a1`, driver reply handling) are the same conditions at `ba4a00a1`.
- Where the repo has no logs, no numbers are given. No device (`adb: command not found`), no Flutter (`which flutter` empty) on this host.

## 1. Summary: top causes, ranked

| # | Cause | Symptoms | Evidence |
|---|---|---|---|
| 1 | **Chat open holds the light and the record button on one serial chain** (`openNotification`): history REST, then `requireProfile()` (2 GETs), then `session.resume`, then history REST again. `beginRecovery('notification')` turns the light orange on every open, even if green. A new chat has a shorter serial chain (`requireProfile()` 2 GETs, then `session.create`) before the chat exists (section 2.2a). | 1, 3 | Gate structure **proven** by code (`profile_workspace_controller.dart:2340-2426, 5364-5451@ba4a00a1`). The attribution of "about 10 s" to this chain is a **hypothesis**: no chat-open timing exists for any step (section 2.5: success timings are not logged), and the only measured transport numbers are small (160-189 ms). The decisive measurement is the chat-open logcat in section 8, row 1. |
| 2 | **Record button gated by `!chat.runtime.opening`** in `admitsDictation` although recording is local. | 2 | **Proven by code** (`profile_workspace_controller.dart:6417-6421@ba4a00a1`, `lib/core/models/chat_runtime.dart:185@ba4a00a1`). |
| 3 | **Conversation loop ends silently, and the mic stays closed while connection state is bad**: the 8 s no-speech window ends the loop (S1), a prompt is queued while recovering/offline and no mic is opened until the reply arrives (S9, the loop is kept, not ended), screen-off hold refusals (S5-S7). | 5, 6 | S1/S9: **likely** (code + existing tests). Needs one device log for confirmation. |
| 4 | **Silent skip after a successful turn**: an empty-final-text turn is never re-armed or spoken (P1); a code-only reply is never spoken and re-arms nothing (P2). | 5 | **Proven (probe, absences only)**: no mic re-open, nothing spoken, no recording indicator (section 5). That the loop flag stays set in P1 ("zombie") and is cleared in P2 is **likely** (code: `workspace_voice_driver.dart:496@ba4a00a1`, `profile_workspace_screen.dart:618-625@ba4a00a1`); the probe asserts neither and has no positive control. |
| 5 | **Cold start serial chain** (`discover` twice, ticket, WS, ready, `session.list`, sessions, `projects.tree`, restores). Same chain feeds the image share. | 1, 4 | Chain proven by code. Total 6.8 s on 28.11 (CHANGELOG, build `43f3a2fe`, **before** the profile filter that ships in `ba4a00a1`; the cold start at `ba4a00a1` is unmeasured); per-step split unmeasured. |
| 6 | **Image share awaits `bots.refresh()` and a second `navigateProfile` before showing the chooser.** | 4 | Proven by code (`shared_draft_session.dart:226-227, 273`). No timing exists. |
| 7 | **No audible or haptic state for voice outside car mode**: only a start beep and an ack tone behind one switch. | 6 | Proven by inventory (section 6). |
| 8 | Host oversubscribed (load 18.11 on 16 cores). | 1-4 | **Hypothesis** that it adds latency. |

Rejected or contradicted: Birk's hypothesis (section 3), the ticket cost of about 1 s (measured 77-87 ms), `change_watcher` as a CPU hog (not reproducible, section 2.5).

## 2. Latency: symptoms 1-4

### 2.1 What "green" and "record enabled" wait on

Green (`ServerConnectionPhase.connected`, `server_connection_status.dart` `phase` getter around lines 112-132@ba4a00a1) requires: network available, no `_recoveries` entry for a focused owner (selected profile plus cross-cutting `initialization`, `notification`, `notification-resume`), no failed recovery, `access == available` (any successful dashboard HTTP call), `_focusedLive == available` (`ProfileGateway.connect()` -> `_liveChanged(true)`, `profile_gateway.dart:706@ba4a00a1`).

Record enabled: `profile_workspace_screen.dart:3889-3893@ba4a00a1` -> `canDictate` (`profile_workspace_controller.dart:6423@ba4a00a1`) -> `admitsDictation` (6417-6421): `admitsVoice && !opening && !commandRunning && !changingAnswer`, plus `VoiceInputController.canDictate` (`voice_input_controller.dart:76`): `!_disposed && !active && targetAvailable`. `opening` is a chat-local flag: the getter `recovery == ChatRecovery.opening` is at `lib/core/models/chat_runtime.dart:185@ba4a00a1`; it is set by `beginOpening()` at `lib/core/services/chat_runtime.dart:811@ba4a00a1` (assignment at 813) and cleared by `recovered()`/`finishOpening()`/`cancelOpening()` at 818/826/832 of that services file. In this report "controller" means `lib/core/services/profile_workspace_controller.dart`, "profile_gateway" means `lib/core/services/profile_gateway.dart`. It is NOT `connectionStatus.phase`; it is released at the same moment green is reached. `ChatRecovery.reconnecting` does not disable dictation (it blocks sending only).

### 2.2 Symptom 1 and 3: tap to green (`openNotification`, all `@ba4a00a1`)

| # | Step | file:line | Type |
|---|---|---|---|
| 1 | Create chat record (`installOfflineReading`) | controller:2332 | sync |
| 2 | `chat._runtime.beginOpening()`: **record off from here** | controller:2340 | sync |
| 3 | `connectionStatus.beginRecovery('notification')`: **light orange from here** | controller:2341 | sync |
| 4 | `_restoreDraft` | 2397 | serial, local |
| 5 | `if (!_initialized) await initialize()` (cold chain, 2.4) | 2399 | serial, cold only |
| 6 | `gateway.connect()` (no-op if the socket is open) | 2404 | serial |
| 7 | `openSession` -> `_openSession` | 2406 | serial |
| 7a | `_selectChatProfile` (profile differs or `switching`): `discover()` (2 HTTP) + `connect()` | 5264 | serial, optional |
| 7b | `refreshHistory` (REST `sessions/<id>/messages`, limit 50, `inline_images` true), awaited first | 5364 | serial |
| 7c | `resume()` = `requireProfile()` (GET `profiles` + GET `profiles/active`) then RPC `session.resume` | profile_gateway:1357/1363, controller:5390 | serial, 3 round trips |
| 7d | `_hydrate`, `_restoreDraft` | 5421 / 5432 | serial |
| 7e | `refreshSessionControl / refreshSubagents / _loadChatProject` | 5447-5449 | parallel, already `unawaited` |
| 7f | `await refreshHistory` a **second** time (REST plus `session.events.since`) | 5450 | serial |
| 7g | `chat._runtime.recovered()`: **record on** | 5451 | |
| 8 | `endRecovery('notification')`: **green** | 2417-2422 | |
| 9 | `_drainQueuedPrompts` | 2426 | after green |

### 2.2a Symptom 1, new chat (`createChat`, all `@ba4a00a1`)

Entry points: `profile_workspace_screen.dart:1219` (`controller.createChat`), `chat_browser_data.dart:1995` (new chat in a project), `shared_draft_session.dart:572/596`, `profile_workspace_controller.dart:2042/8224`.

| # | Step | file:line | Type |
|---|---|---|---|
| 1 | `createChat` -> `_writable()`, project check, `_createChat` -> `_retainWorkspaceOperation(_createOwnedChat)` | controller:4796-4840 | sync |
| 2 | `gateway.createSession`: `await requireProfile()` (GET `profiles` + GET `profiles/active`) | profile_gateway:1304 | serial, 2 round trips |
| 3 | RPC `session.create` via `_browserCommand` | profile_gateway:1306 | serial, 1 round trip |
| 4 | `_createChatRecord(... title: 'New chat')`, put into `resource._chats`, hydrate intelligence, `_observeModelControls` unawaited | controller:4875-4887 | sync |
| 5 | `await _restoreDraft(chat)` (local) | controller:4889 | serial, local |
| 6 | Publish selection (`_selectedSession = id`) | controller:4899-4900 / 4919 | sync |

What this shows:
- `createChat` never calls `beginOpening()` or `beginRecovery(...)`. The only `beginOpening()` sites are `controller:2340, 2369, 5117` and `beginRecovery('notification')` is at 2341/2351/2395 (`git grep -n "beginOpening\|beginRecovery(" ba4a00a1`). A fresh `ChatRuntime` starts with `_recovery = ChatRecovery.ready` (`lib/core/services/chat_runtime.dart:133`). So on a new chat the light does not go orange through this path, and `admitsDictation` has no `opening` term to fail once the chat exists.
- The wait before the new chat appears is `requireProfile()` (2 GETs) plus `session.create` (1 RPC): 3 serial round trips, then the chat is visible with the record button enabled. ANNAHME: `_browserCommand` needs the profile socket live (not traced further); on a cold or reconnecting socket the cold chain (2.4) is in front of this.
- No timing exists for any of these steps (success timings are not logged, 2.5). Birk's "new chat about 10 s to orange then green" is therefore not explained by this path. ANNAHME: it matches `openNotification` (2.2) if the new chat is re-opened after creation, or the cold chain. Which one applies is not traced and needs the logcat in section 8, row 1.

Symptom 3 (list to another chat) is the same chain via `openNotification`, preceded by `cancelNotificationOpen()` and generation bumps. A retained, restored chat takes a fast path (`_openSession` ~5225-5260); a fresh chat takes 7b-7f. Contributors to "sticky": the orange light on every open (`notification` is cross-cutting in `focusOwner`), 2 uncached GETs before every `resume` (`requireProfile()` at profile_gateway lines 184, 1271, 1304, 1357, 1400, 1629), two history reads per open.

### 2.3 Symptom 2: why recording does not need any of it

Recording is local; only applying the draft and sending need the chat (`captureVoiceDraft`). The coupling is purely the `!opening` term. The live-voice button is gated by `chat.runtime.offline` (stricter). A fork changelog entry (`CHANGELOG.fork.md` on `origin/voice-offline`, ~lines 808-820) fixed the case "an already-restored retained chat no longer re-enters `opening`"; a first open is not covered. Conversation-mode delivery queues a prompt when recovering/opening/offline (S9 below), it does not drop it.

### 2.4 Cold start (symptom 1 cold, prerequisite of symptom 4), serial, `controller:2799 _initialize@ba4a00a1`

1. `beginRecovery('initialization')` 2801 (orange).
2. `_resource('default').gateway.discover()` 2821: login, `GET profiles`, `GET profiles/active` (`profiles_repository.dart:64-66`).
3. `_recoverDeletedDrafts()` 2825.
4. `switchProfile(initial)` 3079: `discover()` 3096 (another 2 GETs); `gateway.connect()` 3100 = ticket POST (`connection_manager.dart:1248-1253`), WS handshake (15 s timeout, `ws_client.dart:218`), `client.capabilities`, `waitForGatewayReady` (484, 15 s), `session.list limit 1` (505), then `_liveChanged(true)` (706); `sessions(...)` 3102; `projects()` 3109; `settleProfileSelection` 3161.
5. `_finishInitialization` 2840: `workspace.initialized` 2854, `endRecovery('initialization')` 2863. `_restorePendingBatched` (2879), notification activation/reconcile (2882-2883) and `_restoreWaitingOutboxesFor` (3198) are still awaited inside `switchProfile`.

Parallel or optional: both `discover()` calls fetch the same data; `projects.tree` and `sessions` are independent; `session.list limit 1` is a readiness probe; the restores follow `initialized`.

### 2.5 Measured timings (quoted)

All from files, none newly taken. No raw cold-start logcat for 23.11, 24.11 or 28.11 exists in repo, docs, scratch, `/tmp` or `~/.hermes`.

Foreground resume, WingConnection `workspace.recovery_step` (task 1; the files are not in this repo, they are in another worktree: `/mnt/HC_Volume_106183673/projekte/wing/.worktrees/t_3874d152/evidence/t_9fa64f90-resume-logcat-20261119-2015.txt` and `.../t_3874d152/evidence/t_1dfb6c91-wingconnection-20261120-0838.txt`):

| Run | socket_connect | visible_chat_resumed | chats_resumed | sessions_refreshed |
|---|---|---|---|---|
| 19.11 20:15 (before visible-first fix) | 6 ms | 10171 ms | 30687 ms | 42077 ms |
| 19.11 20:15:59 | | 7130 ms | 29432 ms | 31858 ms |
| 20.11 08:02 | 325 ms | 325 ms | 10420 ms | 11686 ms |
| 20.11 08:10:10 | 26 ms | 27 ms | 5139 ms | 5871 ms |

```
08:10:10.032 ... "step":"visible_chat_resumed","elapsed_ms":27}
08:10:15.144 ... "step":"chats_resumed","elapsed_ms":5139}
08:10:15.876 ... "step":"sessions_refreshed","elapsed_ms":5871}
```

Transport gate, 20.11 (ticket = `credentials_requested` -> `credentials_ready`):

| Profile | ticket | connect_started -> ws.connected | ws.connected -> gateway_ready |
|---|---|---|---|
| default | 14.864747 -> 14.951881 = **87 ms** | 14.952077 -> 15.035777 = 84 ms | +9 ms |
| birk | 14.893404 -> 14.970325 = **77 ms** | 14.970495 -> 15.049774 = 79 ms | +1 ms |

`recovery_started` -> `gateway_ready` is 189 ms (default) and 160 ms (birk). The transport gate is therefore not where 7-10 s goes.

Verification of the card's measured history:

| Card claim | Status |
|---|---|
| cold start 13.3 -> 9.8 -> 8.5 -> 6.8 s; sockets 31 -> 32 -> 12 -> 9 | Partly verified (CHANGELOG.fork.md): 6.8 s / 9 sockets (28.11, `43f3a2fe`, line 87; this is **before** the profile filter that ships in `ba4a00a1`, CHANGELOG lines 86-93, so the cold start at `ba4a00a1` is unmeasured); 9.8 s / 32 sockets (24.11, `692cad01`, line 347); "~31 sockets within 1.4 s" (23.11, line 366: a 1.4 s window, not the card's 30 s window). **13.3 s and 8.5 s: unverified**, no source. |
| `ws.connected` < 0.3 s | Verified for one sample (79-84 ms, above). |
| `/api/auth/ws-ticket` about 1 s per ticket | **Contradicted** by logcat: 77-87 ms. Server mint is in-memory and sync (`dashboard_auth/routes.py:660-672`). The 1 s claim has no raw source; ANNAHME: it was serial or congested walking, not mint cost. |
| server `/login` 7-9 ms | **Unverified.** Unauthenticated probes today: `GET /` 302 in 0.0031 s; `GET /api/profiles` 401 in 0.0019 s. |
| `session.resume` rpc 0.14-1.3 s | **Unverified.** Only `gateway.rpc_failed` carries `elapsed_ms` (`_observeRequest`); success timings are not logged. |
| warm resume 0.04 s | Verified: `visible_chat_resumed` 27 ms (20.11 08:10:10). |
| `runtime_coordination_required` core fix | Not checked. |

Server side (read-only, task 1):
- Host: `nproc` 16, `top` header `load average: 18.11, 14.73, 12.87` (oversubscribed; no per-RPC server logging exists).
- Birk dashboard PID 302357 (`hermes -p birk dashboard --port 9119`): `ps -o pid,lstart,etimes,cputimes` -> `302357 Thu Nov 26 22:00:13 2026 394125 75187` = 19.1 % of one core lifetime. `top -H` four samples at 5 s: process 6.2, 5.6, 2.8, 16.0 %; `hermes-change-w` 0.0, 1.0, 1.2, 13.8 %. `hermes-change-w` 227:26 CPU min over 394125 s = 3.5 % lifetime.
- `change_watcher.py` (`tui_gateway/`, source lines 191-195, 200-220): "The mtime guard keeps the normal 0.5 s watch pass stat-only". Introduced with `cfe09695de` (2026-11-11), before the card's 23.11 measurement. The card's "60-95 % CPU hashing every 0.5 s" **cannot be reproduced** against current source and is unverified for 23.11. It still iterates `_watched_homes()` (all served profiles) every 0.5 s for `sessions.changed` / `groups.changed`; cheap when idle, not free.
- Event-loop stalls: last `ws write slow (loop stalled >10.0s) peer=100.95.122.67:49338` on 2026-11-26 11:35:55; none since the 26.11 22:00 restart. Earlier: `event loop stalled 129.8s` (11-03), `182.3s` (11-04).
- Server provenance: the live dashboard runs `748c59e088`, which is not an ancestor of NousResearch `origin/main` (`git merge-base --is-ancestor` exits 1 in `/mnt/HC_Volume_106183673/hermes/hermes-agent`, checked by the reviewer). The server-side observations in this section therefore come from a **non-stock** build and may not transfer to stock Hermes. (`defer_history` itself is on upstream `origin/main`, commit `d76799539b`.)
- The dashboard runs code `748c59e088` while the checkout is `62bd98f471` (`GET /api/model/options refused: This process is running code from 748c59e088 ...`).
- Messaging gateway PID 300737: main thread 99.9 %, 12115 s CPU in 13418 s. ANNAHME: not on Wing's path (Wing uses the dashboard at 9119 per `ws_ticket_minted` in `dashboard-auth.log`).
- `session.resume` server behaviour (`tui_gateway/methods_session.py`): Wing sends `omit_messages: true` (`profile_gateway.dart:1363@ba4a00a1`). Default cold resume still does `ctx.restore()` (560-563) and `_schedule_agent_build` off the response path (`_resume_cold` 862-881). Wing never sends `defer_history`; `_resume_deferred` (841-859) returns a bounded ack and hydrates in the background.

### 2.6 Symptom 4: image share (`shared_draft_session.dart`, identical in HEAD and `ba4a00a1`)

| Step | file:line | Type |
|---|---|---|
| Review claimed only when `_ready` (`_profileNotifications.initialize()`) and `!_entry.state.opening` | 177-185 | serial |
| `_entry.prepare(connection)` | 215; `workspace_entry_session.dart:163` | serial |
| `controller.initialize()` if `discovery == null`: full cold chain (2.4) | 223 | serial, cold |
| `bots.refresh()` awaited before the chooser (`bots_session.dart:872-940`) | 226-227 | serial, **optional for choosing a chat** |
| `prepareSharedDraftTarget(key)`: full `openSession` when a remembered target exists | 246 | serial, optional |
| `controller.navigateProfile(profile)` (`switchProfile`: discover x2, connect, sessions, projects) | 273 | serial |
| Chooser shown (`return true`) | 313 | |

A cold share pays: app start, the 2.4 chain, `bots.refresh()`, then `navigateProfile` which repeats discover/sessions/projects. No timing exists. Reproduce in section 8.

### 2.7 Gates table

| Gate | file:line@ba4a00a1 | Waits on | Measured | Parallel / optional? |
|---|---|---|---|---|
| `beginRecovery('notification')` (orange) | controller:2341 | the whole `openNotification` chain | not measured per chat | Optional for an already-connected profile; local to the chat |
| `runtime.opening` (record off) | controller:2340; `models/chat_runtime.dart`:185, `services/chat_runtime.dart`:811 | `recovered()` after history + resume + history | none | Not needed for recording |
| New chat: `requireProfile()` + `session.create` (chat does not exist before) | profile_gateway:1304, 1306; controller:4855 | 2 GETs + 1 RPC, serial; no `opening`, no orange (2.2a) | none | `requireProfile()` is a deliberate pre-write revalidation (profile_gateway:741); run in parallel or cache reads only |
| `admitsDictation` | controller:6417 | `!opening && !commandRunning && !changingAnswer`, `voiceTarget` | none | Drop `!opening` |
| `_initialize` chain | controller:2799-2883 | login, discover x2, ticket, WS, ready, `session.list`, sessions, `projects.tree`, settle, restores | 6.8 s total (28.11); ticket 77-87 ms, ws.connected 79-84 ms (20.11) | discover duplicate; sessions/projects independent; restores after `initialized` |
| `requireProfile()` before `resume` | profile_gateway:1357, 743 | 2 uncached GETs | unmeasured | Cache or parallelise; also precedes most writes |
| first `refreshHistory` | controller:5364 | REST history, `inline_images` true | unmeasured | Overlap with `session.resume` |
| `session.resume` | controller:5390 | server `_resume_cold` | unverified (0.14-1.3 s) | `defer_history` |
| second `refreshHistory` | controller:5450 | REST + `session.events.since` | unmeasured | Redundant unless resume changed the session |
| `chats_resumed` | controller:11256 | serial batches of 3 | 5139-30687 ms (2.5) | Already batched |
| Share `_ready` | shared_draft_session:177 | local plugin init | unmeasured | Not a network gate |
| Share `bots.refresh()` | shared_draft_session:227 | roster, status, readiness, groups, all sources | unmeasured | Optional before chooser |
| Share `prepare` after init | shared_draft_session:246, 273 | open of remembered chat or `navigateProfile` | unmeasured | Duplicates cold-start reads |

## 3. Hypothesis verdict: "before upstream-compatibility Wing went through the dashboard and was smoother" (task 2)

Method: static before/after from git; no Flutter, so no build A/B. No pre-4aaa537a timing log exists (`grep -rIl workspace.initialized` hits only card/prompt files and `tools/performance/chat_frames.dart`). BEFORE = `4aaa537a^` (bae859bf, 2026-11-03), AFTER-1 = `4aaa537a` (2026-11-06), AFTER-2 = `ba4a00a1` (2026-11-29, includes merge 45e219df of upstream 1.4.2). Merge 79ed5cb1 touches none of `ws_client.dart`, `profile_gateway.dart`, `connection_manager.dart`.

| Part | Verdict | Evidence level |
|---|---|---|
| A. "Wing used to go through the dashboard and no longer does" | **Rejected.** Wing used and still uses the dashboard process for ticket, REST and `/api/ws`. Against the phone build, `git diff --stat 4aaa537a^ ba4a00a1 -- lib/core/services/connection_manager.dart` is 13 insertions, 2 deletions; the extra hunk adds `readTimeoutFor` (a read-timeout of the `skills/hub/updates` endpoint, `connection_manager.dart:1039, 1300@ba4a00a1`), which is not on the gate path. The ticket path is unchanged. | proven (git) |
| B. "4aaa537a made the gate slower" | **Rejected.** Gate structurally identical. The one change (`client.capabilities` from fire-and-forget to RPC) overlaps with the `gateway.ready` wait. | likely (no BEFORE timing) |
| C. "the upstream merges added latency" | **Partially true, small.** Merge 45e219df (upstream `9f158ed9`) serialises `waitForGatewayReady()` before `client.capabilities` (`ws_client.dart:219/229@ba4a00a1`) and adds an awaited platform-channel identity read before the ticket (`profile_gateway.dart:423@ba4a00a1`): about +1 RTT. Server handler is trivial (`methods_voice.py:526-552`). On 100-300 ms RTT that is a few hundred ms per socket, not 7-10 s. | likely |

Gate steps per profile gateway: BEFORE 1 HTTP + 1 upgrade + ready wait + 1 RPC (`session.list`), capabilities a non-blocking write. AFTER-2: identity read, 1 HTTP, 1 upgrade, ready wait, then 2 serial RPCs (+1 serial RTT).

What did slow chat open, and earlier than 4aaa537a: `cdc5e070` (2026-10-28) made `resume()` stop sending `omit_messages`; per commit message of `79155ab9` "gateway.resume() sent no omit_messages, so Hermes shipped the whole display transcript over the socket on every resume - a regression from upstream's own canonical-session rewrite (cdc5e070)". Fixed by fork `79155ab9` (2026-11-19), present at `ba4a00a1`. The 7-10 s device measurement of t_9fa64f90 belongs to that issue. `79155ab9` also made the visible chat's REST history refresh non-inline. Chat moved from REST (`chat_screen.dart:2-3`) to `session.*` JSON-RPC over `/api/ws` with `2c0f35dc` (2026-09-06) and `cdc5e070`, both before 4aaa537a.

ANNAHME (hypothesis only): the "smoother" memory refers to the pre-September REST-chat era (no per-profile sockets, no `session.list`/`requireProfile` probing), i.e. months before 4aaa537a, not the stock-integration commit. The socket-count reductions (31 -> 9) came from fork fixes after 13.11 (`5f745d75`, `79155ab9`), not from the integration.

Gap: a BEFORE/AFTER latency comparison cannot be made from evidence on this host. Reproduce in section 8.

## 4. Voice state machine and skip conditions (symptoms 5-6)

The loop is not one state machine. It is one flag, `driver._conversationKey` (`workspace_voice_driver.dart:349@ba4a00a1`), set at the start and cleared in about 25 places. The mic reopens only if the flag is still set at the single point where `canContinueConversation` checks it. Nothing in the UI shows the flag. All refs `@ba4a00a1`; "driver" = `lib/voice_offline/workspace_voice_driver.dart`, "screen" = `lib/core/screens/profile_workspace_screen.dart`.

### 4.1 Transitions

| # | Transition | Where |
|---|---|---|
| 1 | Mic tap -> `dictate(chat)`; stops TTS, clears queues, closes barge-in listen | screen:655, 663 |
| 2 | Loop armed: `_voice.conversation = offline.conversation \|\| carActive ? chat.key : null`; setter turns screen-on hold and (if `vadRoute()`) the mic foreground service on | screen:675; driver:354-370 |
| 3 | `VoiceInputController.dictate` -> `start` (phase `starting` 163, `recording` 189) | voice_input_controller.dart:95, 146 |
| 4 | Native start + ready beep (blocks 250 ms) | `vad_input_round.dart:84-128` -> `VadCapture.kt:61`, beep 94, wait 111-117 |
| 5 | 4 x 32 ms windows per event, Dart-side endpointing | VadCapture.kt:179-183; vad_endpoint.dart:111-153 |
| 6 | End of utterance: `pause` 1.8 s, `noSpeech` 8 s, `maxDuration` 600 s | vad_endpoint.dart:132-151; voice_offline_prefs.dart:162-174 |
| 7 | Transcribe (ack tone at VadCapture.kt:198) | vad_input_round.dart:188-230; VadCapture.kt:187-223 |
| 8 | Result -> `applyDraft`: `send = conversation == chat.key && (finishedOnItsOwn \|\| carSend)`, else `endLoop()` | voice_input_controller.dart:126-143, 294-309; screen:696-704 |
| 9 | Send gate | `sendConversationTurn` driver:572-654 |
| 10 | Wait for reply: `awaitingReply = true` (641), `openListen(chat)` (650) | driver |
| 11 | Reply offered only if `!failed && !cancelled && finalText.trim().isNotEmpty && !_closed` | controller:10230-10231 |
| 12 | Read aloud | driver:433-518 -> `VoiceOutputController.speak` -> `VoicePlayback.kt` (focus `GAIN_TRANSIENT` 114-118) |
| 13 | End of speech: only `"<gen>:last"` utterance `onDone` (`VoicePlayback.kt:85`; tag `LanguageSpeech.kt:46`) | |
| 14 | **Re-arm decision**: settle callback driver:~487-516 -> `canContinueConversation` 540-566 -> `host.dictate(chat, resume: true)` (514) | the only place the mic reopens in the plain loop |
| 15 | Loop end: `endLoop()` driver:340 | |

Parallel path: barge-in "listen turn" (`turn_listener.dart`), with its own silent restart (`_replace`, 236/241/282) and silent `_close('error')` (162, 178). It is gated by `loopFocus` (`_close('paused')`, 116, 174) at `ba4a00a1` only.

### 4.2 Before and at send

"Feedback" is what the user gets with the screen off. "none" is invisible.

| ID | Condition | file:line@ba4a00a1 | Effect | Feedback | Evidence |
|---|---|---|---|---|---|
| S1 | `noSpeechTimeout` (8 s default, user-configurable `voice.vad_no_speech_seconds`, choices 5/8/12/20, `voice_offline_prefs.dart:29, 68, 173@ba4a00a1`; applies only to the VAD/Parakeet recognizer route. ANNAHME: Birk uses that route with the default 8 s, not read from the phone) elapsed before speech start; `_emptyResult` sets `notice`; driver clears the loop | vad_endpoint.dart:144-146; vad_input_round.dart:198-208; voice_input_controller.dart:321-330; driver:387-390 | Loop ends for good after one 8 s silence. Strongest match for "talked a long time and nothing was recorded" (speaking starts late, or a pause to think). | Snackbar "No speech detected" (`voice_input_activity.dart:30`); no sound: Kotlin skips the ack for `noSpeech` (VadCapture.kt:191-197) | likely (existing test `workspace_conversation_test.dart:400-423` asserts the loop ends) |
| S2 | Minimum speech 250 ms continuous at p>=0.5 not reached (quiet, far mic, noise suppression) -> S1 | vad_endpoint.dart:116-123; prefs:166-168 | counts as no speech | none | hypothesis (needs `voice.vad_debug` recording) |
| S3 | Recognizer/native error -> `_fail` -> loop cleared | voice_input_controller.dart:205-214, 311-319; driver:387-390; VadCapture.kt:158, 164-166, 63, 135 | Loop ends | error text only | likely |
| S4 | Mic taken by another app: no `AudioRecordingCallback` registered (grep in `android/`: none); Android 10+ delivers silence -> S1 | VadCapture.kt:140-185 | Looks like "recording but nothing recorded" | none | hypothesis |
| S5 | Activity paused with no mic foreground service held: `VadCapture.pause()` -> `fail`; Dart `didChangeAppLifecycleState` cancels unless `keepsVoice` | MainActivity.kt:358-363; VoiceChannel.kt:137-141; VadCapture.kt:268; screen:1226-1233 | Recording and loop end | none | likely |
| S6 | Hold refused: `refusal()` = liveCall / notVisible / permission / notifications; service start timeout 5 s. The hold is only requested when `vadRoute()==true`; the system recognizer route has no hold. | BackgroundVoiceChannel.kt:52-68, 84; background_voice.dart:106-118; BackgroundVoiceService.kt:236-241; driver:363-369 | Same as S5 while the user believed the hold was on | none | likely |
| S7 | Foreground service stops itself: call/audio mode change (BackgroundVoiceService.kt:113-118), notification dismissed/Stop, idle timeout **10 min** (98-105, 190-191). `HoldIdleTimer.touch` only via `listening(on)` (208-217), called only when a barge-in round opens/closes. | `onStopped` -> `driver.cancel()` (driver:91) | Everything ends | none | likely (call/dismiss); hypothesis (idle, needs 10 min without a barge-in round, e.g. `listenTurn` off) |
| S8 | Guards: not mounted / other chat / not Chats tab / empty text / text starts with `/` | driver:605-613 | Loop ends | none | likely |
| S9 | `recovering` / `voiceOpening` / `voiceOffline` / offline snapshot / no network: prompt queued (`queuePrompt`), `awaitingReply = true`, **return without opening any mic** | driver:614-621 | Message held; no mic until the reply arrives. User keeps talking into nothing. The one place where connection state directly decides "nothing is recorded". | none | likely (existing test `workspace_conversation_test.dart:~92-130`) |
| S10 | Send action unavailable (busy composer, attachment pending, connection not ready) | driver:636-639 | Loop ends | none | likely |
| S11 | Steer unavailable while busy | driver:624-628 | Loop ends | none | likely |
| S12 | After `performComposerAction(send)`: `!voiceBusy && !_voiceInput.active && owner == null` -> loop cleared. A refused send (e.g. `4001 runtime_coordination_required`) or one not yet flipping `blocksTurnAdmission` ends the loop; the toast is visual only. | driver:651-654 | Loop ends | none | likely; race window hypothesis |
| S13 | Mic gate in `dictate`: `admitsDictation` requires `!opening && ...` (controller:6417-6421). `VoiceInputController.dictate` returns **silently** when `current()` or `admitPresentation()` is false (`voice_input_controller.dart:120`) or already `active` (107). `_voice.conversation` was already set (screen:675), so the flag stays set, no mic is open, no notice. | voice_input_controller.dart:107, 120; screen:675 | Re-arm via `dictate(resume:true)` silently does nothing; same code as symptom 2 | none | likely |

### 4.3 Wait and playback

| ID | Condition | file:line@ba4a00a1 | Effect | Feedback | Evidence |
|---|---|---|---|---|---|
| P1 | **Successful turn with empty final text**: never offered to `completedReplies` | controller:10230-10231 | `_speakCompletedReply` never runs, nothing re-arms, loop not ended (`_onVoiceWorkspaceChange` screen:610-624 ends it only for failed/cancelled via `voiceTurnEnded`, `chat_voice_view.dart:26`). By code, a zombie loop: flag set, screen-on hold and mic service held, nothing recording. | none | no re-arm, nothing spoken: **proven (probe, absences only)**; loop flag stays set: **likely** (code, not asserted by the probe) |
| P2 | Code-only reply: `spokenReplyText` empty -> `StateError('This message has no prose to read aloud.')` (`lib/core/controllers/voice_output_controller.dart:151-153`) -> `finished=false` -> loop cleared | driver:~492-497 | Loop ends | error in UI only | no re-arm, nothing spoken: **proven (probe, absences only)**; loop cleared: **likely** (code, not asserted by the probe) |
| P3 | Focus loss during read-aloud: any `value < 0` (this includes `AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK`, so even a short notification sound can cut the reply) -> `stop(force=true)` -> `result.success(null)`; Dart reads it as normal completion (`voice_output_controller.dart:190`). `ACTION_AUDIO_BECOMING_NOISY` (headset unplugged or BT route lost; `noisyReceiver`, `VoicePlayback.kt:46-52`) also calls `stop(force = true)` and reads as completion | VoicePlayback.kt:46-52, 107-109, 178-195 | Reply cut off, mic **re-arms immediately** while the other app still plays | none | likely |
| P4 | `onDone` for `"<gen>:last"` never arrives (engine crash, voice switch): only the 10 min timeout (`VoicePlayback.kt:120-121`, `handler.postDelayed(timeout!!, 600000)`) | | Loop hangs up to 10 min; then `finished=false` -> loop cleared | none | hypothesis |
| P5 | TTS engine error mid-reply | VoicePlayback.kt:88-91 | Loop ends | error text only | likely |
| P6 | Screen off / not resumed at reply with no hold: `loopFocus` false (driver:262, 434-437) | | Loop ends; reply not read aloud | none | likely |
| P7 | Reply while `host.currentChat != reply.chat`: plain `return`, flag not cleared (driver:446-448). **Not a defect.** (a) A reply for a background chat while the loop chat is on screen: the loop is still correctly awaiting its own reply; clearing here would kill an active loop on any unrelated reply. (b) A reply for the loop chat after the user navigated away: `_onVoiceWorkspaceChange` already ended the loop on navigation (`profile_workspace_screen.dart:618-625@ba4a00a1`, `current.key != loop`). | driver:446-448; screen:618-625 | None; no zombie | none | likely (code); removed from the zombie ranking |
| P8 | Broken output setting (`voiceOutputSettings == null`) | driver:451-455 | Loop ends | none | likely |
| P9 | Re-arm gate fails at TTS end: `!voiceBusy`, `!voiceOpening`, `!commandRunning`, `!needsUserInput`, `!switching`, `autoSpeakQueue.isEmpty`, `owner == null`, `!_voiceInput.active`, pref on. A queued follow-up or background job during a long reply sets `voiceBusy` -> loop cleared. | driver:540-566 | Loop ends, non-obvious why | none | likely |
| P10 | A barge-in/playback round holds the mic when the reply settles: re-arm deferred to the round (driver:~499-505); if the round ends without utterance it is replaced silently (`turn_listener.dart:236/241/282`) or closed on error (162/178). The start cue is played only for an external, non-playback open (`turn_listener.dart:99`, 147). | | User listens on a round with no start cue | none | likely |
| P11 | Unsolicited reply (background job) queued instead of spoken | driver:463-468, 524-532 | Loop deferred, may end via `canContinueConversation` returning false | none | likely |
| P12 | Cancel in the voice activity keeps the loop, one reopen | driver:376-403 | As intended | none | proven (existing test `workspace_conversation_test.dart:379`) |

Native pause (`VoiceChannel.pause()` 131-135 on every `onPause`): `playback.stop()` returns early only if `keepsVoice()` (`VoicePlayback.kt:179`); without a hold TTS is cut, Dart sees "finished", P6 ends the loop (test `workspace_conversation_test.dart:425-448`).

### 4.4 Ranking for symptoms 5-6

1. S1/S2 (8 s no-speech ends the loop, silent): likely. Needs one device log (`voice.vad_debug`, `decision.reason == noSpeech`; `docs/VAD_INPUT.md:79`).
2. P1 (and P2) silent skip: no re-arm and nothing spoken is proven by the probe; that the loop stays set (P1 zombie) is likely by code. Would explain "sometimes it continues, sometimes not, no pattern" for empty or tool-only turns. (P7 is not a zombie, see the table.)
3. S9 queueing while recovering/offline (mic stays closed): likely; ties symptoms 5 and 1-3 together.
4. S5/S6/S7 screen-off paths, all silent.
5. P3 focus loss (including short ducking sounds) and noisy-route stop read as "finished".
6. No state is ever audible (section 6).

## 5. Probe test and tooling finding

**Probe**: `test/voice_offline/probe_conversation_rearm_skip_test.dart` (header `// PROBE (t_3e27f020): investigation evidence, not product behaviour`), commit `a7bb6ea7`. Reuses `VoiceWorkspaceHarness`; asserts today's behaviour:
1. `empty successful reply: no re-arm and no spoken cue` (P1): after a sent turn, `message.complete` with empty text -> `starts()==1`, `device.spoken == null`, no "Recording ·" indicator.
2. `code-only reply ends the conversation instead of re-arming` (P2): fenced code block only -> `starts()==1`, `speak` never called.

Result: CI run 46629284022 for HEAD `22d43442` (`gh api .../actions/runs/46629284022/jobs`):
```
20 Check authored checkout census: success
24 Static analysis: success
25 Run product tests and required checker proofs: success
30 Test real Android notification taps with blocked history: failed   (emulator step; cause not measured; run conclusion=failure)
```
Step 25 runs the whole Flutter suite including both probes and succeeded, so both assertions hold. CI log text is unreadable from this host (`dial tcp 140.82.112.21:443: i/o timeout`), so there is no per-test line to quote; the proof is the green step 25 plus assertions that fail if the mic reopens.

What the probe proves: after a sent turn with an empty or code-only reply, the mic is not re-opened (`starts()==1`), nothing is spoken (`device.spoken == null` / no `speak` call) and no "Recording ·" indicator shows. What it does **not** prove: (a) there is no positive control (the same harness with a normal reply `completeReply(tester, 'Sunny.')` -> `starts()==2` is not in the probe), so it would also pass if the empty or code-only `message.complete` were never processed as a completed turn; (b) the loop flag is not asserted (P1 "zombie: flag stays set", P2 "loop cleared"); those are code reading (**likely**). Open item (stronger probe, not done because a CI re-run costs more than 15 min): add the positive control, and assert the loop state, e.g. via the fake device's screen-on holder calls, or that a later normal reply still re-arms (P1) and does not (P2). Run `bash tools/factory/ci-suite.sh test/voice_offline/probe_conversation_rearm_skip_test.dart` after extending it. The probe's code comments cite HEAD lines (`profile_workspace_controller.dart:9838`, `workspace_voice_driver.dart:488-493`); the `@ba4a00a1` equivalents are 10230 and ~492-497 (the probe file was not changed in this step). Earlier runs 46626843750 (`a7bb6ea7`) and 46628098518 (`702621a7`) failed at "Check authored checkout census" with steps 21-44 skipped. Reproduce: `flutter test test/voice_offline/probe_conversation_rearm_skip_test.dart`.

Commits (investigation branch only, not delivered): `a7bb6ea7` (probe), `702621a7` (register the probe in `tools/architecture/roots.json`, which the census step requires), `22d43442` (register stray `.suite-cache-base.out` and `.suite-cache-branch.out` in `roots.json`).

**Tooling finding (needs a real fix on voice-offline, not this workaround)**: the base `8cfc735f` ("archive: worktree state before reclaim") tracks the two stray `.suite-cache-*.out` files. `git ls-tree -r --name-only ba4a00a1 | grep -c suite-cache` returns `0`; at HEAD both are listed. Local proof before the registration: `tools/architecture/roots.json:1 [ARCH_AUTHORED_CENSUS] missing: .suite-cache-base.out` (and `.suite-cache-branch.out`). The census step fails before any test runs, independent of this card. The workaround `22d43442` hides it only on this branch. A real fix: stop tracking those files (delete them and add `.suite-cache-*.out` to `.gitignore`) in whichever commit re-bases voice-offline onto the archive state, and drop the `roots.json` registration. Also note `roots.json` at `ba4a00a1` differs from HEAD by 324 lines (`git diff --stat ba4a00a1 HEAD`), so the registrations must not be merged onto `voice-offline` as-is.

**Probe disposition (recommendation)**: do not keep it as a probe. When the P1/P2 fix lands, convert it into a marked regression test: flip the assertions (empty successful reply ends the loop or is announced; code-only reply gets a short spoken/earcon cue and the loop either continues or ends audibly), rename the file to `workspace_conversation_rearm_test.dart`, and drop the `PROBE` header. The probe lives only on the investigation branch `wing/t_3e27f020-root-cause-wing-latency-10-s-to-green-vo` and is **not delivered** with this report: the report was delivered docs-only on `voice-offline` (card t_020278df). It must not be merged to `voice-offline` (it would pin the buggy behaviour).

## 6. Audible and haptic state feedback concept (screen-off use)

### 6.1 What exists (inventory, `grep -rn "ToneGenerator\|Vibrat\|HapticFeedback\|SoundPool"` over `lib/` and `android/app/src/main`; there is no `Vibrator` use in any Kotlin file)

| Cue | Where | When | Limits |
|---|---|---|---|
| Ready beep `TONE_PROP_BEEP`, 150 ms, STREAM_MUSIC volume 70, blocks start by 250 ms | `VadCapture.kt:94, 111-118`; `startCue` parsed `VoiceOfflineHandler.kt:69`; `vad_voice_device.dart:153` | Every dictation round via `VadInputRound.begin` (passes only `cues`), incl. every conversation re-arm; barge-in rounds only for external non-playback open with `conversationStartCue` (`turn_listener.dart:99, 147`; default on, prefs:195-196; `docs/VOICE_BARGE_IN.md:49-63`) | One global switch `voice.vad_cues` (prefs:176); STREAM_MUSIC, so silent at media volume 0 or BT route down |
| Ack tone `TONE_PROP_ACK` | `VadCapture.kt:198` | After a decided utterance, **not** for `noSpeech` | same switch |
| Barge-in notification text "Microphone is listening." | `BackgroundVoiceService.kt:141`; channel importance LOW (123) | Only while a barge-in round is open | silent |
| Car mode haptics | `car_mode_session.dart:171` (offline: vibrate x3), 174 (online: heavyImpact x2), 230 (ignored tap: vibrate), 238 (accepted tap: heavyImpact); `docs/CAR_MODE.md:23-24, 44` | Only in car mode | not available in plain conversation mode |
| "No speech detected" snackbar | `voice_input_activity.dart:24-39` | S1 | visual |
| TTS of the reply | `VoicePlayback.kt` | the only audio about turn completion | |

ANNAHME: upstream has no dictation earcons; I did not diff against `tarkilhk/Wing`. Gaps: no cue for stopped (sent / cancelled / failed), none when the loop **ends**, none for waiting, none for connection lost/restored outside car mode, none for "VAD heard speech while not armed" (nothing listens when not armed).

### 6.2 Proposed state set

Principle: reuse the existing primitives as patterns. Beep = "mic open, speak now" (exists), ack tone = "heard you, processing" (exists), car-mode vibration pattern = "connection lost/restored" (pattern reuse only, see below). Add only what the gaps need, as short earcons from the same `ToneGenerator`.

Screen-off constraint (the core use case): car mode haptics are Flutter `HapticFeedback.vibrate`/`heavyImpact` (`car_mode_session.dart:171, 174, 230, 238@ba4a00a1`; `git grep -n -i vibrat ba4a00a1 -- android lib` finds only the `lib/car_mode/car_mode_session.dart` lines 171, 179 (comment), 230). ANNAHME: on Android that maps to `View.performHapticFeedback`, which needs an attached, visible window and is generally not delivered with the screen off or the activity paused; not tested on a device. There is no `Vibrator`/`VibratorManager` use in any Kotlin file and no `VIBRATE` permission (`git grep -n "VIBRATE\|Vibrator" ba4a00a1 -- android` is empty). Screen-off haptics therefore need a **new native path**: a `Vibrator`/`VibratorManager` call from the foreground `BackgroundVoiceService` (`android/app/src/main/kotlin/com/tarkilhk/wing/voicebackground/BackgroundVoiceService.kt`) plus `android.permission.VIBRATE` in `AndroidManifest.xml`. Likewise tones must be emitted from the held service when the activity is paused, not from Dart/activity code. Car-mode reuse is the pattern (`vibrate` x3 for offline, `heavyImpact` x2 for online, `car_mode_session.dart:171, 174`), not the code. Device check added to section 8.

| State | Cue | Fires when | Reuse |
|---|---|---|---|
| Armed / recording started | Existing ready beep (150 ms) | Each mic open (dictate and re-arm) | **Reuse as is** |
| Heard you / stopped: sent | Existing ack tone + one short haptic tick | Utterance decided and the turn is handed to send | Reuse ack; add the tick |
| Stopped: no speech | Two short low tones (new) | `noSpeech` ended the round (S1) | New; today it is silent |
| Stopped: cancelled by user | Single low tone | Cancel/Stop | New, tiny |
| Stopped: failed / loop ended unexpectedly | Falling double tone + long vibration (car-mode "offline" x3 pattern; native `Vibrator` from `BackgroundVoiceService`, new, needs `VIBRATE`) | Any non-user loop end: S3, S5-S12, P2, P6, P8, P9 | New tone; new native haptic path; pattern reuse only |
| Waiting for reply | Nothing by default; optionally a soft heartbeat tick every 30 s after a threshold, off by default | Only if the reply takes longer than a threshold (ANNAHME: 20 s) | New, opt-in |
| Reply playing | The TTS voice itself | | Reuse |
| Connection lost / restored | Car-mode vibration x3 / heavyImpact x2 pattern, emitted natively from the held service | Only while a conversation loop or recording is active | Pattern reuse only; new native path (screen-off, see 6.2 constraint) |
| "Talking but not armed" | Single soft tone (new) | Only if a cheap detector is active (see long-term) | New, hypothesis |
| Loop re-armed after a reply | Existing ready beep | | Reuse |

Never do:
- No cue spam: at most one audible cue per state transition, and at most one transition cue per 2 s (coalesce, keep the highest-severity one).
- No cue during TTS playback of a reply, except failures (they pre-empt, they do not overlay) and the ready beep after speech ends.
- No sound when the screen is on and the user is looking at the same state change, unless the "always" setting is on (visual state is already shown).
- No repeated connection cue for flapping links: one "lost" cue and one "restored" cue per 30 s window.
- No cue for background work that is not the active conversation (other chats, NO_REPLY notifications).
- No new cue may delay the capture start beyond the existing 250 ms block.
- All cues respect one master switch (`voice.vad_cues`, extended with a separate "state cues" switch), volume on the media stream, and do-not-disturb.

These are proposals; none are implemented. The never-do rules follow from the inventory (single global switch, STREAM_MUSIC).

## 7. Fix plan, clustered

Scope tags: **Wing** (app), **core** (server work that must land upstream in stock Hermes before Wing may rely on it; AGENTS.md rules out backend patches and forks, so no Wing item below depends on a core item), **upstream** (stock Hermes/Wing). Gain figures are expectations, not measurements. Server-side evidence comes from a non-stock dashboard build (section 2.5).

### Short-term (days, low risk)

| Item | Cause | Expected gain | Scope |
|---|---|---|---|
| Record button independent of connection state: drop `!opening` from `admitsDictation`; let `captureVoiceDraft`/apply wait for the chat, or queue the draft (the S9 path already queues) | #2 (symptom 2) | Record available immediately, also during the 10 s open chain | Wing |
| Stop the 8 s no-speech window from ending the loop: do not end the loop on the first `noSpeech`; re-arm up to N times or extend the window while the loop is active (a setting already exists: `voice.vad_no_speech_seconds`, choices 5/8/12/20, `voice_offline_prefs.dart:29, 68, 173@ba4a00a1`; first read what Birk has set); always play the "no speech" earcon | #3 (S1/S2), symptom 6 | Removes the strongest "nothing recorded" cause | Wing |
| Close the zombie loop: an empty successful reply (P1) must end the loop audibly or re-arm; a code-only reply (P2) should speak a short fallback. (P7 is not a defect and needs no fix, section 4.3.) | #4 | Removes "sometimes it continues, sometimes not" for these turns | Wing |
| Silence-marker notification card (separate card "[Fix] Wing: silence-marker replies ...", not investigated here) and, once shipped, clearing the pile of `NO_REPLY` notifications on the phone | card-sourced; not verified here | Less notification noise | Wing |
| Drop the second `refreshHistory` (controller:5450) unless resume changed the session; run the first `refreshHistory` concurrently with `session.resume` | #1 | Saves one REST read and overlaps another per open (size unmeasured) | Wing |
| Instrumentation: log success `elapsed_ms` for `session.resume`, history, `discover` in `_observeRequest` | measurement gap | Makes every later number measurable | Wing |
| Tooling: stop tracking `.suite-cache-*.out`, add to `.gitignore`, remove the `roots.json` workaround | section 5 | CI census passes on a clean base | Wing (tooling) |

### Mid-term (1-2 weeks)

| Item | Cause | Expected gain | Scope |
|---|---|---|---|
| Restructure the gate path: do not set `beginRecovery('notification')` when the profile gateway is already live; decouple "chat readable" from "chat live-confirmed" (show history while resume runs) | #1 | Chat visible and light stable on open; the biggest user-visible win | Wing |
| `requireProfile()` (profiles + active profile) is a deliberate pre-write revalidation (`profile_gateway.dart:741-742@ba4a00a1`, "Revalidate immediately before writes"). Tradeoff: cache it for a short TTL only for reads such as `resume`, keep writes revalidated, or run it in parallel with the RPC (`resume`, `session.create` in the new-chat path, 2.2a); use `defer_history` for resume | #1 (2 GETs before every resume and `session.create`) | Removes up to 2 round trips per open and per new chat (reads only) | Wing (`defer_history` exists server-side, `methods_session.py:841-859`) |
| Cold-start: single `discover`, parallel `sessions` + `projects.tree`, `session.list limit 1` non-blocking, restores after `initialized` | #5 | Fewer serial steps than the pre-filter 6.8 s cold start (28.11, `43f3a2fe`); the cold start at `ba4a00a1` is unmeasured, sizes unmeasured | Wing |
| Image share: show the chooser before `bots.refresh()` and before `navigateProfile`; fetch bots in the background | #6 | Share-to-chooser no longer pays roster/readiness/groups reads | Wing |
| State feedback cues (section 6) incl. loop-end cue and connection cue outside car mode; haptics need a new native `Vibrator` path in `BackgroundVoiceService` plus `VIBRATE` | #7, S3-S12 | Screen-off state is always audible | Wing |
| Voice-loop skip visibility: a single "loop ended: reason" event feeding the cue and the log; replace the ~25 scattered `conversation = null` with one `endLoop(reason)` | #3, #4 | Debuggable "no visible pattern" | Wing |
| Audio focus: distinguish focus loss and `ACTION_AUDIO_BECOMING_NOISY` from completion in `VoicePlayback` (P3); treat `AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK` (`value < 0` today) as a duck, not a stop | P3 | No re-arm into foreign audio; short notification sounds no longer cut the reply | Wing |

### Long-term (architecture, upstream)

| Item | Cause | Expected gain | Scope |
|---|---|---|---|
| `tui_gateway/change_watcher.py`: it still walks all served profiles every 0.5 s (stat-only when idle). If CPU samples show it again, raise upstream with the sample; today only 3.5 % lifetime | #8, card 23.11 claim unverified | Ruled out for now; keep watching | upstream / core |
| Per-RPC server timing in the dashboard (success `elapsed_ms` for `session.resume`, `session.list`) | measurement gap | Separate server cost from network cost | core / upstream |
| Host load: run dashboards and the messaging gateway so that load stays below core count | #8 hypothesis | Unknown until measured | Infrastructure |
| Core fix for `4001 runtime_coordination_required` (t_e86a58dc, not checked here) | S12 | Fewer refused sends that end the loop | core |
| Always-on low-power "talking but not armed" detector | state 9 | Only possible with a persistent mic hold; conflicts with the current foreground-service design (hold only while armed) | Wing, design decision needed |
| `ws_client` waits for `gateway.ready` before `client.capabilities` (45e219df, +1 RTT): raise upstream to send capabilities in parallel | hypothesis part C | A few hundred ms per socket on slow links | upstream |
| Resume payload and `defer_history` as the default Wing path | #1 | Smaller resume | Wing + upstream |

## 8. Open measurements and reproduce commands

Do these before committing to the mid-term items; each needs a device or Flutter, neither is on this host.

| Open item | Command |
|---|---|
| **Decisive measurement for ranked cause #1**: per-step timing of chat open (existing chat and new chat) on the phone | `adb logcat -c`, tap a chat (then separately create a new chat), `adb logcat -d -s flutter \| grep WingConnection`; read the `connection.status` events for orange -> green and the `workspace.recovery_step` events. Success `elapsed_ms` of `session.resume`/history is not logged: add a temporary timer in a copy around `ProfileGateway.resume`, `refreshHistory`, `discover` (probe only). The existing `connection.status` event (`server_connection_status.dart` `_changed`) already logs phase transitions with `recoveries` counts and gives the orange -> green timeline free. |
| Cold-start per-step split | `adb logcat -d -s flutter \| grep WingConnection` over a cold start; compare `workspace.initialization_started` -> `workspace.initialized` and `gateway.credentials_requested` -> `ws.gateway_ready`. |
| BEFORE/AFTER of 4aaa537a | Build `4aaa537a^` and `ba4a00a1` (`flutter build apk`), capture the same logcat on a cold start. |
| Image share timeline | Share an image, capture `WingConnection` from `app.lifecycle resumed` to the chooser: `adb logcat -d -s flutter \| grep WingConnection`. |
| Server per-RPC latency | Needs dashboard credentials. Run a second dashboard on another port with timing logs in a copy; never on the live one. |
| Confirm S1/S4/S7 on the phone | `adb logcat -s WingBgVoice:I WingVad:I WingBarge:I` during a conversation; look for `hold on`, `stop reason=`, `pause kept`, `listening on/off`, `listen close reason=...`, `listen restart reason=noSpeech`. Also set `voice.vad_debug` and check `decision.reason == noSpeech`. |
| Whether the idle timeout (S7) or focus loss (P3) occurred | Same logcat filter over a >10 min session. |
| Wing's port (9119 vs 9120) | Read the saved connection on the phone. |
| `change_watcher` CPU now | `top -H -b -n 4 -d 5 -p 302357` (read-only) at the time of a slow open. |
| Input route and no-speech window Birk uses (S1) | Read `voice.input` (`local`/other) and `voice.vad_no_speech_seconds` plus the Local recognizer choice from the phone's settings screen or shared preferences (read-only). S1 applies only to the VAD/Parakeet route. |
| Do screen-off haptics fire (6.2) | Device check, not done: with the screen off and the app backgrounded, trigger `HapticFeedback.vibrate` (car mode) and compare with a native `Vibrator` call from `BackgroundVoiceService` (needs `VIBRATE`). |
| Stronger probe (P1/P2 loop state) | Extend `probe_conversation_rearm_skip_test.dart` with a positive control (`completeReply(tester, 'Sunny.')` -> `starts()==2`) and loop-state assertions, then `bash tools/factory/ci-suite.sh test/voice_offline/probe_conversation_rearm_skip_test.dart`. Not done: CI re-run costs more than 15 min. |
| Probe test | `flutter test test/voice_offline/probe_conversation_rearm_skip_test.dart` |

Not measurable here, and why: no phone logcat (no `adb`), no Flutter (no build A/B, no local test run; tests ran only via `tools/factory/ci-suite.sh` on GitHub Actions), no dashboard credentials (no server per-RPC time), no BEFORE-era connection log.

## 9. Line reference audit (voice sections)

Task 3 cited worktree lines. Each citation in sections 4-6 was re-checked at `ba4a00a1` with `git show` / `git grep -n`.
- **Corrected** (files that differ between `ba4a00a1` and HEAD, `git diff --stat`): `workspace_voice_driver.dart` (+4 for lines past about 165, because `ba4a00a1` carries 4 more lines of `loopFocus`/`canListen` text), `profile_workspace_screen.dart` (+69 to +76), `profile_workspace_controller.dart` (9838-9840 -> 10230-10231; 6133-6137 -> 6417-6421), `turn_listener.dart` (87/130 -> 99/147; 151-153 -> 162/178; 208-211/256-259 -> 236/241/282; new `paused` closes at 116/174).
- **Confirmed unchanged** (empty `git diff ba4a00a1 HEAD`): `voice_input_controller.dart`, `voice_output_controller.dart`, `vad_input_round.dart`, `vad_endpoint.dart`, `voice_offline_prefs.dart`, `chat_voice_view.dart`, `voice_input_activity.dart`, `car_mode_session.dart`, `background_voice.dart`, and the Kotlin files `VadCapture.kt`, `VoicePlayback.kt`, `VoiceChannel.kt`, `MainActivity.kt`, `BackgroundVoiceChannel.kt/Service.kt`, `LanguageSpeech.kt`, `VoiceOfflineHandler.kt`. Spot-checked by grep at `ba4a00a1`: `VadCapture.kt:94`/`198` (beeps), `VoicePlayback.kt:85/114-118/120-121`, `LanguageSpeech.kt:46`, `voice_offline_prefs.dart:30-54, 165-196`. Mismatch: Task 3's `VoicePlayback.kt:83-86` maps to line 85 at `ba4a00a1` (consistent, range wider).
- Not re-checked: line numbers inside existing tests (`workspace_conversation_test.dart:~92-130, 379, 400-423, 425-448`); `test/voice_offline` differs between HEAD and `ba4a00a1` (`turn_listener_test.dart`, `workspace_background_listen_test.dart` and others), so those four test refs are flagged as unverified at `ba4a00a1`. Driver lines marked with `~` are the old number plus 4, not individually re-grepped.
- Final-review follow-up (t_3e27f020): new refs added for the new-chat path (`controller:4796-4925`, `profile_gateway:1295-1314`, `lib/core/services/chat_runtime.dart:133`) and the absence claims (`git grep -n -i vibrat ba4a00a1 -- android lib`, `git grep -n "VIBRATE\|Vibrator" ba4a00a1 -- android`) were checked at `ba4a00a1`; `voice_output_controller.dart` is `lib/core/controllers/voice_output_controller.dart:151-153` (was 150-152). Not changed on purpose: the probe file's HEAD-line comments (only the report was in scope; the mapping is in section 5), and the review's note that the probe has no positive control (kept as an open item, section 5).

## 10. Documentation housekeeping

- **`CHANGELOG.fork.md`: no entry needed.** This is an investigation only; it adds one report file and no product change. (The probe and the `roots.json` workaround from this investigation exist only on the investigation branch and are not delivered; if they ever merge, they need their own entry. The delivered `roots.json` change is one entry registering this report.)
- **`docs/FEATURE_MAP.md`: no update needed.** No behaviour changed. Feature IDs checked against the findings: `connections` (gate path, green), `conversation` (chat open, history), `notifications` (open from notification, `notification` recovery owner), `attachments-and-sharing` (image share chain), `chat-browser` (symptom 3, back to the list and pick another chat), `voice` with sub-IDs `voice.dictate` and `voice.speak` (conversation mode, dictation, cues). When the fixes of section 7 ship, each of these needs a map update in the same PR (especially `voice` for the record-button and loop-end changes and `connections` for the gate path).
- README feature line: not applicable (no new user-visible feature).
