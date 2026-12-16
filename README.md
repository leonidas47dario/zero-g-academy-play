# Zero-G Academy

Learn Claude Code by playing. A space academy, a card game and a robot called Pip teach people who do not write software how to work with Claude Code.

**Play now, in your browser:** https://leonidas47dario.github.io/zero-g-academy-play/

No sign-in and nothing to install. The browser version is Practice Mode: every mission is simulated, true to Claude Code v2.1.332.

## Live Mode: the real Claude Code

In Live Mode each mission runs on the real Claude Code, in a terminal next to the arena, on your own computer. In the game, press **↓ Play live**, or:

| | Download | Or paste this |
|---|---|---|
| Mac (macOS 13+) | [zero-g-academy.zip](https://leonidas47dario.github.io/zero-g-academy-play/zero-g-academy.zip), then double-click `Start Zero-G Academy (Mac).command` | In Terminal: `curl -fsSL https://leonidas47dario.github.io/zero-g-academy-play/get.sh \| sh` |
| Windows 10 (1809+) or 11 | [zero-g-academy.zip](https://leonidas47dario.github.io/zero-g-academy-play/zero-g-academy.zip), Extract All, then double-click `Start Zero-G Academy (Windows).cmd` | In PowerShell: `irm https://leonidas47dario.github.io/zero-g-academy-play/get.ps1 \| iex` |

The launcher checks your computer, offers Anthropic's official Claude Code installer if Claude Code is missing (only with your yes), tells you about Git (optional), and opens the game. You sign in to Claude Code yourself. Claude Code needs a Pro, Max, Ultra, Team, Enterprise or Console account, and live missions use your plan.

The download updates itself: each time you start it, the launcher checks this site for a newer version and installs it first.

## Report a problem

The **⚑ Report** button in the game sends a picture of the screen and a short game log to the people who build it, after you see both and press Send.

## Tests

Every push runs [the download's tests](.github/workflows/test-kit.yml) on GitHub's Windows and Mac machines: the launcher installs the real Claude Code, the game's server starts, and a test drives the terminal, the practice folder and Claude Code's events the way the game does, with a stand-in model instead of a real account.

## Credits

- Pip the robot comes from [Claude Code Quest](https://github.com/wesammustafa/Claude-Code-Quest) by Wesam Abousaid, under the PolyForm Noncommercial License 1.0.0. Required Notice: Copyright (c) 2025-2026 Wesam Abousaid. See [third_party/pip](third_party/pip).
- The terminal is [xterm.js](https://xtermjs.org), MIT licence.
- Inspired by the idea of a zero-gravity battle school. No names, characters or art from any book or film.

This repository holds the built game. Claude Code is a product of Anthropic; this game is not made by Anthropic.
