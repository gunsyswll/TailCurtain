<img src="docs/icon.png" width="96" alt="TailCurtain icon: a cat peeking out from behind vertical blinds, its tail curling on the floor">

# TailCurtain

**Lock the desk, not the Mac. A black screen for the room, a normal screen for you.**

TailCurtain is a menu bar app for a Mac that has to stay logged in: an AI agent or a script clicks around on it all day, or you work on it from somewhere else. It turns the Mac's own screens black and blocks its keyboard and trackpad. The session behind them stays open, so automation keeps clicking and your remote-desktop view looks normal. At the desk, your fingerprint opens it again.

![Left, a MacBook at the desk; right, the same Mac in a remote view. The curtain turns the desk black while an AI agent keeps clicking in the remote view. A key press brings up a Touch ID prompt, and a fingerprint gives the desk back](docs/demo.gif)

*The desk goes black, the agent keeps working. Someone presses a key: they get a fingerprint prompt and nothing else.*

## Lock Screen or TailCurtain?

Lock Screen closes the whole session. Anything that clicks or types on the screen now faces the lock screen. And once you unlock the Mac from another device, the monitor on the desk shows everything you do. TailCurtain closes only the desk.

![Three cases, each at the desk and in the remote view. Lock Screen: the room sees nothing, but the agent is locked out. Lock Screen, then you connect: you and the agent can work, but the room sees everything. TailCurtain: the room sees nothing, and you and the agent can work](docs/compare.png)

| | Lock Screen | TailCurtain |
| --- | --- | --- |
| Background programs, downloads, servers | Keep running, as long as the Mac does not sleep | The same |
| Automation that clicks or types on the screen | **Stops working** | **Keeps working** |
| You work on the Mac remotely | After you unlock, the desk shows everything | **The desk stays black** |
| Someone at the desk | Needs your password or fingerprint | Needs your fingerprint or a 6-digit code |
| Someone who wants to break in | **Built to stop them** | Not built for that |
| If it crashes | Stays locked | The desktop comes back until it restarts |

**Use TailCurtain** when the Mac has to stay logged in and nobody nearby should see or touch it: an agent works on the screen around the clock, you control a Mac at home or in the office from far away, or the Mac is a server that also runs apps with windows.

**Use Lock Screen** when you walk away from your laptop, in a café or at work, or when nothing on the Mac needs the screen. It is safer, and TailCurtain does not replace it.

Some remote-desktop tools can blank the desk too, but only while you are connected. Apple's [High Performance screen sharing](https://support.apple.com/guide/remote-desktop/apdf8e09f5a9/mac) does when you sign in as the user who is logged in. TailCurtain is up all the time, connected or not. Tested with TailRemote and RustDesk.

## The cat in the menu bar

![The menu bar icon, enlarged. Curtain on: a cat asleep behind closed blinds. Paused: its tail wags beside the open blinds, then the cat walks out, looks around and goes back. Someone at the desk: a fingerprint](docs/cat.gif)

*The menu bar icon, enlarged. It tells you the state without opening the menu, and keeps still if you use Reduce Motion.*

## Set up in five steps

| Setup checks itself, in light mode | Settings, in dark mode |
| --- | --- |
| ![Set Up TailCurtain: five steps, four ticked off, the last one is a 15-second trial](docs/setup.png) | ![General settings: Touch ID, authenticator, prompt timeout, shortcuts, cover message, cat](docs/settings.png) |

The setup window ticks off each step live. The screen never goes black before you turn the curtain on there, and the last step is a 15-second trial that ends by itself.

*The windows, the fingerprint prompt and the cat are drawn by the app's own code. The desktops and their data are made up.*

## Features

- **Local screen black, remote view normal**: remote-desktop tools still see the real desktop.
- **Desk input blocked, remote and automation input passes**: also blocks system shortcuts at the desk, such as screenshots and Force Quit.
- **Touch ID at the desk**: press any key, touch the sensor. The desk is yours until it has been idle for 5 minutes, and nothing was locked.
- **Or a 6-digit code**: from Google Authenticator or a similar app, for when Touch ID does not work or there is none. Checked offline.
- **Or your password**: <kbd>⌃⌥⌘L</kbd> locks the Mac and pauses the curtain.
- **Pause from the menu**: 5 minutes to 2 hours, a time you choose, or until you resume. The menu also shows how many remote viewers are connected.
- **Desk alerts**: runs a command of yours when someone touches the desk, fails Touch ID or uses the shortcut.
- **Fails open**: if TailCurtain quits or crashes, macOS gives the display and the input back by itself. Without its permission it never blacks out.

> **This is a privacy convenience, not a security boundary.** It keeps a passer-by from watching or typing. It does not stop malicious software on the Mac (any local process can post input), and it does nothing against theft. Use FileVault for that.

## What it does not stop

TailCurtain was attacked on purpose while it was being built, and the holes that could be closed were. What is left:

- **Password fields.** While one has the focus, macOS hides keys from every input filter. TailCurtain notices a physical key within about 0.1 s and puts the cover up, which takes the keyboard, so the rest of the typing goes nowhere. The first key or two still reach the field, each time the cover has gone and someone starts typing again. A device that types very fast gets more in. Closing this fully needs a helper running as root.
- **Programs already running as you.** They can quit TailCurtain, which gives the display back.
- **Screens changing without warning.** macOS restores the normal colours when screens are added, removed or rearranged. For the lid and for DisplayPort/USB-C monitors TailCurtain gets a signal first and has black windows up in time. Without such a signal (virtual displays, some ports, Intel Macs) the desktop can flash for up to about 0.2 s.
- **Screens that ignore colour tables** (some USB display adapters may). The log and a desk alert say so if macOS reports it.
- **Someone who keeps touching the desk** can keep the cover up, and it takes the focus from GUI automation.
- **After an unlock** the desk works until it has been idle for `pause_idle` seconds.

## Install

<img src="docs/install.png" width="520" alt="The TailCurtain disk image: paw prints lead from the app to the Applications folder">

You need macOS 13 or later. Tested on macOS 27 with Apple silicon (M5 Max); the app is also built for Intel, but nobody has tried that yet.

1. Download **[TailCurtain.dmg](https://github.com/gunsyswll/TailCurtain/releases/latest/download/TailCurtain.dmg)**, open it, and drag TailCurtain to Applications.
2. Open TailCurtain from Applications. The app is not notarized by Apple, so the first time macOS says
   *"TailCurtain" Not Opened*. Click **Done**, then go to System Settings → Privacy & Security, scroll down and click **Open Anyway**. macOS asks this once per download. If you would rather not, build it from source (below). Apple only removes this step for members of its developer program (US$99 a year).
3. A **Set Up TailCurtain** window opens. It checks each step live and ticks it off:
   1. **Allow Accessibility** (required): opens the right page in System Settings; switch TailCurtain on.
   2. **Start at Login**: already done; warns if the background item is switched off in System Settings.
   3. **Unlock at the Desk**: warns if the Mac has no fingerprint yet, and offers an authenticator app instead. Without either, ⌃⌥⌘L and the password.
   4. **Check Your Way In**: is your remote-desktop app running, and is a device connected?
   5. **Try It for 15 Seconds**: the screen goes black and comes back by itself.

The screen never goes black before you press **Turn On the Curtain** there (or set `setup_done = on` in the config, for an unattended install). Open the window again any time from the menu: **Check Setup…**. It also opens by itself if the Accessibility grant goes missing.

**Update:** quit TailCurtain from its menu, drag the new version over the old one and open it. macOS treats it as a different app and ignores the old Accessibility grant, even though System Settings still shows it switched on: remove TailCurtain there with "−" and add it again. An authenticator has to be set up again too.

**Uninstall:** quit TailCurtain from its menu and drag it to the Trash. The login item it leaves behind does nothing without the app; to remove that too: `rm ~/Library/LaunchAgents/local.tailcurtain.plist`.

### Build from source

Needs the Xcode command line tools (`xcode-select --install`).

```sh
git clone https://github.com/gunsyswll/TailCurtain.git
cd TailCurtain
./install.sh
```

`install.sh` puts `TailCurtain.app` in `~/Applications`, signs it and starts it as a login item (LaunchAgent `local.tailcurtain`). It signs with `TC_SIGN_IDENTITY` if set, otherwise with the first code-signing certificate in your keychain (a free Apple Development certificate from Xcode works), otherwise ad hoc. With a certificate the Accessibility grant survives rebuilds; ad hoc it does not (see Update above). `./uninstall.sh` removes it, and the display comes back immediately.

`tools/make-dmg.sh` builds the disk image. With a Developer ID certificate and a notary profile it also notarizes it, and then macOS opens the app without the extra step.

## Using it

At the desk, press any key or touch the trackpad, then put your finger on Touch ID. While the prompt is up, a remote viewer sees the black cover too, and clicks from automation do not get through. It closes after 30 seconds, or with esc.

Quitting from the menu lasts until the next login; after a crash the app starts again. A ⚠ in the menu bar means the Accessibility permission is missing and nothing is blacked out.

## If something goes wrong

TailCurtain fails open: a crash or quit gives the display and input back (verified with `kill -9`). From another machine: `ssh` in and `launchctl bootout gui/$(id -u)/local.tailcurtain` (or `./uninstall.sh`). From the remote view: menu → Pause or Quit. At the desk without Touch ID or a code: <kbd>⌃⌥⌘L</kbd>, then your password. Without Accessibility permission it never blacks out.

## More

[TailCurtain in detail](docs/details.md): how it works, every option and environment variable, and what was measured on a real Mac.

## Support

TailCurtain is free. What helps is a [bug report](https://github.com/gunsyswll/TailCurtain/issues), or a note that it works on your Mac, above all from an Intel Mac.

## Credits

The gamma blackout and the event-source input filter are derived from [acamarata/curtain](https://github.com/acamarata/curtain) (MIT, © Aric Camarata), which does the same for Apple Screen Sharing sessions. See [NOTICE](NOTICE). TailCurtain adds the always-on server mode, the process-ID rule that lets automation through, and works with any remote tool.

## License

MIT. See [LICENSE](LICENSE).
