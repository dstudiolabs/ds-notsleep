# DS NotSleep

One button, and your MacBook keeps working with the lid closed: downloading, rendering, holding a call or a server. The screen turns off. Free.

[![Latest release](https://img.shields.io/github/v/release/dstudiolabs/ds-notsleep?label=download&color=C6F43F&labelColor=0E0F12)](https://github.com/dstudiolabs/ds-notsleep/releases)
[![macOS 14.0+](https://img.shields.io/badge/macOS-14.0%2B-0E0F12)](https://dstudio.com.ua/soft/ds-notsleep/)
[![License: MIT](https://img.shields.io/badge/license-MIT-0E0F12)](LICENSE)

<p align="center">
  <img src="docs/en-12-panel-on.png" width="300" alt="DS NotSleep — panel on">
  <img src="docs/en-05-settings-general.png" width="300" alt="DS NotSleep — settings general">
  <img src="docs/en-01-onboarding-welcome.png" width="300" alt="DS NotSleep — onboarding welcome">
</p>

One button in the menu bar, and your MacBook won’t sleep even with the lid closed. Downloads finish, renders complete, servers stay online. And the screen turns off, so it doesn’t heat up or glow in your bag.

## Features

- **Truly lid-closed** — Not just “keep the screen on”, but sleep disabled at the system level — like a server.
- **Screen turns off itself** — Close the lid, and the built-in display shuts off so it doesn’t heat up or waste battery.
- **With an external monitor** — If a monitor is connected, the app leaves it alone: work like on a desktop.
- **Battery at a glance** — The menu shows when it was turned on, how long it’s been and how much battery is left.
- **Password — once** — The app allows itself just two precise commands: turn sleep blocking on and off. Nothing else.
- **Always accurate** — Reads the state from the system every time instead of remembering “I think it was on”.

17 interface languages (follows the system, switchable in Settings), light and dark theme, built-in update check.
Everything runs on your Mac — no accounts, no servers of ours.

## Install

**Download:** [DS-NotSleep.dmg](https://github.com/dstudiolabs/ds-notsleep/releases/latest/download/DS-NotSleep.dmg) (or [DS-NotSleep.zip](https://github.com/dstudiolabs/ds-notsleep/releases/latest/download/DS-NotSleep.zip)) from the [latest release](https://github.com/dstudiolabs/ds-notsleep/releases) or from
[dstudio.com.ua/soft/ds-notsleep](https://dstudio.com.ua/soft/ds-notsleep/). Open the .dmg and drag **DS NotSleep** to Applications.
The app is signed with a Developer ID and notarized by Apple.

**Homebrew:**

```sh
brew tap dstudiolabs/tap
brew trust dstudiolabs/tap   # Homebrew 5 asks to trust third-party taps once
brew install --cask ds-notsleep
```

Requires macOS 14.0 or later, Apple Silicon or Intel.

## Build from source

Needs Xcode Command Line Tools (`xcode-select --install`) and Python 3 — no Xcode project, no SwiftPM.

```sh
git clone https://github.com/dstudiolabs/ds-notsleep.git
cd ds-notsleep
bin/build.sh no-sleep               # → build/no-sleep/DS NotSleep.app
bin/build.sh no-sleep --universal   # arm64 + x86_64
```

Without a signing certificate the app is signed ad-hoc (`SIGN_ID=-`); set `SIGN_ID="Developer ID Application: …"` to use yours.

Layout: `no-sleep/` — the app (`app.conf`, `Sources/`, `i18n/`), `DStudioKit/` — the shared base of DStudio apps
(theme, onboarding, settings, permissions, components, updates), `tools/strings.py` — builds the localizations and stops
the build if a string is missing in any language.

## License

[MIT](LICENSE) © 2026 DStudio. Made in [DStudio](https://dstudio.com.ua) — more free apps: <https://dstudio.com.ua/soft>.

## Українською

**DS NotSleep** — Одна кнопка — і MacBook працює із закритою кришкою: завантажує, рендерить, тримає дзвінок або сервер. Екран при цьому гасне. Безкоштовно.

- Завантажити: [DS-NotSleep.dmg](https://github.com/dstudiolabs/ds-notsleep/releases/latest/download/DS-NotSleep.dmg) (або [.zip](https://github.com/dstudiolabs/ds-notsleep/releases/latest/download/DS-NotSleep.zip)), macOS 14.0+, Apple Silicon і Intel.
- Через Homebrew: `brew tap dstudiolabs/tap && brew trust dstudiolabs/tap && brew install --cask ds-notsleep`
- Сторінка програми: <https://dstudio.com.ua/soft/ds-notsleep/>

Безкоштовно, відкритий код (MIT). Працює на вашому Mac, без наших серверів.
