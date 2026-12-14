# Roadmap

Where Jambul is and where it's heading. Plans change as we learn; open an issue if there's something you'd like to see.

## Principles
- **Native and light.** Swift, AppKit for windows, SwiftUI for drawing. Anything that keeps moving on its own does so in short steps on a beat, or with Core Animation. Idle CPU ≈ 0%, memory under 30 MB, no polling.
- **Apple-like.** Black and minimal; Jambul's character comes through small interactions.
- **Calm interaction.** Hover opens, moving away closes, a click toggles. No swipe gestures.
- **macOS 27 and later**, so Jambul can use the system's current components.

### Motion
1. Nothing pops in: every change uses a spring that can be interrupted.
2. Opening, the shape grows first and the content follows. Closing, the content goes first and then the shape shrinks.
3. The top corners curve inward into the bezel, and the bottom corners are rounded.
4. A short hover delay (60 ms by default) keeps the island from opening by accident: past ~100 ms a wait reads as lag. Haptic taps on the trackpad as the pointer reaches the notch.
5. Reduce Motion is respected.

## Done
- **The island:** a living island around the notch, which opens on hover and click, with haptics and Reduce Motion support. It works next to full-screen apps without covering them, and on screens without a notch.
- **Timer:** 1 to 60 minutes from round quick starts, with a hot air balloon that descends as time runs out. A small dial and the time left sit beside the notch. It can get +1 minute, be paused or be cancelled. When it ends there's a peek, a sound and haptic taps, even if the screen was locked or the Mac asleep.
- **Battery:** peeks when the charger is plugged in or out and when the battery is full, plus low-battery warnings at 20% and 5% that wait until someone can see them.
- **Keep Awake:** keeps the display on until it's turned off, for long downloads, builds or agents. A pair of eyes opens, blinks and falls asleep with it, and how long it has been on shows beside the notch. It turns itself off at 20% battery, or at 5% if it was turned on below that.
- **Live Activities:** terminal commands beside the notch, with elapsed time and Keep Awake until the last command finishes. Hover over a command to see a train cross a bridge as the script reports progress. The controls disappear when you leave, without taking a tab.
- **Several activities at once:** the most important keeps the right of the compact island, and the others take turns on its left.
- **Tabs:** the open island shows one feature per tab, split between the two sides of the camera, with one color per feature. In full screen the day and time show below the camera.
- **Home:** a greeting from Si Jambul, a landscape that changes through the day, battery charge and a shortcut to a waiting session or running command. The island opens here first, then on the tab you looked at last.
- **System:** a tab with the Mac's temperature, memory, CPU load and free disk space, read only while it's open, and peeks when the Mac runs hot, works hard for ten minutes, or runs out of memory, naming the app using the most. Heat and memory come from macOS's own thermal state and memory pressure.
- **Usage limits:** Claude and Codex limits in a tab, with peeks at 80% and 95%, when a limit runs out and when it's back. Jambul gets the numbers from Claude Code's status line and the Codex CLI. Automatic Antigravity usage checks are paused.
- **Coding sessions.** Claude Code, Codex CLI and Antigravity CLI share a Sessions tab and an indicator beside the notch. Peeks show confirmed requests and turn results, and Keep Awake can stay on until the monitored sessions finish.
- **Illustrated tabs:** a sailboat rises with usage, a radio tower signals when a session needs you, and a mountain turns into a volcano when the Mac runs hot.
- **Motion:** as the island opens, the glyph beside the notch travels to its place in it, and back as it closes. Numbers roll as they change.
- **Si Jambul:** the illustrated bird follows the pointer on Home and peeks over the island with a move for each kind of news. Three moves take turns when a session finishes. Each kind brings the bird at most once in ten minutes, and not with Reduce Motion.
- **Its own look:** an icon of a crested bird whose eye is the island, in the menu bar and in Finder, and symbols of Jambul's own for the AI tools instead of their logos: C for Claude, `>_` for Codex and A for Antigravity.
- **Version check:** once a day Jambul asks jambul.web.id whether a newer version is out, and shows it in a peek and in its menu. The site counts the checks by country to know how many Macs use Jambul, without addresses or identifiers; one command turns the check off.
- **Open source:** a public repository with documentation and contribution guides. Every pull request is built, unit-tested and scanned for secrets and personal data. A workflow builds each release and publishes it on GitHub, starting with 0.1.0, and jambul.web.id offers it a few minutes later.
- **Prayer times and imsakiyah:** optional countdowns and reminders for an Indonesian city or regency, with monthly schedules from [EQuran.id](https://equran.id/apidev/shalat) saved for offline use.

## Next
- Calendar, AirPods and Bluetooth devices, and a file shelf with AirDrop.

## Later
- A replacement for the volume and brightness HUD, the most involved feature.
- Signed and notarized releases with automatic updates (Sparkle), once there are enough users to justify the Apple Developer Program.
- Ideas without a schedule: Indonesian localization, themes, plugins.
- On hold: Now Playing.

## Research notes
- **Now Playing:** since macOS 15.4, MediaRemote is closed to regular apps. The way in is [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) (BSD-3), which goes through `/usr/bin/perl` and runs a new perl process for each command; one command took 24–36 ms in a test, so play/pause wouldn't feel slow. Apple may close this gap; the fallback is AppleScript to Music, which needs the Automation permission and stable signing.
- **Music visualizer:** Core Animation alone isn't cheap enough. A continuous Core Animation animation raised WindowServer's CPU by about 16 points, so a visualizer that moves through every song would cost battery. Options: a still icon, moving only while the island is open, or a low frame rate measured first.
- **Signing before permission features:** permissions like Calendar (EventKit), Bluetooth and Accessibility are tied to the app's signature. Ad-hoc builds change signature on every build, so the permission would be asked for again and again; set up "Apple Development" signing first.
- **Shelf:** the notch's hot zone can become a drag-and-drop target while idle. [NotchDrop](https://github.com/Lakr233/NotchDrop) (MIT) is a useful reference.
- **Volume and brightness HUD:** needs the Accessibility permission to catch the media keys, so stable signing as well.
