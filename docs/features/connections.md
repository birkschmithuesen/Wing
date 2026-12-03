# Connect to Hermes

Verify and save or import a connection, reopen it securely, and recover from authentication or network failure without accepting a cancelled setup.

Feature ID: `connections`.

## Sub-features

- `connections.verify` — Check credentials, the gateway Webapp address and canonical chat authority in place. Check connection updates a permanent compact status area without scrolling or moving the fields and actions. The full-width Check connection action sits above compact result LEDs, with status descriptions for accessibility. The fixed header shows checking progress even while the keyboard closes; Next opens name/save only after success. Edits invalidate the previous check.
- `connections.save` — Persist and reopen the selected connection.
- **Remove instance** clears that instance’s alerts. Other saved instances keep their alerts.
- Saved instance aliases appear in workspace and conversation headers as well as
  the instance picker. Renaming an instance updates a retained workspace without
  replacing its open chat, draft or connection.
- `connections.profiles_shown` — Fork (Wing Voice): a per-instance "Profiles
  shown" setting, edited from the connection setup screen's name/save card for
  an already-saved instance (a brand-new instance has no stable id to key it
  by): all discovered profiles, or a chosen list. Empty/unset means all
  profiles; this is the default for every instance. With a chosen list, the
  instance never opens a socket, requests credentials, or reads a list,
  Recents entry or health/activity row for a profile outside it - not at cold
  start, not later in the background - and profile chips, the bot list and
  health alerts only ever show the allowed profiles. Opening an existing chat
  in a hidden profile on demand (e.g. a notification tap) still works, and
  leaving it again returns to the allowed view without un-hiding the others.
- `connections.recover` — Recover temporary connection and conversation failures automatically, with retry delays capped at 30 seconds. Foreground return, network changes and Retry bypass the delay. Authentication or configuration failures remain actionable; setup can be cancelled safely.

A failed HTTP GET gets one immediate transport retry before changing the shared
connection indicator. Cancellation, timeouts and writes are not replayed. If both
reads fail, HTTP access remains visibly limited while a healthy live chat stays
connected; that background failure does not start conversation recovery. Actual
socket loss and Android network loss still trigger recovery.
When Android changes its default network, Wing checks the existing live socket
before replacing it. A responsive socket stays connected without flashing the
recovery indicator; an unresponsive socket follows normal recovery.

## How to get to it (user POV)

Open connection setup at first launch or use Hermes instances to add or edit an instance. Use Next or swipe left/right between address, sign-in and name/save. Cards follow the swipe and settle into place; an unfinished swipe returns without changing the step. Next stays in a fixed footer. The normal phone layout fits on one screen, with scrolling retained for enlarged text and the keyboard. Check connection stays on sign-in with its results; Next or a forward swipe opens name/save after all checks pass. Completed results remain available across all three cards for five minutes from completion, unless connection details change. Returning within that window allows forward swipes without checking again. Save explicitly, or import a shared connection, then reopen it.

For a recurring interruption, use **App settings → About → Diagnostic logs → Share**
to export the retained connection timeline and Android network context. See
[local diagnostics](app-preferences-backup.md) for contents and retention.

## Driving it with Wing harnesses

Preconditions: use the [shared baseline](../FEATURE_MAP.md#baseline-preconditions). Use the [verification workflow](../../.agents/skills/verify-wing/SKILL.md) for launch, readiness, evidence and cleanup.

- **Host boundary:** run the focused suites below; their supplied transport/platform responses limit the proof.

  ```sh
  flutter test --no-pub test/studio_selection_test.dart test/connection_setup_screen_test.dart test/cloud_connection_journey_test.dart test/connection_manager_test.dart test/server_connection_status_test.dart test/live_chat_status_transport_test.dart test/administration_health_test.dart test/connection_setup_session_test.dart test/connection_setup_transport_test.dart test/connection_import_transaction_test.dart test/secure_connection_storage_test.dart test/connection_diagnostics_test.dart
  ```

- **Android `journeys`:** the owned-emulator driver exercises its named production-control scenarios. Require the strict receipt and [shared proof rules](../FEATURE_MAP.md#driving-and-proof); read the completed names to establish which paths ran. The setup driver waits for each control to be reachable after keyboard or card movement; step traces and bounded settling identify stalled native actions. Focused widget checks compare control and result geometry across held checks, success, failure and retry in both themes at normal and enlarged text; gesture checks cover intermediate positions, reversal and reduced-motion navigation.

  ```sh
  python3 scripts/test_nightly_native.py journeys --output build/feature-verification/connections
  ```

For retained-alias and header regressions, run
`flutter test --no-pub test/profile_workspace_registry_test.dart test/workspace_picker_test.dart`.
The registry checks rename reconciliation and reuse without reconnecting; the
picker checks the open conversation and menu in both themes at normal and 200%
text size.

Connection interruptions also appear once in [Health alerts](health-alerts.md).
Opening that alert shows the same connection-details sheet as the status icon,
for the captured instance. It does not switch the selected workspace.

## Gotchas

Wing identifies itself to Hermes as a mobile client with its installed app version.
It repeats that announcement on each connection, after the server greeting and
before connected observers can send work. This descriptive label grants no access.
The same identity accompanies new chats, including project and Bot Chats.

Focused attribution and transport checks:

```sh
flutter test --no-pub test/wing_client_identity_test.dart test/approval_capability_transport_test.dart test/profile_live_contract_test.dart test/gateway_headers_transport_test.dart
```

A successful probe does not establish a saved connection. Reopen from Android secure storage. Cancelled or replaced setup must not acquire the next route.

Rejected HTTP writes record their method, endpoint family and status in phone
diagnostics. Logs omit authentication values, response bodies and conversation
content; diagnostics do not change write retry or error behavior.

A standalone Dashboard can pass HTTP profile/history reads but must fail the chat
check. `ProfileGateway` checks `session_authority` in the `gateway.ready` event payload
through the stock event envelope before admitting session requests. Use **Back** to correct the gateway address; sign-in fields are preserved. A known unsupported endpoint
keeps the shared connection LED and health finding failed even after HTTP success;
a fresh canonical handshake clears that observation. Webapp password sign-in keeps
the gateway-scoped session cookies and sign-in binding within the connection’s
existing origin-bound authentication owner.

For deployed chat readiness, also run the [read-only saved-chat recipe](conversation.md).
Fixture success does not prove the configured deployment can reopen chats.

Recovery continues while the saved connection is retained, including when the
server returns after the first five attempts. A healthy socket alone does not
finish conversation recovery. Newer live updates can supersede a resume snapshot;
Wing reads again without treating that race as a connection-settings failure.
Saved pending chats from a previous app process join this same recovery loop.
A temporary resume or history failure retries automatically; Retry and foreground
return immediately reattempt restoration, including chats that have not opened
yet. A newer live observation triggers a fresh read. Recovery finishes only after
the saved chat, draft and history are restored; already submitted prompts are
not sent again. A permanent refusal remains actionable and keeps its saved owner.
A gateway's own canonical refusal is never retried on the same frame unless it
is a profile still starting up or temporary storage unavailability, which keep
the capped automatic backoff above; this covers every canonical refusal reason
(profile mismatch, unavailable, not found, invalid parameters, permission
denied, unsupported, retired and any other reason the gateway returns), not
just a fixed list, so a profile the connected gateway does not serve for
shared discussions stops reconnecting on its first refusal too. A resume
refused for an invalid working directory retries at most once without it,
never in a loop.

The existing header Wing shows recovery while history and drafts remain usable.
The icon-only Retry action remains available between automatic attempts and
disables while a recovery request is running.
Leaving a notification opening or disposing its workspace cancels its retries.

Switching to an already-retained chat (its composer and history already
restored) reveals it instantly; the resume/history reconciliation that follows
is a background refresh, not an opening, so it never shows Reconnecting or
blocks voice dictation (see [Dictate, hear replies and have live
conversations](voice.md)). Fork (Wing Voice): a foreground entry or
network-restore event resumes only the selected profile, plus any other
served profile that has a turn still awaiting admission, an unrestored
pending input or a queued follow-up prompt, in small batches - not every
served profile that merely has a retained chat list or was ever connected
before. Opening every profile's gateway socket at once, or even every one of
them staggered, previously saturated the server's event loop and stretched an
unrelated profile's socket trouble into the header staying on Reconnecting
for other, healthy chats (t_a8358240); still reconnecting every served
profile on each resume event, just staggered, remained one gateway socket per
served profile per event (t_15b221a3). An idle background profile - loaded or
connected earlier in the session, but with no pending turn right now - stays
disconnected and opens its own socket lazily the next time the user actually
switches to it or opens a chat in it. The selected profile resumes first and
alone, ahead of any background batch, so its own recovery cannot be seated
behind unrelated profiles in list order; the header's Reconnecting/Connected
state and the Retry action depend only on the selected profile (plus startup and
notification-opening, which always gate the header) and never on a background
profile's own reconnect, failure or socket drop, so a stale profile the user
has not switched back to cannot keep the header orange or block new-session,
composer or dictation admission for the one actually open (t_1d748269).
Within the selected profile itself, its own visible chat (the one on screen)
resumes first and alone; the header's Reconnecting/Connected state clears as
soon as that visible chat and the socket are both live, without waiting for
any other retained chat of that same profile, the pending-restoration sweep,
the journal write or the session-list refresh. Those keep running afterward
as a bounded-concurrency background sweep (batches of 3, the same pacing as
the background-profile batches above), so the selected profile's own
recovery time no longer grows with how many other chats it is retaining
(t_edbdd961). This holds for the pending-restoration sweep even when there is
no other retained chat: a saved running chat whose resume or history read is
slow no longer holds the header on Reconnecting; a failure there still
reschedules the reconnect (t_83c97b50). The visible chat's own resume is also independent of that one
chat's saved content: Hermes resumes it tip-only (no stored messages over the
socket), and the chat is live and admits a new turn before its REST
transcript page - which can carry embedded image bytes - finishes
transferring; that page's refresh, and the chat's own images, continue in
the background and still complete before the overall reconnect settles
(t_0f45a26f). A retained chat whose resume Hermes refuses as not owned or
needing ownership coordination (for example a desktop session) is kept
readable and marked offline; it never fails the profile's recovery or turns the
header into "Conversation unavailable" (t_bda7ddf0). The same refusal while
restoring a journaled pending chat is also that chat's alone: its journal key is
dropped and the recovery continues (t_c68f7d17). Phone logcat (`WingConnection`) also carries a
`workspace.recovery_step` line for each awaited step of a profile's resume
(socket connect, visible chat resumed, chat resume, pending restore, journal,
session refresh) with its cumulative `elapsed_ms`, so a slow resume can be
localized even when the socket was already open and no `ws.connect_started`
appears.

Fork (Wing Voice): cold start (the connection's very first `initialize()`,
not a later resume) scopes its one-time restore sweep of a profile's
*queued outbox* - a prompt the user typed and queued in that profile's
composer before the app closed - to the single profile that initial
`switchProfile` selects, instead of looping every discovered profile. This
restore runs exactly once per connection, gated on the connection's genuine
not-initialized -> initialized transition; an ordinary later
`switchProfile`/`navigateProfile` call to a different profile never
re-triggers it, even though it connects that profile normally. That
restriction is deliberate, not an oversight: an earlier version ran it from
every `switchProfile` call, and a later profile switch during an in-flight
expired-draft replacement (`openSession(recoverExpiredDraft: true)`'s own
migration of the same `ComposerDraftStore` entry) raced this restore and
lost a queued prompt (`profile_workspace_controller_test.dart` "expired
unsubmitted runtime keeps its draft and project on replacement", caught by
CI run 45218741379). A profile the user has not opened at cold start keeps
its queued outbox untouched instead of being connected and disconnected
for nothing, but opening it later does not flush it either - the queued
prompt simply stays durable until something else sends it
(t_341c53a1). A profile's *durable pending turn*
(one still blocking admission when the app closed) is different: Activity
and notification recovery surface it across every served profile, not only
the selected one, so it still restores eagerly for every profile that has
one, regardless of which profile is selected - what changed there is only
the concurrency, the selected profile resumes first and alone, then the
rest resume in batches of 3 (the same batching the resume path above uses)
instead of one unbounded `Future.wait` opening every profile's socket at
once. Previously, right after the selected profile logged
`workspace.initialized`, *both* restored every served profile at once - a
real gateway connect per profile with a queued outbox, in addition to the
pending-turn fan-out - and each of those profiles' subsequent disconnect
could flip the connection-wide (deliberately unscoped, see below) transport
signal to unavailable and surface a false "Connection interrupted" alert
while the selected profile stayed healthy. `ServerConnectionStatus.transportAvailability`
itself stays intentionally unscoped across every served profile - it is the
Health "Alerts" surface's input (`health_alerts_session.dart`'s
`_observeConnection`), not the header's `phase` - so this fix is in what
triggers a profile's connect at cold start, not in how that signal
aggregates. A served profile with neither a durable pending turn nor a
queued outbox - the common case for one the user has merely looked at
before - is still never connected during cold start.

Fork (Wing Voice): Recents' own cross-profile project tagging is a separate
path from the restore sweeps above, and used to connect every discovered
profile's gateway on its own, every time the chat list refreshed (chat list
open, a pull refresh or its 30s background poll) - including profiles the
user has never opened (e.g. a `default`/`checker`-style profile that only
ever appears as a chip), and even a second, throwaway socket for the
selected profile alongside its own real one. Recents now reads a profile's
project tree only through that profile's own already-live gateway; a
profile with no live socket keeps its last-known project tags until the
user actually opens it, instead of being connected and disconnected just to
tag its recent chats (t_6e3f8566).

Fork (Wing Voice): opening a chat re-reads that same chat's own project
membership the same way, through a second call site that the fix above did
not cover. Re-reading membership for an already-open chat (its own cache
having gone stale, e.g. after a `sessions.changed` publication) used to open
a second, throwaway socket to the same profile the user is already looking
at, even though that profile's gateway is already live; it now reuses that
live gateway instead, and falls back to "Project unavailable" rather than a
throwaway socket on the rare race where the gateway is not live at read
time (t_03f5043c).

Fork (Wing Voice): device measurement after both fixes above (card
t_241cf7b0) found the fan-out survived through a third, independent caller
of the same two readers - the combined Chats list itself (see [Find and
organize chats and projects](chat-browser.md#gotchas)), which walks every
discovered profile on cold start (the list mounts before any chat is
selected) and on every return from an open chat, not just the Recents
refresh or an opened chat's own membership read. That walk now reuses a
profile's own live socket when it has one, the same rule as the two fixes
above, for its cosmetic canonical-bot-chat check; its project tree, which
backs this surface's own cross-profile browse/filter/organize feature for
every profile regardless of liveness, still seeds once per never-opened
profile but is cached from then on, so a later visit never reopens a
socket for it again. This also reduces the likely cause of a "Reconnecting"
badge reappearing for several seconds when opening a second chat shortly
after visiting the list: that walk's throwaway connects, several per
visit, were racing and congesting the selected profile's own resume; with
most of that burst gone (repeat visits no longer reopen anything, and
canonical checks for unopened profiles stop entirely), the badge has much
less of a burst left to react to. This explanation
is not separately verified by a device measurement in this same card - a
follow-up install/measure card confirms it against the two numeric targets
above (cold start socket count and the chat-switch badge).

Fork (Wing Voice): all three fan-out fixes above still contact every
discovered profile - cheaply, lazily or once-cached, but still every one of
them. Card t_e3531631 found that for an instance that only ever uses one of
several profiles configured on its Hermes host (a `default`/`checker`-style
profile that exists but is never opened is exactly this case), that
per-profile cost is itself the thing to remove, not shave further: a new
per-instance "Profiles shown" setting (see `connections.profiles_shown`
above) filters the single, shared `ProfileDiscovery` result at the point
every one of these fan-outs reads it - cold start's own discovery and
initial profile selection, Recents' and Activity's per-profile loops, and
detached-work's roster scan - so a filtered-out profile's name never reaches
any of them, the same way removing it from the server would. Durable
pending-turn restoration (`_restorePendingBatched`/`_restorePending`, the one
fan-out that is deliberately eager and global per the note above) is filtered
the same way: a pending turn in a hidden profile stays untouched instead of
reconnecting in the background, until the filter is lifted or that chat is
opened directly. The shared-group "default" owner `GroupNotificationSession`
reads and writes through (see the `onAttention`-driven activation in
`profile_workspace_controller.dart`) is gated by the same filter, so limiting
an instance to one profile also means it stops polling the group-notification
owner if that owner's profile is not in the list. Explicit, single-profile
actions - `switchProfile`, and the notification-open path
(`_selectChatProfile`) - validate the target against the real, unfiltered
server roster, never the filtered one, so opening an existing chat in a
hidden profile on demand (e.g. a notification tap) still works; only the
discovery view they publish back into the shared cache afterward is filtered,
so doing so does not un-hide every other profile in chips/browsers.

```sh
flutter test --no-pub test/profile_resume_freshness_test.dart test/profile_workspace_controller_test.dart test/profile_notification_recovery_test.dart test/profile_focus_recovery_test.dart test/profile_empty_history_test.dart test/workspace_connection_failure_test.dart test/server_connection_label_test.dart test/server_connection_status_test.dart test/connection_diagnostics_test.dart test/fork/resume_connection_burst_test.dart test/fork/visible_chat_resume_priority_test.dart test/fork/visible_chat_resume_bandwidth_test.dart
```

These regressions cover live-update and overlapping-read races, prolonged
startup/chat/notification outages, capped delays, immediate manual/foreground
recovery, permanent failures, disposal and avoiding duplicate submissions.
`connection_manager_test.dart` also covers the bounded read retry and its
cancellation/write boundaries; `profile_focus_recovery_test.dart` verifies that
an exhausted background HTTP failure leaves healthy chat recovery idle and that
subsequent network loss still recovers.
It also covers responsive route changes and failed live checks during an
overlapping conversation recovery.
`profile_resume_freshness_test.dart` also verifies that a retained chat's
instant reveal does not mark it opening, so dictation stays admitted while
its held resume is still in flight; `fork/resume_connection_burst_test.dart`
verifies a foreground/network-restore resume leaves idle background profiles
disconnected and opens at most the selected profile's socket, that a
background profile with a turn still awaiting admission is resumed too, and
that the selected profile always connects first, alone, before any
background batch starts. `fork/visible_chat_resume_priority_test.dart`
verifies that the selected profile's own visible chat resumes, and the
header leaves Reconnecting, even while several other retained chats of that
same profile are still stuck resuming - so the selected profile's recovery
time does not scale with its retained chat count and never waits on a
background chat the way it never waits on a background profile.
`fork/visible_chat_resume_bandwidth_test.dart` verifies that the visible
chat's own resume stays fast on a throttled (~0.5 MB/s) link regardless of
that chat's saved transcript length or embedded image bytes, and that it
still admits a new turn immediately rather than waiting on its transcript
page.
`profile_workspace_controller_test.dart` "cold start restores only the
initially selected profile's queued outbox; other profiles' queued outbox
is never auto-restored" and "a background profile's queued outbox refused
during cold start does not flip the connection unavailable while the
selected profile stays healthy" verify the cold-start fix above: a
background profile's queued outbox is never connected during
`initialize()`, switching to that profile later connects it without
re-triggering the one-time restore, and a background profile's own connect
failure over its queued outbox cannot reach `transportAvailability` while
that profile stays unopened at cold start. `profile_live_activity_test.dart`
"recovery resolves a title in a profile whose list is not loaded" and
`profile_workspace_registry_test.dart` "process recreation restores only
matching owners without resubmitting" guard the part that stayed eager and
global: a durable pending turn in a profile other than the selected one
still restores and surfaces in Activity.
`server_connection_status_test.dart` verifies the
header's phase and Retry admission ignore a background profile's recovery,
failure or live-socket drop while still reacting to the selected profile's
own state and to startup/notification recovery; `connection_diagnostics_test.dart`
verifies the per-step resume timeline.
`profile_empty_history_test.dart` verifies that an HTTP history failure remains
visible and retryable while the live socket stays connected, and that an explicit
history retry clears the limited status without starting chat recovery.
`profile_filter_sheet_test.dart` pins that the "Profiles shown" sheet scrolls its
profile list while "Save profiles shown" stays pinned and tappable with 30
profiles on a phone-sized surface, and that the last (initially off-screen)
profile is unreachable until scrolled, then selectable and saved;
`profile_workspace_controller_test.dart`'s "instance profile filter
(t_e3531631)" group verifies the "Profiles shown" setting above: filtering to
one profile contacts no other profile's socket, RPC or REST read, at cold
start or through an explicit Recents/Activity refresh, even for one with a
durable pending turn; an explicit "all profiles" selection is a no-op,
matching the unfiltered fan-out order and restoration exactly; and opening a
filtered-out profile's chat on demand still connects it, without un-hiding it
in the published discovery list.

A continuous backward swipe can cross both earlier setup cards. The chosen card stays visible after release; returning to the address retains completed results younger than five minutes and preserves entered fields. Navigation never extends that window; expired results require another check before advancing or saving. Leaving during a pending check still cancels it.

Transport outages use the existing Alerts presentation, so acknowledgement or
snooze does not leave a duplicate outage banner in the workspace. The status
indicator still opens connection details. A failure specific to opening a chat
keeps local recovery beside the affected view.

Saved access also identifies [cross-instance group members](bots.md). Replacing or
removing that access retires pending peer work. Another saved connection with the
same profile name cannot substitute for the member’s installation. Wing reads
existing RoomLink capabilities; endpoint setup remains an operator task.
