## Wing Voice (fork)

This is `birkschmithuesen/Wing`, a fork of [`tarkilhk/Wing`](https://github.com/tarkilhk/Wing) (app id `com.tarkilhk.wing.voice`) that adds fully offline, hands-free voice interaction on top of upstream Wing.

- [Offline speech input (Silero VAD + Parakeet)](docs/VOICE.md)
- [Conversation mode](docs/VOICE.md)
- [Conversation mode with the screen off](docs/VOICE.md)
- [Auto mode (full-screen talk button for driving)](docs/CAR_MODE.md)
- [Barge-in and steering while Hermes works and while being read to](docs/VOICE_BARGE_IN.md)
- [German/English read-aloud per sentence](docs/VOICE_LANGUAGE.md)
- [Read-aloud queue](CHANGELOG.fork.md#read-aloud-queue-a-new-reply-waits-its-turn)
- [Bluetooth and car microphone](docs/VAD_INPUT.md#microphone-route)
- [Car kit stays on the voice channel for the whole conversation](docs/VAD_INPUT.md#car-kit-sco-hold-conversation-wide-birk-decision-2026-10-19)
- [Offline behaviour](docs/CAR_MODE.md)
- [Conversation mode releases its microphone wakelock when the loop ends](CHANGELOG.fork.md#backgroundvoiceservice-now-releases-its-wakelock-when-the-conversation-loop-ends)
- [Optional "ready" beep when conversation listening starts](docs/VOICE_BARGE_IN.md#settings)
- [Conversation mode no longer dies silently: live-activity keep-alive, journaled loop-end reasons, "ready" cue after read-aloud and an "ended" tone](docs/VOICE_BARGE_IN.md#settings)
- [A backgrounded active group discussion polls at most once a minute instead of reconnecting every 5 seconds](CHANGELOG.fork.md#a-backgrounded-active-group-discussion-stops-reconnectingre-authenticating-every-5-seconds)
- [Hermes Cloud sign-in backs off instead of looping against a buggy token expiry](CHANGELOG.fork.md#hermes-cloud-sign-in-no-longer-rotates-its-refresh-token-in-a-tight-loop-against-a-buggy-expiry)
- [Scheduled-tasks admin pages stop polling while backgrounded; a watchdog logs any component that keeps waking the app](CHANGELOG.fork.md#scheduled-tasks-admin-timers-stop-ticking-on-pause-instead-of-only-gating-their-callback-plus-a-background-wake-up-watchdog)
- [Cold start no longer fans a gateway socket out to every profile's queued outbox, or shows a false "Connection interrupted" alert, right after the selected profile connects](CHANGELOG.fork.md#cold-start-no-longer-fans-a-gateway-socket-out-to-every-served-profiles-queued-outbox-right-after-the-selected-one-initializes)
- [Recents and the chat list no longer open a throwaway gateway socket per profile](CHANGELOG.fork.md#recents-stops-opening-its-own-throwaway-gateway-socket-for-every-discovered-profile-on-every-refresh)
- [Opening a chat reuses its own live socket to re-read project membership instead of opening a throwaway one](CHANGELOG.fork.md#opening-a-chat-no-longer-re-reads-its-own-project-membership-through-a-throwaway-socket-either)
- [The combined chat list no longer fans a socket out to every profile on cold start or every return to the list](CHANGELOG.fork.md#the-combined-chat-list-stops-fanning-a-socket-out-to-every-profile-too)
- [A "Process updates unavailable" health alert clears once its chat is closed, and never fires for a detached/reaped session](CHANGELOG.fork.md#a-closed-chats-process-updates-unavailable-alert-no-longer-outlives-the-chat)
- [An instance can be limited to chosen profiles, with the selected one always initialized first](docs/features/connections.md)
- [Heartbeat `NO_REPLY` turns raise no notification, no unread mark and no Recents bump](docs/features/notifications.md)

All fork changes, with their merge commits, are tracked in [`CHANGELOG.fork.md`](CHANGELOG.fork.md).

---

<p align="center">
  <a href="https://tarkilhk.github.io/Wing/">
    <img src="docs/images/wing-readme-hero-tagline.png" alt="Wing: Your agent, with you. Visit the Wing website." width="1000">
  </a>
</p>

# Wing for Android

Wing is an open-source Android companion for [Hermes Agent](https://github.com/NousResearch/hermes-agent). Work with your agent from your phone while it runs on your server.

[**Download Wing**](https://github.com/tarkilhk/Wing/releases/latest) · [**Explore Wing**](https://tarkilhk.github.io/Wing/)

Requires Android 10 or newer and a Hermes server you can reach from your phone.

## Switch between profiles and projects

Tap a profile to focus its chats, or combine profiles in one view. Choose projects, group and sort conversations, and select the details you want to see. Wing remembers your view for each connection.

<p align="center">
  <a href="https://tarkilhk.github.io/Wing/workspaces.html">
    <img src="website/assets/screenshots/profiles-light.png" alt="Wing profile switcher with the personal profile selected and the Profile filter open" width="260">
  </a>
</p>

[Profile switching and view controls](https://tarkilhk.github.io/Wing/workspaces.html)

## Multitask with Recents

Find running chats and conversations waiting for your input across profiles. From any chat or group discussion, swipe sideways with two fingers to switch, or pinch into a card stack and tap another conversation. Unread cues help you spot new replies while working elsewhere. Pull down to refresh Recents, or tap Retry when a read fails.

<p align="center">
  <a href="https://tarkilhk.github.io/Wing/recents.html">
    <img src="website/assets/screenshots/recents-stack-dark.png" alt="Wing Recents card stack with conversation previews for switching chats" width="260">
  </a>
</p>

[Explore Recents and gestures](https://tarkilhk.github.io/Wing/recents.html)

## Bots and group discussions

Find bots across your saved connections and return to each bot's continuing chat. Pin favorites and give each one a distinct name and appearance. Bring 2–6 bots into a shared discussion with a shared purpose and routing choices. Follow member progress and extend a discussion when it needs more rounds. Hermes coordinates the work on your server, so it can continue after Wing closes.

<p align="center">
  <a href="https://tarkilhk.github.io/Wing/bots.html">
    <img src="website/assets/screenshots/bots-dark.png" alt="Wing Bots roster with distinct avatars, a pinned bot and working or needs-input states" width="260">
  </a>
</p>

[Explore Bots](https://tarkilhk.github.io/Wing/bots.html)

## Take over your agent's desktop

Open a bot's screen, take control and use your phone's keyboard, touch gestures or clipboard to finish a step yourself. Keep the conversation beside the desktop, then hand control back with a note asking the agent to continue. Requires a configured Hermes Bot Screen.

[Explore desktop control](https://tarkilhk.github.io/Wing/bots.html#screen)

## Live work

Follow reasoning and timed tool runs as an answer streams. Open Tasks or Subagents to inspect progress, or use Background to read terminal output and stop a running command. Open a subagent to read its work and preview or share its files. Steer or stop a run, expand the queued count to manage follow-ups, or branch from a saved answer once the chat is idle. Add server files with @ and choose skills with / while composing.

<p align="center">
  <a href="https://tarkilhk.github.io/Wing/live-work.html">
    <img src="website/assets/screenshots/activity-dark.png" alt="Wing Activity with Timeline, Tasks and Agents tabs, and an expanded tool call showing its code and output" width="260">
  </a>
</p>

[Explore live work](https://tarkilhk.github.io/Wing/live-work.html)

## Talk to your agent

Talk to your agent through **GPT Live using your ChatGPT subscription**. Ask
Hermes to do work and hear the results while you move between apps or lock your
phone. Separately billed OpenAI API access is also available. Start from
an ordinary chat or a Bot Chat using the waveform beside the message microphone.
A compact floating call card keeps the duration and controls available as you
navigate. Enter another conversation to reveal captions and a return-to-chat
control; the call stays with its original chat. Group discussions do not offer
live voice.

**Requires the [Wing plugin for Hermes](docs/WING_PLUGIN.md)** installed and
enabled on your server for that profile. Updating the Android app does not
install the server plugin.

<p align="center">
  <a href="https://tarkilhk.github.io/Wing/voice.html">
    <img src="website/assets/screenshots/live-voice-dark.png" alt="Sample GPT Live conversation in Wing with spoken messages and the compact floating call card" width="260">
  </a>
</p>

Full GPT Live conversations are not yet saved to Hermes history or memory because
Hermes does not yet expose the supported recording operation Wing needs for
externally spoken turns. Delegated task results are saved normally. Follow
[the upstream request](https://github.com/NousResearch/hermes-agent/issues/121045)
and [the related persistence PR](https://github.com/NousResearch/hermes-agent/pull/87053)
(still unmerged when checked on 9 November 2026).

Choose a GPT-Live voice in App settings, with separate saved choices for
subscription and API calls. Preview subscription voices offline before calling;
API voice previews are not available yet. Changes apply to your next call.

[Explore live voice and setup](https://tarkilhk.github.io/Wing/voice.html)

## Add the Wing plugin to Hermes

The **Wing plugin for Hermes** is a separate, open-source server plugin that adds
GPT Live conversations and email draft cards to Wing. Open **App settings → Hermes
→ Wing plugin** to install, enable or update it for each profile where you want
these features. Check the result for any required restart and start a new chat
to use newly enabled tools. Ordinary chats, dictation and read-aloud work without it.

[Explore the plugin and setup](https://tarkilhk.github.io/Wing/wing-plugin.html) · [Plugin source](https://github.com/tarkilhk/wing-hermes-plugin)

## Draft an email, then send it from your phone

With the Wing plugin's email tool enabled, ask Hermes for a draft. Review its
recipients, subject and body in a native card, then open it in your chosen email
app to edit and send. Ask for revisions without changing older cards. No email
account connection to Hermes or voice subscription is required.

[Email draft cards](docs/WING_PLUGIN.md#draft-an-email)

## Answers and files

Read wide tables as grids, with horizontal scrolling when needed, or switch to stacked rows. Open reading mode or turn the phone sideways for more room. Copy highlighted code or whole replies, listen to answers, and preview, save or share files. Hold a web link to select its label or choose where to open it. Edit an earlier message, or restore its checkpoint after confirming removal of later history.

<p align="center">
  <a href="https://tarkilhk.github.io/Wing/results.html">
    <img src="website/assets/screenshots/results-light.png" alt="Wing answer with formatted Markdown, a table, code controls and an output file to download or preview" width="260">
  </a>
</p>

[Explore answers and files](https://tarkilhk.github.io/Wing/results.html)

## Administration

Manage models, instructions, skills, connectors and scheduled tasks for each profile. Complete supported connector requests from a chat, and use Versions & updates to follow an accepted Hermes update through reconnects and restarts.

<p align="center">
  <a href="https://tarkilhk.github.io/Wing/administration.html">
    <img src="website/assets/screenshots/administration-dark.png" alt="Wing Administration with profile switching, model settings, agent instructions, skills, connectors and scheduled tasks" width="260">
  </a>
</p>

[Explore Administration](https://tarkilhk.github.io/Wing/administration.html)

## Scheduled work

Schedule recurring or one-off work on Hermes, set its timezone and missed-run policy, and deliver results to a bot group. Stop a current run without disabling its schedule and inspect recent runs. When a task fails, open an investigation chat with the responsible profile.

[Explore scheduled tasks](https://tarkilhk.github.io/Wing/scheduled-tasks.html)

## Health

Check host resources, backend diagnostics and profiles. Review connection, resource and profile issues in **Hermes health → Alerts**, or tap the header warning triangle for a quick view. Acknowledge or snooze an issue and undo either choice from its details.

<p align="center">
  <a href="https://tarkilhk.github.io/Wing/health.html">
    <img src="website/assets/screenshots/health-light.png" alt="Wing Health with Alert settings, host resources, server diagnostics and profile checks" width="260">
  </a>
</p>

[Explore Health](https://tarkilhk.github.io/Wing/health.html)

## Analytics

Compare activity, token usage and estimated cost across all profiles on an instance, or focus on one profile, model or time period.

<p align="center">
  <a href="https://tarkilhk.github.io/Wing/usage.html">
    <img src="website/assets/screenshots/analytics-dark.png" alt="Hermes analytics showing daily activity, token totals, model breakdowns and token trends" width="260">
  </a>
</p>

[Explore Analytics](https://tarkilhk.github.io/Wing/usage.html)

## Install and connect

1. Download the signed APK from the [latest release](https://github.com/tarkilhk/Wing/releases/latest). Choose **arm64-v8a** for most current phones.
2. Follow the [connection guide](https://tarkilhk.github.io/Wing/get-started.html) to connect to the Hermes gateway Webapp, choose a profile and send your first message.

For server and proxy configuration, see [self-hosting](docs/SELF_HOSTING.md). Your Hermes setup needs a configured model provider; your server and providers may have their own costs.

## Help and contribute

For recurring connection or recovery problems, open **App settings → About → Diagnostic logs** and tap Share. Wing prepares the ZIP on your phone, even offline. See the [diagnostics guide](https://tarkilhk.github.io/Wing/get-started.html#diagnostics) and [privacy policy](PRIVACY.md#local-diagnostic-logs) before sharing.

[Report an issue](https://github.com/tarkilhk/Wing/issues) · [Contributing](CONTRIBUTING.md) · [User guides](docs/README.md) · [Changelog](CHANGELOG.md) · [Security](SECURITY.md) · [Privacy](PRIVACY.md)

## Support Wing

[Sponsor on GitHub](https://github.com/sponsors/tarkilhk) · [Buy me a coffee](https://ko-fi.com/tarkil)

[MIT license](LICENSE) · [Third-party notices](NOTICE.md)
