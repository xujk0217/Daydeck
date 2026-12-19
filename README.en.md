<p align="center"><img src="Docs/images/icon.png" width="128" alt="Daydeck icon"></p>
<h1 align="center">Daydeck</h1>
<p align="center">A dashboard for the small screen next to your Mac.<br>Tasks, pomodoro, calendar, system status, music and video at a glance.</p>
<p align="center"><a href="README.md">繁體中文</a> · <b>English</b></p>

![Home page](Docs/images/en/home.png)

<sub>Screenshots use demo data. On macOS 26 the cards are real Liquid Glass. The interface follows your Mac's language: English or Traditional Chinese.</sub>

## What it does

- **Tasks** from a Notion database and Apple Reminders in one list, overdue first. Add, reschedule and change status in place.
- **Pomodoro** started from any task. The date and minutes are written back to that Notion page. The edge of the screen glows softly when time is up.
- **Pages** for home, focus, coding, today, controls and video, plus your own. Each keeps its own layout.
- **Layout like Control Center**: press and hold a card to move it, drag a corner to resize it. Every combination of cards remembers its arrangement.
- **Video** from a local file, or a live view of another app's window.
- **21 cards**, including calendar, seven-day forecast, system status, device batteries, media control, volume, world clocks, notes, a daily checklist, shortcut keys, timer, clipboard, camera mirror, and Codex and Claude Code usage and status.
- **Claude Code permission prompts**: read the full request on the dashboard, then allow or deny it.
- **A large clock when idle**, with weather, countdowns and the next event.

| Idle | Today |
|---|---|
| ![Idle](Docs/images/en/idle.png) | ![Today](Docs/images/en/today.png) |
| **Focus** | **Coding** |
| ![Focus](Docs/images/en/focus.png) | ![Coding](Docs/images/en/coding.png) |
| **Permission prompt** | **Layout** |
| ![Permission prompt](Docs/images/en/permission.png) | ![Layout](Docs/images/en/layout.png) |

## Install

Download `Daydeck-*.zip` from [Releases](https://github.com/xujk0217/Daydeck/releases/latest), unzip it, move `Daydeck.app` to Applications and open it. The download is notarized by Apple and needs an Apple silicon Mac with macOS 15 or later. Liquid Glass needs macOS 26, and the agent status card needs Node.js 18 or later.

With a second display smaller than 1280 × 800 attached, Daydeck opens there in full screen. It is designed around 960 × 540.

### Build from source

You need:

- macOS 15 or later (Liquid Glass needs macOS 26)
- Xcode with the macOS 26 SDK
- CMake (`brew install cmake`)
- Node.js 18 or later, only for the agent status card

```sh
git clone https://github.com/xujk0217/Daydeck.git
cd Daydeck
bash Tools/setup-signing.sh
DAYDECK_SIGN_IDENTITY="Daydeck Local Signing" bash build.sh dist/Daydeck.zip
mkdir -p ~/Applications && ditto -x -k dist/Daydeck.zip ~/Applications
open ~/Applications/Daydeck.app
```

`setup-signing.sh` creates a local signing certificate in your login keychain, so macOS treats every update as the same app and keeps its calendar and reminder permissions. It is optional: without it, leave out `DAYDECK_SIGN_IDENTITY=…`. macOS may ask for your login password the first time it signs.

**With Xcode:** open `Daydeck.xcodeproj` and press Run. The first build downloads the dependencies. If you have an Apple developer account, copy `Config/Local.example.xcconfig` to `Config/Local.xcconfig` and enter your Team ID to sign with your own certificate. Git ignores that file.

## Set up Notion

The database needs a date property and a status (or select) property.

1. Create an internal [Notion connection](https://www.notion.so/my-integrations) that can read, update and insert content, and copy its token.
2. Open your task database, add the connection under **⋯ → Connections**, and copy the database link.
3. Paste both into **gear → Notion connection**. Properties are matched automatically and can be changed.

## Privacy

No account, server or analytics. The Notion token is kept in the macOS keychain and sent only to Notion. Calendars, reminders, notes and layouts stay on your Mac. The usage card reads only numbers Codex and Claude Code store locally and uses no sign-in. Daydeck contacts Notion, Apple Maps (place lookup), Apple Weather, Taiwan's Central Weather Administration and Open-Meteo, and only for features you set up. It also asks GitHub once a day for the latest version, sending no personal data. Turn that off under Check for Updates… in the gear menu. An update is installed only when you click, and only if Apple notarized it and the same developer signed it as the app you are running. Copies built from source get a download link instead.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). Translations are welcome: copy `Resources/en.lproj` and translate the right-hand side.

## License

[MIT](LICENSE). Third-party projects and data sources are listed in [THIRD_PARTY.md](THIRD_PARTY.md). Pages, templates and some card ideas come from [PhoneBox](https://github.com/ersinkoc/phonebox). Daydeck is not affiliated with Notion, Apple, Anthropic or OpenAI.
