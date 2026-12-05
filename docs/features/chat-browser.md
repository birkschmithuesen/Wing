# Find and organize chats and projects

Filter and open the intended chat, manage its project or row actions, and return to the retained browser after a change or failed read.

Feature ID: `chat-browser`.

## Sub-features

- `chat-browser.find` — Search and filter chats and projects.
  The saved grouping and sort order apply immediately as the initial chat list
  loads. Once loaded, live updates keep rows in place until a refresh, return
  to Chats or explicit sort choice establishes a new order.
  Working status includes detached child tasks and background processes known
  to the connected gateway. Recents uses the same captured profile and saved
  conversation when opening that work; discovery does not attach the chat.
  Connection outages appear once in Alerts; Recents keeps cached chats visible
  without an inline outage message. Open the alert or status icon for connection
  details and retry. Partial refresh failures on available transports still show
  one summary. An unavailable catalog is not presented as an empty chat list.
  A turn whose whole reply is a silence marker (heartbeat `NO_REPLY`) neither
  marks the chat unread nor moves it or its preview in Recents.
  Pull down at the top of Recents to refresh, including short or empty lists.
  Partial-load warnings also offer an icon-only Retry action. Both use the same
  workspace refresh, retry failed reads immediately and keep known cards usable
  while the header Wing indicates progress. A failed retry keeps recovery
  available; successful reads clear the warning.
  Recents suspends its display work while Wing is paused and catches up previews
  and unread state on resume. Repeated connection updates reuse unchanged saved
  message summaries; edits still replace them.
  Project names and icons stay visible while invalidated metadata refreshes or
  a project read fails. A successful refresh applies reassignment or removal to
  both opened and unopened chats.
  The opened chat's confirmed title updates its cached row without fetching
  the chat catalog. Returning to Chats immediately uses that title and its known
  project for the initial preview; the normal entry read then confirms grouping.
  Global session-change signals do not refresh unopened chats or rescan the list.
  Once the workspace is ready, Wing prepares Recents quietly in the background.
  Opening it reuses the shared catalog or joins preparation already underway;
  an early visit retains loading feedback until the initial read settles.
  Hidden Recents does not poll, and warm-up does not repeat on every app resume.
  A profile the connected gateway permanently refuses (profile mismatch or
  unavailable) shows disabled, with a "not served by this gateway" hint, in
  both the profile picker row and the header's chat profile filter instead of
  being a selectable choice; see `notifications` for how that status is
  tracked for the life of the connection.
- `chat-browser.open` — Enter the captured row immediately.
- `chat-browser.organize` — Change a chat or project and retain browser state. The current-project card in Move to project has an icon-only cross to remove a chat from its project. Confirmation moves it to the captured profile's default folder, keeping messages and drafts. New projects start in the captured profile's default folder and propose a kebab-case subfolder as the name changes; typing or choosing a location keeps that override.

## How to get to it (user POV)

Choose Chats in the drawer. Search or filter by profile and project, tap a row to open it, use row actions to organize it, or long-press New chat to reveal New project.

Choosing a folder in Edit project and saving makes it the project's only folder association.
Chats in other folders leave that project's group, keeping their working folders
and messages. Choose the current folder again and save to remove leftover associations from
earlier edits. Name, color and icon edits leave the folder links unchanged. Failed cleanup keeps the editor open for retry.

New chat in a project that fails because the connection dropped while the
chat was being created says "Connection lost while creating the chat" (not a
project-change message). The server may already have made that chat; tapping
New chat again opens it (same source, same folder, still empty, started
shortly before) instead of creating a second one. Adoption is bounded: a lost
request is remembered for at most 5 minutes; a retry later creates a new chat.
Only an empty gui chat in the same folder is adopted (folder compared without a
trailing slash; without a folder, any empty gui chat) and one that started
within 120 s before the request. The expired-draft replacement on reconnect
uses the same path. Fork-owned:
`lib/fork/lost_create.dart`, verified by `test/fork/lost_create_test.dart`.

Searching chat contents asks the server only for a query of three or more
characters (after trimming); a shorter query still matches loaded titles but
sends no request, because the server needs 4-10 s for a short prefix and answers
one socket's requests one at a time. Fork-owned: `lib/fork/search_gate.dart`,
verified by `test/fork/search_gate_test.dart` and `test/chat_browser_data_test.dart`.

Only saved Hermes projects appear as projects in Wing. Automatic folder groups
from Hermes, such as a group named `projects` for the profile's default folder,
are unassigned chats in Wing. Their chats remain visible; those generated groups
have no project editor or move destination.

To remove a chat from its project, open Move to project from its row actions or
tap the project in the conversation header. Tap the cross in Current project,
then confirm. Cancel keeps the assignment. Chats already in the default bucket
have no removal cross. A failed move keeps the picker open with an error and retry.
If the chat is still working, confirmation shows why it cannot move. Retry in
the same picker after the work finishes; admission uses the current chat state.
Choosing another project and tapping the removal cross use the same Move chat
confirmation, naming the destination and keeping messages and drafts.
Moving a saved chat prepares its Hermes execution policy automatically before
changing the folder; opening or sending a message in the chat first is unnecessary.

Chat-list read failures place the icon-only Retry inside the error notice. Reloads keep the existing header progress cue and disable repeated recovery while reading. Browser, pagination and focus-recovery suites drive that action through the production view.

## Driving it with Wing harnesses

Preconditions: use the [shared baseline](../FEATURE_MAP.md#baseline-preconditions). Use the [verification workflow](../../.agents/skills/verify-wing/SKILL.md) for launch, readiness, evidence and cleanup.

- **Host boundary:** run the focused suites below; their supplied transport/platform responses limit the proof.

  ```sh
  flutter test --no-pub test/chat_browser_transport_test.dart test/profile_workspace_browser_test.dart test/profile_row_actions_test.dart
  flutter test --no-pub test/profile_selector_test.dart test/chat_profile_bar_test.dart
  flutter test --no-pub test/workspace_activity_filters_test.dart test/profile_recents_test.dart test/app_shell_navigation_test.dart
  flutter test --no-pub test/profile_recents_visibility_test.dart
  flutter test --no-pub test/profile_pagination_browser_test.dart
  flutter test --no-pub test/chat_browser_data_test.dart test/chat_list_target_test.dart
  flutter test --no-pub test/project_picker_design_test.dart
  flutter test --no-pub test/server_files_repository_test.dart test/profile_project_management_test.dart test/profile_project_actions_test.dart test/project_folder_picker_test.dart test/project_icon_picker_test.dart
  ```

  Pagination checks count browser and startup Recents reads separately, keeping
  both bounded while preserving unique pinned rows.
  Startup ordering checks cover every initial snapshot and the production Chats
  route with another profile held, in both themes at normal and doubled text.
  Live-update checks preserve row stability after the initial read settles.
  `chat_browser_mutations_test.dart` asserts zero catalog requests for confirmed
  titles and global signals, title retention through an older held read and
  suspension, and fresh catalog authority over an opened chat's cached preview.
  The `opened chat metadata is local` cases in `chat_list_target_test.dart` open
  the conversation and return through Android Back in both themes at normal and
  doubled text size. They hold the normal entry read while checking that the
  confirmed title and project are already visible.

- **Android `journeys`:** the owned-emulator driver exercises its named production-control scenarios. Require the strict receipt and [shared proof rules](../FEATURE_MAP.md#driving-and-proof); read the completed names to establish which paths ran.

  ```sh
  python3 scripts/test_nightly_native.py journeys --output build/feature-verification/chat-browser
  ```

The Recents outage matrix covers simultaneous chat/bot/group refresh failures,
cached content, transport-only updates, no inline outage notice and successful recovery in both
themes at normal and doubled text size. Add `--dart-define=CAPTURE_RECENTS=true`
to the activity suite to capture its rendered states. The app-shell Recents route
checks also require one summary when both profiles fail to refresh.
The app-shell Recents route cases drive Retry through held failure and pull
refresh through held chat and group reads, then open a retained card during a
refresh. They check the header feedback, retry admission, recovery and departure
in both themes at normal and doubled text size (with reduced motion at doubled
size). The visibility suite drives pull refresh on short and empty lists and
checks that concurrent requests join the existing owner. The catalog suite also
checks that joining Retry upgrades an automatic refresh's failed reads without
starting another chat refresh. The bot scheduling suite
checks immediate failed-read retries while successful reads retain their cadence:

```sh
flutter test --no-pub test/bots_refresh_scheduling_test.dart
```

Use `--dart-define=CAPTURE_MENU=true` and
`--dart-define=CAPTURE_FONT_DIR=build/recents-review-fonts` with the app-shell suite
to capture the warning, Retry and held pull-refresh states. Supply
`Roboto-Regular.ttf` and `MaterialIcons-Regular.otf` in that ignored font directory.

Run `test/profile_recents_test.dart` with
`--dart-define=WING_PERF_INSTRUMENTATION=true` to enforce the unchanged-history
summary work budget. Its lifecycle checks also verify that paused connection
updates do not rebuild the catalog and background replies appear on resume.
Its project regression delivers a session-change event, holds and fails the
refresh, then confirms reassignment and removal; opening a chat must still
request fresh membership. The activity suite verifies that the rendered project
name/icon survives invalidation in both themes at normal and doubled text size.
The row-action suite checks that confirmed moves and removals update Recents
immediately, including chats that have never been opened.
The visibility suite starts on Chats and opens Recents through the drawer with
startup preparation held or completed. It checks cached cards, visible pending
feedback, no duplicate chat/group reads, deferred foreground admission, failure
recovery and no hidden polling. Add `--dart-define=CAPTURE_RECENTS_LOADING=true`
to capture the rendered Recents loading and settled states.

The creation-route host checks enter New project through its FAB and menu,
verify the profile default and generated location, save the proposed path, and
retain manual locations through name edits and delayed reads. They also cover
read failure/retry, cancellation, and the existing folder and edit journeys.
The native creation journey waits for the new project's row menu to become
reachable after keyboard dismissal before verifying edit and delete actions.

Removal checks use the production picker and confirmation, holding the default
folder read, saved-chat preparation, mutation snapshot and write separately. They cover cancellation,
read/write failure and retry, immediate membership cleanup, draft preservation,
and profile retirement. The design suite inspects the assigned card and
confirmation at normal and enlarged text in both themes.
The Chats overflow checks enter through the row's trailing action button and
verify that its inherited icon styling cannot fade the filled confirmation glyph.
The project-action suite also supplies an automatic root-folder group alongside
a saved project, verifies its chats remain unassigned in the browser and header,
and excludes the generated group from project actions and move destinations.
The profile selector and chat profile bar widget suites check that a profile
name listed as unserved renders disabled and does not invoke its tap/long-press
callbacks, while a served profile alongside it stays selectable.

## Gotchas

New chats carry Wing's mobile client identity and installed version, including
ordinary, project, replacement and canonical Bot Chat creation. See the
[connection attribution checks](connections.md#gotchas). Existing chats retain
their server-owned creation metadata.

Bot chats are hidden from the ordinary list unless Show automated chats is enabled. A completed row mutation and a successful background refresh are separate observations. Move and delete use a fresh owner-issued revision and execution generation; a concurrent turn or edit can refuse the action without changing the row. Delete retires the runtime through the same stock owner transaction that removes its history.

Tapping a row for a chat already retained from an earlier visit reopens it
instantly without a visible Reconnecting state or blocked dictation (see
[Connect to Hermes](connections.md#gotchas) and [Dictate, hear replies and
have live conversations](voice.md#gotchas)). The New chat FAB disables while
`workspace.recovering` (the current profile's own reconnect) is running;
Fork (Wing Voice): a foreground/network-restore resume across several loaded
profiles now recovers them in small batches instead of opening every
profile's gateway socket at once, so one profile's socket trouble no longer
keeps an unrelated profile's New chat disabled for as long (t_a8358240).

Fork (Wing Voice): the combined Chats list (every profile in one browser,
`chat_browser_data.dart`) used to open a brand-new throwaway gateway socket
for every discovered profile, on every visit - cold start (the list mounts
before any chat is selected) and every return from an open chat - to check
for a canonical Bot Chat and read project membership, even for a profile
the user had never opened. Device measurement (card t_241cf7b0, following
up on t_6e3f8566/t_03f5043c) found this third, independent caller of the
same readers survived both of those fixes: cold start still showed a
serial per-profile socket walk interleaved with the selected profile's own
connect, and every list-chat-list round trip reopened sockets for profiles
the user never selected. Canonical bot chat (cosmetic row styling) and
project membership both now reuse a profile's own live socket when it has
one. Canonical bot chat otherwise skips a never-opened profile instead of
opening a socket just to check - the same profiles-without-a-live-socket-
keep-stale-tags rule Recents already follows. Project membership backs this
feature's own cross-profile browse/filter/organize surface for every
profile, live or not, so it cannot go without data the same way; a
never-opened profile's project tree still seeds once through a throwaway
socket, but that read is cached from then on - a later visit, including a
brand-new instance of this combined browser from returning to the list,
reuses the cache and never reopens a socket for that profile's projects
again.

Fork (Wing Voice): an instance's "Profiles shown" setting
([connections.md](connections.md)) filters the discovery this walk reads
from, so a filtered-out profile never appears in this combined browser (or
the above per-profile seeding/caching) at all - the same way it never
reaches Recents or Activity either.
