<p align="center"><img src="docs/images/hero.jpg" alt="Pulse: your Mac and Claude, at a glance" width="100%"></p>

# Pulse

Pulse is a small menu bar app for macOS. It shows how hard your Mac is working, how much of your Claude plan you have left, and holds the handful of switches you reach for every day: keep awake, a per-app volume mixer, movie mode and more.

It replaces a few separate utilities with one item in the menu bar, and one cactus.

## The menu bar item

<img src="docs/images/menubar.jpg" alt="The Pulse menu bar item, explained" width="100%">

No numbers, so it stays small:

- **The rounded square** drains clockwise from the top as you use your **weekly** Claude limit.
- **The cactus** empties through each **5-hour session**.
- **The tubes** fill with **CPU, GPU and memory** load, each in its own color.

Hover the item to see every exact value. Each part can be hidden in Settings.

## The panel

<img src="docs/images/tabs.jpg" alt="The Mac tab and the Claude tab" width="100%">

Click the item to open the panel.

**Mac tab**
- CPU, GPU and memory with a one-minute trend, network speed and free disk space
- **Keep Awake**: the screen won't sleep or lock, optionally even with the lid closed
- **Movie Mode**: hides the Dock and menu bar everywhere and keeps the screen on
- **Mouse Scroll**: reverses scrolling for a wheel mouse while leaving the trackpad alone
- **Clean**: locks the keyboard and trackpad so you can wipe them (hold both ⌘ keys to unlock)
- Battery health, cycle count, temperature, power draw and time left
- A volume slider for each app that's playing sound

**Settings** also has *Keep brightness steady*, which stops macOS from dimming the screen on battery.

**Claude tab**
- Session and weekly limits, with a tick showing where an even pace would put you
- A warning when you're on track to run out before the reset
- Estimated cost today and over 30 days, a daily chart and a per-model breakdown

## Install

Pulse is built from source. You need macOS 14.2 or later and Xcode 16 or later (for Swift 6).

```sh
git clone https://github.com/AbdullahAlabbas/pulse.git
cd pulse
./build.sh --install
```

This builds `Pulse.app`, copies it to `/Applications` and opens it. Pulse adds itself to your login items the first time it runs; turn that off in Settings.

`build.sh` signs the app ad hoc unless you give it a certificate. With ad hoc signing, macOS treats every rebuild as a new app and asks for permissions again. To keep them, create a `.signing` file (it's ignored by git):

```sh
PULSE_SIGN_IDENTITY="Apple Development: Your Name (TEAMID)"
```

Use any identity from `security find-identity -v -p codesigning`.

## Permissions

Pulse asks for each permission only when you first use the feature that needs it.

| Feature | Permission | Why |
|---|---|---|
| Claude limits | Keychain access to *Claude Code-credentials* | Reads the login Claude Code already saved, through `/usr/bin/security`, which usually needs no prompt. If macOS does ask, choose **Always Allow**. |
| Per-app volume | Screen & System Audio Recording | Each app's audio is captured, adjusted and played back. Nothing is recorded or saved. |
| Mouse Scroll, Clean | Accessibility | Needed to change or block input events. |
| Movie Mode | Automation → System Events | Turns Dock and menu bar hiding on and off. |
| Keep Awake with the lid closed | Administrator password | Runs `pmset disablesleep`, and turns it back off afterwards. |
| Keep brightness steady | Administrator password | Runs `pmset -b lessbright 0` (or `1` to undo). |

macOS can't remember the administrator password, so these two ask every time. To stop that, turn on **Settings → Administrator password → Don't ask each time**. Pulse asks once and adds `/etc/sudoers.d/pulse`, a sudo rule that lets your account run only those four `pmset` commands without a password. Turning the setting off removes the rule.

## How the Claude numbers work

- **Limits** come from Anthropic's usage endpoint, the same one Claude Code's `/usage` command reads, using your existing Claude Code login. Pulse only reads that login. It never refreshes or rewrites it, so it can't sign Claude Code out.
- **Cost** is an estimate. Pulse adds up the token counts in Claude Code's logs on your Mac (`~/.claude/projects`) and prices them at Anthropic's public API rates, including cache reads, cache writes and fast mode. A subscription isn't billed this way; the number shows what the same usage would cost on the API.
- Nothing leaves your Mac except the request to Anthropic for your limits.

Pulse isn't affiliated with Anthropic.

## Development

```
Sources/Pulse/
  App/        app delegate, shared state, menu bar drawing, demo data
  Panel/      the panel's two tabs and the Settings window
  Claude/     usage API, login, and cost from local logs
  Controls/   keep awake, movie mode, mouse scroll, cleaning mode
  Audio/      the per-app volume mixer (Core Audio process taps)
  System/     CPU, GPU, memory, network, disk and battery readings
  UI/         shared components and formatting
```

Useful commands:

```sh
./build.sh                         # build into build/Pulse.app
build/Pulse.app/Contents/MacOS/Pulse --check-claude
                                   # can Pulse read your Claude Code login? (prints no secrets)
build/Pulse.app/Contents/MacOS/Pulse --render-panel out.png dark mac --demo
build/Pulse.app/Contents/MacOS/Pulse --render-menubar out.png dark --demo
docs/art/render.sh                 # rebuild the images in docs/images
```

`--demo` swaps in example values, so screenshots never show your real usage.

## Credits

- The cactus comes from the free library at [ipaslogo.com](https://ipaslogo.com), made with the [IP as Logo](https://github.com/s1dashu/ip-as-logo-skill) skill.
- Reading Claude limits through the OAuth usage endpoint follows the approach of [CodexBar](https://github.com/steipete/CodexBar).

## License

[MIT](LICENSE)
