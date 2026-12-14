# Jambul

A free notch utility for macOS: small, quiet and fast.

[Download Jambul](https://jambul.web.id) · [Release notes](CHANGELOG.md) · [Report a bug or suggest a feature](https://github.com/Nyetokid/Jambul/issues/new/choose)

Jambul turns the notch into a living island. Hover over it to open it, move away to close it, or click to toggle. Activities that are running rest beside the notch, and short messages, called peeks, slide out when something happens.

> [!NOTE]
> **Jambul is now developed privately.**
>
> Starting with version 0.12.0, Jambul will be distributed as closed-source software. Jambul remains free to use and is actively maintained.
>
> This repository continues to host official releases, documentation, bug reports and feature requests.
>
> [Version 0.11.0](https://github.com/Nyetokid/Jambul/tree/v0.11.0) remains available as the last open-source release under its original license.
>
> Thank you to everyone who has supported Jambul along the way. ❤️

## Features
- **Timer:** pick 1, 5, 10, 15, 25, 45 or 60 minutes. Hover to see when it would end. A hot air balloon takes off when you start the timer and descends as time runs out. A small dial and the time left rest beside the notch; open the island to add a minute, pause or cancel. When it ends you get a peek, a sound and haptic taps on the trackpad. If the Mac was asleep, the timer ends once it fully wakes; if the screen was locked, the peek waits until you unlock it.
- **Keep Awake:** keeps the display on until you turn it off, for long downloads, builds or coding agents. Click the sleeping moon to wake it up. The sun rises over the lake, and the eyes and elapsed time appear beside the notch. It turns itself off at 20% battery (or 5%, if you turned it on below 20%) or, when you choose Until Done, once the monitored coding sessions finish.
- **Prayer times:** turn on Settings → Prayer and choose an Indonesian province, then a city or regency. The Prayer tab follows that area's time zone, even when you travel. Choose a 5, 10 or 15 minute countdown beside the notch, or just a peek when it's time. Fasting adds Imsak and marks Maghrib as Iftar. Sound is optional.
- **[Live Activities](#live-activities):** follow terminal commands beside the notch, see progress from scripts that report it and keep the display on until the last command finishes.
- **Battery:** peeks when the charger is plugged in or out and when the battery is full, plus low-battery warnings at 20% and 5% that wait until you can see them.
- **System:** a tab with your Mac's temperature, memory, CPU load and free disk space, read only while it's open, naming the app using the most CPU while it's busy. Peeks warn when your Mac runs hot, works hard for ten minutes, or runs out of memory, and while it's hot or out of memory a sign stays beside the notch. You can turn the warnings off in Settings.
- **Usage limits:** how much of your Claude and Codex limits you've used and when they start over. Peeks warn at 80% and 95% and when a limit runs out, and a peek tells you when it's back. Each subscription can be turned on or off in Settings; Codex starts off. Automatic Antigravity usage checks via headless `agy -p` are paused.
- **Coding sessions.** Follow Claude Code, Codex and Antigravity in one Sessions tab and one indicator beside the notch. Peeks show confirmed requests for your attention and how turns end. Enable each client in Settings. For Codex, review Jambul's hooks in `/hooks` and start or reopen a local session. Codex needs a reachable shared App Server for live approval and question status. Reopen `agy` to load its hooks and status line.
- **Si Jambul:** a crested bird peeks over the island with a move for each kind of news: it nods, winks or claps when a session is done, yawns when the battery runs low and fans itself when your Mac runs hot. It visits at most once in ten minutes for each kind of news. Reduce Motion skips those visits and keeps the bird still on Home. You can turn Si Jambul off in Settings.
- **Home and tabs:** the first time you open the island, Si Jambul greets you from a fence. Move the pointer near the bird to catch its eye or stroke its crest. The view changes through the day, with the date, battery level and a shortcut to a session waiting for you or a running command. After that the island opens on the last tab you chose.
- **Full screen friendly:** at rest the island never covers a full-screen app, and opened there it shows the day and time the hidden menu bar would. It can also hide completely in full screen; news you must see, like a timer ending, still shows.
- **Settings:** open at login, hover speed, haptic taps, hiding in full screen, Si Jambul, the timer's sound, system warnings, coding sessions, and which usage limits to show. Reduce Motion is respected.

## Requirements
- macOS 27 or later.
- Made for MacBooks with a notch. On other screens the island appears when you move the pointer to the top center.

## Install
1. Download the latest `Jambul-<version>.zip` from [jambul.web.id](https://jambul.web.id) or [Releases](https://github.com/Nyetokid/Jambul/releases), unzip it, and move `Jambul.app` to Applications.
2. Optionally, check the download against its checksum: `shasum -a 256 -c Jambul-<version>.zip.sha256`.
3. Open Jambul. It isn't notarized by Apple yet, so macOS refuses to open it the first time. Go to System Settings → Privacy & Security, find the message about Jambul, and choose **Open Anyway**.

Jambul lives in the notch and in the menu bar, not in the Dock.

## Live Activities
[Install and open Jambul](#install), then run this in Terminal:

```sh
jambul() { /Applications/Jambul.app/Contents/MacOS/Jambul "$@"; }
jambul --version
jambul run --title "Short break" -- sleep 10
```

The function lasts for this shell. Put `--` before the command and its arguments. Without `--title`, the name is the executable's last path component. Use a single line of up to 160 UTF-8 bytes. `jambul --help` lists the commands.

The notch shows elapsed time unless the command reports a percentage. Progress moves forward from 0 to 100; only the command exiting marks it done. For example:

```sh
jambul run --title "Progress demo" -- /bin/sh -c '
  for n in 0 25 50 75 100; do
    "$JAMBUL_CLI" progress "$n"
    sleep 2
  done'
```

Hover over the train or the command’s time or percentage beside the notch, or click the command on Home. This opens a temporary page, not a tab. Move away and the next time you open the island from the camera it returns to your last tab. **Next** switches between commands. **Keep Awake** here lasts until all monitored commands finish, including ones started later. It doesn't replace an existing hold. You can turn it off on the Keep Awake tab.

Jambul monitors up to 32 commands at a time. If the island is full or closed, the command still runs in Terminal with its usual input, output and exit code, but Keep Awake won't wait for it. The CLI warns if the command isn't monitored or if the app doesn't confirm in time. Quitting Jambul ends monitoring and the command's Keep Awake hold, not the command. Reopening doesn't reconnect it.

Commands that finish together share a peek. For a failure or disconnect, open **Command Issues** in Jambul’s menu bar menu to see the name and exit code or disconnect notice, even if a later command succeeded. Click an issue to dismiss it. The menu item disappears when none remain.

## Open Source Archive
To build [Jambul 0.11.0](https://github.com/Nyetokid/Jambul/tree/v0.11.0), install Xcode 27, XcodeGen and gitleaks, then run:

```sh
git clone --branch v0.11.0 --single-branch https://github.com/Nyetokid/Jambul.git Jambul-0.11.0
cd Jambul-0.11.0
./scripts/setup.sh
./scripts/run.sh
```

## Privacy
Prayer times are off by default. When you enable them, Jambul asks [EQuran.id](https://equran.id/apidev/shalat) for area names and monthly schedules based on Bimas Islam data. EQuran.id sees your IP address, the area you request and the month and year. Search text stays on your Mac. Jambul doesn't use Location Services. It saves your selection and two months of schedules locally for offline use. Turning Prayer off stops these requests and reminders but keeps your selection and saved schedules.

Once a day Jambul asks jambul.web.id whether a newer version is out, and tells you in a peek and in its menu when one is. The check names Jambul's version, macOS's version, the day, and whether it is this install's first check ever, of the week or of the month, so the site can count how many Macs use Jambul. Nothing identifies your Mac: Jambul makes no ID and sends no name, and the site looks up the country from the address, then forgets the address and keeps only daily counts. To turn the check off, run `defaults write com.debikurnia.Jambul checksForUpdates -bool false`; with Prayer also off, Jambul makes no network connection of its own. For Codex usage limits it runs the local Codex CLI, which contacts its own service, as described below. Its settings stay in its preferences on your Mac. To tell full-screen spaces apart it reads SkyLight, a private macOS framework, at runtime; if that ever stops working, Jambul treats every space as a regular desktop instead of failing. For the System tab and its warnings it reads the CPU's temperature through a private part of IOKit in the same way, and which of your own apps use the most CPU or memory; none of it leaves your Mac.

For Claude Code's sessions, once you agree in Settings, Jambul adds hooks to `~/.claude/settings.json`, keeping a copy of the original and leaving your other hooks as they are. Each hook hands what Claude Code tells it to Jambul over a socket only your account can open, and returns at once. When a session goes quiet in the middle of a turn, Jambul reads the end of its transcript to see whether you stopped it. Turning the sessions off takes Jambul's hooks out again.

For Codex and Antigravity, Jambul's hooks relay session identifiers and status metadata over the same local socket. Codex's hooks live in `$CODEX_HOME/hooks.json` (`~/.codex/hooks.json` by default). Jambul reads status from the shared local Codex App Server when it is reachable, or reads turn markers from a session's local rollout when available. Antigravity's hooks live in `~/.gemini/config/hooks.json`. Jambul joins the `agy` status line to see when its confirmation dialog is open and preserves the user's status line output. Turning either client off removes Jambul's hooks and restores the status line it joined.

Live Activities sends only a random run ID, the display name, optional progress and the exit status over a local socket. The island never receives the command line, environment or output. The last result stays in memory until another command starts or Jambul quits. The latest 32 undismissed failures and disconnects stay in memory until dismissed or Jambul quits.

Jambul gets usage limits from the tools on your Mac.
- **Claude:** once you agree in Settings, Jambul adds itself to Claude Code's status line in `~/.claude/settings.json`, keeping a copy of the original. Your status line looks the same; it also hands its input to Jambul over a socket only your account can open. Turning Claude off puts your status line back exactly.
- **Antigravity:** automatic usage checks via `agy -p /usage` are currently paused; Antigravity coding sessions continue to use local hooks and the status line.
- **Codex** uses the CLI’s existing sign-in to fetch account limits without sending a prompt. Jambul also reads the limits Codex writes to its local session logs.

Jambul never reads a login token.

## Performance
Jambul aims for about 0% CPU while idle and less than 30 MB of memory. It reacts to system events instead of polling. The one exception is the Mac working hard: once it has warmed up, Jambul reads the CPU load once a minute until the load eases off and the Mac cools down. The System tab reads its numbers every two seconds, only while it's open. Anything that keeps moving on its own either moves in short steps on a beat, holding still in between, or uses Core Animation, and it pauses while nobody can see the island.

## Feedback & Support
[Report a bug or suggest a feature](https://github.com/Nyetokid/Jambul/issues/new/choose). See the [contribution guide](CONTRIBUTING.md), [roadmap](docs/ROADMAP.md) and [Code of Conduct](CODE_OF_CONDUCT.md).

To report a security problem, see [SECURITY.md](SECURITY.md); please don't open a public issue for it.

## License
Copyright © 2026 Debi Kurnia. Jambul remains free to use. The [new license](LICENSE) applies only to releases after 0.11.0.

The code in [0.11.0](https://github.com/Nyetokid/Jambul/tree/v0.11.0#license) is still GPL-3.0-only. The Jambul name, icons and Si Jambul are separate from that grant. Earlier releases keep the licenses that came with them, including MIT.

Jambul is an independently developed macOS utility. Third-party product names identify the tools referenced in Jambul and belong to their respective owners. Jambul is not affiliated with, endorsed by, or sponsored by Apple, Anthropic, Google, or OpenAI.
