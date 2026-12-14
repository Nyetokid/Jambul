# Changelog

All notable changes to Jambul are listed here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and Jambul uses [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Changed
- Jambul remains free to use, but 0.11.0 was the last open source release.

## [0.11.0] - 2026-12-14
Si Jambul has a home on the island, and you can now follow terminal commands and check prayer times across Indonesia.

### Added
- Choose an Indonesian city or regency in Settings → Prayer for local prayer times, countdowns and optional fasting reminders.
- Follow terminal commands with `jambul run`, see progress and results in the island, and keep the display on until monitored commands finish.
- Hover over a running command beside the notch to open its controls without losing your last tab.
- Commands finishing together share a summary, and failures stay in the menu bar’s Command Issues list until dismissed.
- The CLI warns when a command is outside the 32-command limit and supports `--version` and `--help`.

### Changed
- The island stays black, with glass buttons, a glass highlight on the selected tab and a brief glint along the bottom as it opens.
- Home now shows Si Jambul on a fence, the date, battery charge and a shortcut to a waiting session or running command.
- The same illustrated Si Jambul now appears on Home and in peeks, follows the pointer on Home and closes its eyes when you stroke its crest.
- The island releases its landscape images when you leave a tab.
- The tab highlight fades across the camera instead of sliding behind it.
- The sleeping moon in Keep Awake turns into the sun when you turn it on.
- The sky above the mosque follows your city’s prayer schedule.
- A sailboat in Usage rises with the fullest limit on each subscription.
- A tower in Sessions lights up when a project needs your answer.
- System shows a volcano when the Mac runs hot, with meters for memory, CPU and disk use.
- A train crosses a bridge as a command reports progress, with a station for commands that don’t report a percentage.
- A hot air balloon descends over the mountains as the timer counts down, with a thin orange line showing the time left.
- Si Jambul comes with every peek now, with a move for each kind of news and three that take turns when a session finishes; each kind brings it at most once in ten minutes.
- Charging, on battery and fully charged peeks stay half a second longer, so the bird has time to come up.

### Fixed
- Long project names leave the session status visible, and the page controls stay in place on a short last page.
- Usage shows whole percentages accurately, leaves empty bars empty and keeps longer window labels on one line.
- Claude’s working ring no longer shifts the text beside it.
- A usage limit at 100% keeps its percent sign on the same line in the Usage tab.

## [0.10.0] - 2026-12-09
Si Jambul, a crested bird in 3D, comes to four peeks, and Jambul's code is now under the GPL.

### Added
- Si Jambul, a crested bird in 3D, peeks over the island when a timer ends, a coding session needs you, a usage limit is back, or a new version is out; you can turn it off in Settings.

### Changed
- Jambul's code is now licensed under the GNU GPL v3.0 instead of MIT.
- Memory warnings come only when your Mac runs out of memory, not each time it runs low; the System tab still shows it.

## [0.9.0] - 2026-12-08
Jambul tells you when a new version is out.

### Added
- Jambul checks jambul.web.id once a day for a new version and shows a peek and a menu item when one is out; the check sends no identifier, and `defaults write com.debikurnia.Jambul checksForUpdates -bool false` turns it off.

## [0.8.0] - 2026-12-07
Jambul keeps an eye on your Mac: a System tab, and warnings when it runs hot, works hard or runs low on memory.

### Added
- Peeks warn when your Mac runs hot, works hard for ten minutes, or runs low on memory, naming the app using the most.
- A System tab shows your Mac's temperature, memory, CPU load and free disk space, and which app uses the most CPU while it's busy.

### Changed
- A peek's second line now runs the peek's whole width, with the time or number moved up beside the title, so more of an agent's last words show.

### Fixed
- Jambul's memory no longer grows each time a usage or battery number rolls to a new value.
- A question from Claude Code shows a question mark beside the notch and in Sessions, not a raised hand.
- Keep Awake's off peek names the tool whose session finished, not always Claude Code.

## [0.7.0] - 2026-11-25
Jambul gets its own icon and its own symbols for AI tools, and stops checking Antigravity usage.

### Changed
- Jambul has its own icon in the menu bar and in Finder: a crested bird whose eye is the island.
- AI tools are marked with Jambul's own symbols instead of their logos: C for Claude, >_ for Codex and A for Antigravity.
- When a coding session needs you, its tool's symbol stays left of the notch and a raised hand replaces the time on the right.
- Paused automatic Antigravity usage checks via headless `agy -p`; Antigravity coding sessions remain available.
- The About window says Jambul isn't affiliated with Apple, Anthropic, Google or OpenAI.
- Release archives now include `LICENSE` and `THIRD_PARTY_NOTICES.md`.

### Fixed
- Codex no longer logs a warning each time Jambul disconnects from it after a turn.

## [0.6.2] - 2026-11-21
Antigravity sessions say Done, finished turns get a new peek, and Settings fits in two short tabs.

### Changed
- Settings opens as two short tabs, General and AI Tools, with each AI tool's usage limits and sessions side by side.
- A finished coding session's peek shows the tool's logo in a ring that closes into a check, with the project first.

### Fixed
- Antigravity sessions say Done when a turn finishes, instead of showing it as stopped.
- Jambul reads Codex session status straight from Codex's background service, instead of starting a Codex process every few seconds while a session works.

## [0.6.1] - 2026-11-20
Quieter AI usage beside the notch, and steadier Claude limits and session status.

### Changed
- High AI usage no longer stays beside the notch; Jambul still warns with peeks at 80%, 95%, 100% and reset.

### Fixed
- Claude usage limits no longer flicker down when one concurrent session finishes a long request with older numbers.
- Claude Code sessions no longer flicker out of "Needs you" while parallel subagents keep running tools.

## [0.6.0] - 2026-11-20
See which coding sessions are working, waiting for you or done.

### Added
- Follow local Codex and Antigravity sessions alongside Claude Code in one Sessions tab. A single indicator counts active sessions, and Keep Awake can wait for all of them.

## [0.5.1] - 2026-11-19
Jambul keeps Codex limits up to date between sessions.

### Fixed
- Codex usage refreshes from the account when Jambul starts, Home or Usage opens, or the Mac wakes.

## [0.5.0] - 2026-11-14
Keep Awake gets a pair of eyes, the timer a kitchen-timer dial, and the island's buttons a flat, smaller look.

### Changed
- Claude Code's Done and Stopped peeks show a check that draws itself and an exclamation mark instead of an eye.
- Keep Awake has a pair of eyes that open, blink and fall asleep, a face on its tab that turns it on or off, and how long it has been on beside the notch.
- Buttons in the island are smaller and flat, and only a tab's main action is filled with its color.
- The timer has a dial whose orange slice shrinks like a kitchen timer's, quick starts from 1 to 60 minutes that show their slice and end time before a click, and a bell that rings in its peek.

## [0.4.0] - 2026-11-14
A livelier island: the glyph beside the notch travels into the open island, activities take turns there, and Jambul now needs macOS 27.

### Added
- As the island opens, the glyph beside the notch travels to its place on the tab or on Home, and back as it closes.
- With more than two activities running, the ones that didn't fit beside the notch take turns on its left.

### Changed
- Jambul now needs macOS 27 or later.
- Tab symbols are easier to read and take color only while their activity is running, cards on Home dim while theirs is off, and the Usage tab's columns line up.
- Beside the notch, each side of the island is only as wide as what it shows, and the timer's and Keep Awake's tabs are larger.
- Numbers roll as they change, a working session's ring turns a step at a time, a failed turn's eye shakes its head, and the island opens with less bounce.

## [0.3.0] - 2026-11-13
Claude Code's sessions in the island, and tabs on both sides of the camera.

### Added
- Claude Code sessions: see which sessions work, need you or are done beside the notch and in their own tab, with a peek when one needs your permission or an answer, finishes or stops on an error, and keep the display awake until they finish.

### Changed
- The open island's tabs sit on both sides of the camera, and in full screen the day and time show right below it.

### Fixed
- The open island no longer has a shadow, which ended in a visible line a little below it.
- Antigravity's usage now shows up after login, when Jambul starts before the network is ready.

## [0.2.1] - 2026-11-13
Fixes for clicks around the island and for Claude's usage, and a new tab order.

### Changed
- The tabs go Home, Usage, Keep Awake and Timer, and Home's cards follow the same order, with the battery last.

### Fixed
- Clicks below and beside the island now reach the app underneath while something shows beside the notch, like a running timer.
- When Jambul starts with something already beside the notch, hovering or clicking the island there works right away.
- Claude's usage now follows when a limit is handed back before its window ends, instead of holding the old, higher number until the reset.

## [0.2.0] - 2026-11-02
Usage limits for your AI subscriptions, and Home.

### Added
- Usage limits: a tab with how much of your Claude, Antigravity and Codex limits you've used and when they reset, with each service's logo. Peeks warn at 80% and 95%, the island stays beside the notch from 95% until the limit resets, and a peek says when it's back. Each service can be turned on or off in Settings, and Codex starts off. Claude's numbers come through Claude Code's status line, which Jambul joins only after you agree and leaves exactly as it was when you turn Claude off.
- Home: the open island's first tab, where it opens as Jambul starts, with a card for the timer, Keep Awake, the battery and the usage limits. Click the timer, Keep Awake or usage card to open its tab. The tab buttons narrow a little so four fit beside the notch.

### Changed
- The island opens on the tab you looked at last, instead of on what's running or what you started last.

## [0.1.0] - 2026-11-01
The first public release.

### Added
- The island around the notch. Hover opens it, moving away closes it, and a click toggles it; it lifts under a resting pointer, with haptic taps on the trackpad and Reduce Motion support.
- Timer: 5, 15 or 25 minutes, with a ring and the time left beside the notch, +1 minute, pause and stop. When it ends there's a peek, a sound and a haptic tap. An end that falls while the Mac sleeps waits for a full wake, and the peek waits for an unlocked screen.
- Keep Awake: keeps the display on until turned off, with a blinking eye and a typing laptop beside the notch. It turns itself off at 20% battery, and stays on when Jambul is relaunched by a build.
- Battery peeks for plugging and unplugging the charger and a full battery, and low-battery warnings at 20% and 5% that wait until someone can see them.
- Several activities at once: the two most important share the compact island.
- The open island shows one feature per tab and opens on what's running, or on what was started last.
- Day and time beside the notch while a full-screen app hides the menu bar, written as the locale writes them and shortened where a 12-hour clock needs the room, and an option to hide the island in full screen.
- Settings: open at login, hover speed, haptic taps and the timer's sound.

[Unreleased]: https://github.com/Nyetokid/Jambul/blob/main/CHANGELOG.md#unreleased
[0.11.0]: https://github.com/Nyetokid/Jambul/compare/v0.10.0...v0.11.0
[0.10.0]: https://github.com/Nyetokid/Jambul/compare/v0.9.0...v0.10.0
[0.9.0]: https://github.com/Nyetokid/Jambul/compare/v0.8.0...v0.9.0
[0.8.0]: https://github.com/Nyetokid/Jambul/compare/v0.7.0...v0.8.0
[0.7.0]: https://github.com/Nyetokid/Jambul/compare/v0.6.2...v0.7.0
[0.6.2]: https://github.com/Nyetokid/Jambul/compare/v0.6.1...v0.6.2
[0.6.1]: https://github.com/Nyetokid/Jambul/compare/v0.6.0...v0.6.1
[0.6.0]: https://github.com/Nyetokid/Jambul/compare/v0.5.1...v0.6.0
[0.5.1]: https://github.com/Nyetokid/Jambul/compare/v0.5.0...v0.5.1
[0.5.0]: https://github.com/Nyetokid/Jambul/compare/v0.4.0...v0.5.0
[0.4.0]: https://github.com/Nyetokid/Jambul/compare/v0.3.0...v0.4.0
[0.3.0]: https://github.com/Nyetokid/Jambul/compare/v0.2.1...v0.3.0
[0.2.1]: https://github.com/Nyetokid/Jambul/compare/v0.2.0...v0.2.1
[0.2.0]: https://github.com/Nyetokid/Jambul/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/Nyetokid/Jambul/releases/tag/v0.1.0
