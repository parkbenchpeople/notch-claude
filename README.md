# Notch buddy for Claude Code

A little Claude guy in your MacBook notch that shows what Claude Code is doing.

Notch Claude is a fork of [Touchbar Claude](https://github.com/nokzon/touchbar-claude) by Janelle Tan. Same mascot, same animations, same Claude Code hooks. It just lives in the notch now, since most Macs no longer have a Touch Bar.


<img width="640" height="360" alt="Notch Claude (minimal)" src="https://github.com/user-attachments/assets/a6bd91e1-e04a-45ee-9694-1971f6166953" />

<br>

## What it shows

The mascot sits to the left of the notch. The right side tells you what's going on in a word or two.

| State | Left of the notch | Right of the notch | What happens |
|---|---|---|---|
| **Ready** | Mascot breathing and blinking | Grey dot | Nothing, it stays quiet |
| **Building** | Mascot hammering | Activity icon and time, e.g. `✎ 2m` | Nothing, you can keep working |
| **Needs you** | Mascot waving | Pulsing dot and "You" | Pops open for 4 seconds |
| **Done** | Happy stomp, then a flag | `✓` and how long it took | Pops open for 3 seconds |
| **Error** | Shakes, slumps, crossed-out eyes, red `!` | `⚠ Error` | Pops open and says what went wrong |
| **Out of tokens** | Asleep, with Z's drifting up | Countdown to your limit reset | Pops open with the reset time |

A few extras on top:

- **Task progress.** When Claude works from a task or to-do list, the right side shows `3/7` instead of the time.
- **Helpers.** Every subagent Claude starts gets its own small mascot in its own colour, hammering next to Claude (up to five; more show as `+2`).
- **Sweat.** The mascot sweats when the context window is over 85% full or your 5-hour usage is over 90%.
- **Tool errors.** A red `!` pops up while Claude keeps working after a failed command.
- **Several sessions** show a count like `×2`.

By default the notch view only appears while a Claude Code session is open, and disappears when you close it.

<br>

## Allow or Deny from the notch

When Claude asks permission, the notch opens with the question, the exact command or file, and three buttons: **Deny**, **Answer in Terminal** and **Allow**. Allow only becomes clickable after a moment, so a click meant for something else can't approve anything.

Claude waits for your answer in the notch for one minute by default (you can change this in Settings). If you don't answer, or click **Answer in Terminal**, Claude asks in the terminal as usual. If Notch Claude isn't running, Claude doesn't wait at all.

<br>

## Hover, click and swipe

- **Hover** over the notch for a moment to open it. It shows the model, context used, your 5-hour and weekly usage, the project and branch, and a list of your other sessions.
- **Click** the mascot, the session name or a session in the list to jump back to that Claude session.
- **Swipe down** with two fingers on the notch to open it, **swipe up** to close it.

What you see in the details depends on where you use Claude Code:

| Detail | Claude app | Terminal |
|---|:---:|:---:|
| Model and effort | ✓ | ✓ |
| Context used | ✓ | ✓ |
| Context limit | – | ✓ |
| 5-hour and weekly usage (rings) | – | ✓ |
| Project and branch | ✓ | ✓ |

Usage limits come from Claude Code's status line, which only runs in Terminal and only for Claude subscriptions. They're hidden when they might be out of date (more than 5 minutes after Claude's latest reply). If you already use your own status line, the installer leaves it alone and the usage figures won't show.

<br>

## Settings

Click the **gear** in the open notch, or the mascot in the menu bar and choose **Settings…** (⌘,). Every extra can be switched on or off there: when the notch shows, Allow/Deny and how long Claude waits, the error and out-of-tokens states, sweating, helpers, task progress, usage rings, hover delay, swipes and haptics.

**Preview animation** in the menu bar menu lets you try every state without running Claude, including Sweating.

You can hide the menu bar icon in Settings. To get back to Settings, use the gear in the open notch, or open Notch Claude again from Applications or Spotlight while it's running.

<br>

## Requirements

- macOS 14 Sonoma or later
- A MacBook with a notch. On other Macs it still works: it pops up as a small floating panel at the top of the screen instead.
- Swift 6 or later to build it: the Xcode Command Line Tools are enough (`xcode-select --install`). Check with `swift --version`.

<br>

## Install

```bash
git clone https://github.com/parkbenchpeople/notch-claude
cd notch-claude
./install.sh
```

The installer builds the app, sets up the Claude Code hooks in `~/.claude/settings.json` (a backup is saved next to it) and starts it. To start it automatically every time you log in, run `./install.sh --login` instead.

- **Start it:** `open "build/Notch Claude.app"`
- **After changing the code:** `./build.sh`, then quit from the menu bar icon and open it again
- **Update:** `git pull`, then `./install.sh` again. Restart open Claude Code sessions so they pick up new hooks.

Already using Touchbar Claude? That's fine. Both apps use the same hooks, so they can run side by side.

<br>

## Uninstall

```bash
./install.sh --uninstall
```

This removes the hooks too, unless Touchbar Claude is still running.

<br>

## How it works

```
Claude Code ──hooks──────▶ ~/.claude/claudebar/sessions/<id>   one line per session: state, times, tool
            ──events─────▶ ~/.claude/claudebar/events/*.json      errors, subagents, tasks, compaction
            ──permission─▶ ~/.claude/claudebar/permissions/*.json questions waiting for Allow / Deny
            ──statusline─▶ ~/.claude/claudebar/status/<id>.json  model, context, usage limits, session name
                                    │
                         Notch Claude (menu bar app)
                         ├─ SessionStore     watches the folder, works out the mood
                         ├─ MoodEngine       titles, labels, icons, colours
                         ├─ NotchController  hidden / compact / expanded, hover, swipe, peeks
                         └─ MascotView       the original pixel renderer, drawn in the notch
```

```
Sources/NotchClaude/
├── App/        NotchClaudeApp.swift (entry point), MenuBar.swift
├── Data/       SessionStore.swift, Events.swift, SessionDetails.swift (transcript + usage reading)
├── Logic/      MoodEngine.swift
├── Mascot/     Mascot.swift (the original renderer), MascotView.swift
├── Notch/      NotchController.swift, CompactViews.swift, ExpandedView.swift, Interaction.swift
└── Settings/   Preferences.swift, SettingsView.swift
Vendor/DynamicNotchKit/   bundled notch window library (MIT)
hooks/          claudebar-hook.sh, claudebar-statusline.sh (unchanged from Touchbar Claude)
                notchclaude-event.sh, notchclaude-permission.sh (Notch Claude extras)
```

The notch window comes from [DynamicNotchKit](https://github.com/MrKai77/DynamicNotchKit). A copy of version 1.1.0 is bundled in `Vendor/DynamicNotchKit`, with its two SwiftUI macros written out by hand so it builds without the full Xcode app. The interaction tuning (a 0.3 s hover delay, a guard against false hover exits when the notch grows, the spring settings, the swipe distance and haptics throttling) was learned from reading how [Atoll](https://github.com/Ebullioscopic/Atoll) does it. No Atoll code is used.

<br>

## Credits

- **[Touchbar Claude](https://github.com/nokzon/touchbar-claude)** by [Janelle Tan](https://github.com/nokzon): the mascot, its animations, the hooks and the session logic. MIT licence.
- **[DynamicNotchKit](https://github.com/MrKai77/DynamicNotchKit)** by Kai Azim: the notch window. MIT licence, bundled with two small build changes.
- **[Atoll](https://github.com/Ebullioscopic/Atoll)**: inspiration for how the notch should feel.

<br>

## License

Notch Claude is made by [Parkbench People](https://github.com/parkbenchpeople), based on Touchbar Claude by [Janelle Tan](https://github.com/nokzon). Released under the [MIT License](LICENSE).

If you share or build on this, please keep both copyright notices and link back to this project and to [Touchbar Claude](https://github.com/nokzon/touchbar-claude).
