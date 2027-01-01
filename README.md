<img src="docs/icon.png" width="96" alt="TailCurtain icon: a cat peeking out from behind vertical blinds, its tail curling on the floor">

# TailCurtain

**Lock the desk, not the Mac. A black screen for the room, a normal screen for you.**

TailCurtain is a free menu bar app for a Mac that has to stay logged in while you are not in front of it. It closes the desk: the Mac's own screens turn black, and its keyboard and trackpad are blocked, so nobody in the room can watch or type. Behind the curtain everything goes on. Your AI agent or script keeps clicking, and when you connect from another device you see the normal desktop. Back at the Mac, your fingerprint opens it again.

Some remote-desktop tools have a *curtain mode*, *privacy mode* or *black screen*, but only while you are connected. TailCurtain is there all the time.

**Works with [TailRemote](https://tailremote.com) and [RustDesk](https://rustdesk.com).** Connect from another device and carry on: you see and control the real desktop while the screen at the desk stays black. Both are tested. Other remote-desktop tools should work the same way, but nobody has tried them yet.

![Left, a MacBook at the desk; right, the same Mac in a remote view. The curtain turns the desk black while an AI agent keeps clicking in the remote view. Any key or a touch on the trackpad brings up a Touch ID prompt, and a fingerprint gives the desk back](docs/demo.gif)

*The desk goes black, the agent keeps working. Whatever someone at the desk presses or touches, all they get is a fingerprint prompt.*

## How to use it

1. **Install it on the Mac you leave running.** [Download and steps](#install). A setup window takes you to the one permission it needs, then lets you try the black screen for 15 seconds.
2. **Click Turn On the Curtain** in that window. The screen goes black. You do this once: after a restart the curtain comes back by itself as soon as the Mac is logged in.
3. **Work from somewhere else.** Connect with TailRemote or RustDesk as usual. There is nothing to switch on: you see the normal desktop, the room sees black. Agents and scripts on the Mac just carry on.
4. **Back at the Mac, press any key and touch the Touch ID sensor.** No Touch ID? Type the 6-digit code from an authenticator app, if you set one up, or press <kbd>⌃⌥⌘L</kbd> and enter your password.
5. **Leave again.** The curtain closes by itself once nobody has used the desk for 5 minutes. To close it at once, click the blinds in the menu bar and choose **Resume Curtain**. To keep it open longer, choose **Pause For** there.

## Lock Screen or TailCurtain?

Lock Screen closes the screen for everyone, you and your automation included. Background programs carry on, but anything that clicks or types now faces the lock screen. (Codex has a [locked use](https://developers.openai.com/codex/app/computer-use) setting for that, for its own tasks only.) And once you unlock the Mac from another device, the monitor on the desk shows everything you do. TailCurtain closes only the desk.

![Three cases, each at the desk and in the remote view. Lock Screen: the room sees nothing, but the agent is locked out. Lock Screen, then you connect: you and the agent can work, but the room sees everything. TailCurtain: the room sees nothing, and you and the agent can work](docs/compare.png)

| | Lock Screen | TailCurtain |
| --- | --- | --- |
| Background programs, downloads, servers | Keep running, as long as the Mac does not sleep | Keep running: the Mac does not go to sleep by itself |
| Automation that clicks or types on the screen | **Stops working** | **Keeps working** |
| You work on the Mac remotely | After you unlock, the desk shows everything | **The desk stays black** |
| Someone at the desk | Needs your password or fingerprint | Needs your fingerprint, a 6-digit code or your password |
| Someone who wants to break in | **Built to stop them** | Not built for that |
| If it crashes | Stays locked | The desktop shows until TailCurtain has started again |

**Use TailCurtain** when the Mac has to stay logged in and nobody nearby should see or touch it: an agent works on the screen around the clock, you control a Mac at home or in the office from far away, or the Mac is a server that also runs apps with windows.

**Use Lock Screen** when you walk away from your laptop, in a café or at work, or when nothing on the Mac needs the screen. It is safer, and TailCurtain does not replace it.

Some remote-desktop tools can blank the desk too, but only while you are connected: RustDesk has a privacy mode for the Mac, and Apple's [High Performance screen sharing](https://support.apple.com/guide/remote-desktop/apdf8e09f5a9/mac) does it when you sign in as the user who is logged in. TailCurtain is up all the time, connected or not.

## Install

<img src="docs/install.png" width="520" alt="The TailCurtain disk image: paw prints lead from the app to the Applications folder">

You need macOS 13 or later. Tested on macOS 27 with two Apple silicon Macs (M5 Max and a MacBook Air M3); the app is also built for Intel, but nobody has tried that yet.

1. Download **[TailCurtain.dmg](https://github.com/gunsyswll/TailCurtain/releases/latest/download/TailCurtain.dmg)**, open it, and drag TailCurtain to Applications.
2. Open TailCurtain from Applications. The app is not notarized by Apple, so the first time macOS says
   *"TailCurtain" Not Opened*. Click **Done**, then go to System Settings → Privacy & Security, scroll down and click **Open Anyway**. macOS asks this once per download. If you would rather not, [build it from source](#build-from-source). Apple only removes this step for members of its developer program (US$99 a year).
3. A **Set Up TailCurtain** window opens. It checks each step live and ticks it off:
   1. **Allow the permission** (required). Click **Open System Settings**: TailCurtain is already in the list, switch it on and confirm. That is all; the setup window comes back by itself. macOS 26 and older call this *Accessibility* and show a question of their own first, macOS 27.0 to 27.2 call it *Device Control and Data Access*.
      From macOS 27.3 it is *System & App Protection Override*, and Apple made it longer: click **+** under the list, choose TailCurtain, then **Override System Protections** (not single apps, because the curtain has to block the keyboard for all of them), and confirm the warnings. TailCurtain has not been tried on 27.3 yet.
   2. **Start at Login**: already done; warns if the background item is switched off in System Settings.
   3. **Unlock at the Desk**: warns if the Mac has no fingerprint yet, and offers an authenticator app instead. Without either, ⌃⌥⌘L and the password.
   4. **Check Your Way In**: is your remote-desktop app running, and is a device connected?
   5. **Try It for 15 Seconds**: the screen goes black and comes back by itself.

Apart from the trial, the screen stays on until you press **Turn On the Curtain** there (or set `setup_done = on` in the config, for an unattended install). Open the window again any time with **Check Setup…** in Settings → General. It also opens by itself if the Accessibility permission goes missing.

### The setup window

<table>
<tr><th width="50%">Setup, in light mode</th><th width="50%">Settings, in dark mode</th></tr>
<tr><td width="50%"><img src="docs/setup.png" alt="Set Up TailCurtain: five steps, four ticked off, the last one is a 15-second trial"></td><td width="50%"><img src="docs/settings.png" alt="General settings: Touch ID, authenticator, prompt timeout, shortcuts, cover message, menu bar, Check Setup; the tabs are General, Alerts, Remote, Updates, About"></td></tr>
</table>

The setup window checks each step and ticks it off. The last one is a trial: the screen goes black for 15 seconds and comes back by itself. Apart from that, the screen stays on until you turn the curtain on.

*The windows, the fingerprint prompt and the cat are drawn by the app's own code. The desktops and their data are made up.*

### Update and uninstall

**Update:** TailCurtain asks GitHub for a new version when it starts and once a day, and sends nothing but its own version number. When there is one, choose **Install Update** in the menu or in Settings → Updates. There you can also switch the check off, or let it install updates by itself; it does that only while the curtain is open, because it restarts for about a second. The Accessibility permission stays. If a new version keeps crashing in its first minute, the old one comes back.

**Uninstall:** quit TailCurtain from its menu and drag it to the Trash. The login item it leaves behind does nothing without the app; to remove that too: `rm ~/Library/LaunchAgents/local.tailcurtain.plist`.

## Questions

**How do I black out a Mac's screen while I use it remotely?** Install TailCurtain on that Mac and turn the curtain on. Its own screens go black, and the remote view stays normal. You do not have to switch anything on when you connect.

**Can an AI agent keep clicking while the screen is black?** Yes. The Mac is not locked and its display is not asleep, so apps, windows and screenshots are as usual. Tested with a command-line agent that clicks and types on the real desktop (`agent-desktop`); others have not been tried.

**Why not just turn the display off?** Anyone can wake it with a key or the trackpad. If the Mac then asks for a password, your automation is locked out too; if it does not, the desktop is open to them.

**Does it work on a Mac mini or with external monitors?** It blacks out every screen macOS controls the colours of, not only a built-in one. Without a Touch ID keyboard, use a 6-digit code or the password at the desk. An LCD monitor keeps a faint glow, see [the limits](#what-it-does-not-stop).

**Can it tell me when someone touches the Mac?** Yes, with a message to your phone, Slack, Discord or mail. See [Desk alerts](#desk-alerts).

**Is it a screen lock?** No. It keeps people nearby from watching and typing. Against someone who wants to break in, use Lock Screen.

## In the menu bar

![The menu bar icon, enlarged. Curtain on: closed blinds. Paused: open blinds. Someone at the desk: a fingerprint](docs/cat.gif)

*The menu bar icon, enlarged. It tells you the state without opening the menu.*

## Features

- **Local screen black, remote view normal**: TailRemote and RustDesk still see the real desktop.
- **Desk input blocked, remote and automation input passes**: system shortcuts at the desk, such as screenshots and Force Quit, are blocked too.
- **Touch ID at the desk**: press any key, click or touch the trackpad, then touch the sensor. The desk is yours until it has been idle for 5 minutes. This does not lock the Mac, so automation keeps running.
- **Or a 6-digit code**: from Google Authenticator or a similar app, for when Touch ID does not work or there is none. Checked offline.
- **Or your password**: <kbd>⌃⌥⌘L</kbd> locks the Mac and pauses the curtain.
- **Really dark**: on a MacBook the backlight goes off too. The brightness that comes back fits the light in the room.
- **A message on the cover**, if you want one, such as "Server at work, please do not touch".
- **Keeps the Mac awake under the curtain**: it does not turn the screen off, lock or go to sleep by itself. That goes for battery too, so plug a MacBook in. Closing the lid or choosing Sleep still works.
- **Pause from the menu**: 5 minutes to 2 hours, a time you choose, or until you resume.
- **See what happened**: *Activity* in the menu shows how many viewers are connected, how many desk events were blocked, failed unlocks, and when someone last touched the desk.
- **[Desk alerts](#desk-alerts)**: get a message on your phone when someone touches the desk, unlocks it or tries to.
- **Updates itself if you want**: looks for a new version once a day and offers it in the menu, or installs it by itself while the curtain is open. Every update has to carry a signature made with a key that is not on GitHub.
- **A crash does not lock you out**: if TailCurtain quits or crashes, macOS gives the display and the input back by itself (on a MacBook, [turn the brightness up](#if-something-goes-wrong) if the screen stays dark). Without its permission it never blacks out.

> **This is a privacy convenience, not a security boundary.** It keeps a passer-by from watching or typing. It does not stop malicious software on the Mac (any local process can post input), and it does nothing against theft. Use FileVault for that.

## What it does not stop

TailCurtain was attacked on purpose while it was being built, and the holes that could be closed were. What is left:

- **Password fields.** While one has the focus, macOS hides keys from every input filter. TailCurtain notices a physical key within about 0.1 s and puts a black window with the Touch ID prompt in front. From then on the typing goes to that window and nowhere else. The first key or two still reach the field, each time that window has gone and someone starts typing again. A device that types very fast gets more in. Closing this fully needs a helper running as root.
- **Programs already running as you.** They can quit TailCurtain, which gives the display back.
- **Screens changing without warning.** macOS restores the normal colours when screens are added, removed or rearranged. For the lid and for DisplayPort/USB-C monitors TailCurtain gets a signal first and has black windows up in time. Without such a signal (virtual displays, some ports, Intel Macs) the desktop can flash for up to about 0.2 s.
- **The glow of an external LCD monitor.** Its picture is black, but its backlight stays on, so in a dark room it shows as dark grey. Only the built-in screen of a MacBook has its backlight turned off.
- **Screens that ignore colour tables** (some USB display adapters may). The log and a desk alert say so if macOS reports it.
- **Someone who keeps touching the desk** can keep the cover up, and it takes the focus from GUI automation.
- **A hand on the trackpad while you unlock remotely.** While the Mac is locked, TailCurtain leaves the lock screen alone, so the desk and the remote viewer both use it. In tests the password then took 10 to 20 seconds instead of one or two, also without TailCurtain. If nothing appears in the password field, click it in the viewer and type again.
- **After an unlock** the desk works for anyone until it has been idle for 5 minutes. Settings can make that shorter.

## Good to know

While the Touch ID prompt is up, a remote viewer sees the black cover too, and clicks from automation do not get through. It closes after 30 seconds, or with esc, also from the remote side.

**Lock Screen Now** in the menu locks the whole Mac, for you and your automation too. **Activity** has the numbers and the log (`~/Library/Logs/TailCurtain/tailcurtain.log`). It counts the viewers of TailRemote; for another app, enter it in Settings → Remote.

Quitting from the menu lasts until the next login; after a crash the app starts again. A ⚠ in the menu bar means the Accessibility permission is missing and nothing is blacked out.

## Desk alerts

![Alerts settings: run a command when someone uses the desk, the command, and a button that sends a test alert](docs/alerts.png)

TailCurtain can tell you when something happens at the desk. Switch it on in Settings → Alerts and choose a script of yours; TailCurtain runs it with the message as its only argument. You get a message when

- someone touches the desk, also while the Mac is locked,
- someone unlocks it, fails to, or gets the 6-digit code wrong five times,
- <kbd>⌃⌥⌘L</kbd> is pressed there,
- someone types there while a password field is open (the first key or two may have reached it),
- a screen does not go black.

At most one of each kind every 5 minutes. The message holds the Mac's name, the time and what happened:

> [TailCurtain · Mac mini] Someone touched the desk at 15:12. The curtain stayed up.

This script sends it to your phone with the free [ntfy](https://ntfy.sh) app:

```sh
#!/bin/sh
exec curl -s --data-raw "$1" https://ntfy.sh/pick-a-long-random-name
```

Save it, for example as `~/bin/desk-alert`, make it executable (`chmod +x ~/bin/desk-alert`), subscribe to the same name in the ntfy app, and click **Send Test Alert**. Pick a name nobody can guess: whoever knows it can read along. Slack, Discord and mail work the same way, with their own line instead of the last one.

## If something goes wrong

A crash or quit does not lock you out: the display and the input come back (verified with `kill -9`). The backlight of a built-in screen is the exception: macOS does not turn it back on after a crash. TailCurtain does when it starts again, within about 10 seconds; if it does not start, press the brightness-up key. From another machine: `ssh` in and `launchctl bootout gui/$(id -u)/local.tailcurtain` (or `./uninstall.sh`). From the remote view: menu → Pause or Quit. At the desk without Touch ID or a code: <kbd>⌃⌥⌘L</kbd>, then your password. If the Mac was already locked, the curtain has stood aside by itself: unlock as usual. Without Accessibility permission it never blacks out.

## Build from source

Needs the Xcode command line tools (`xcode-select --install`).

```sh
git clone https://github.com/gunsyswll/TailCurtain.git
cd TailCurtain
./install.sh
```

`install.sh` puts `TailCurtain.app` in `~/Applications`, signs it and starts it as a login item (LaunchAgent `local.tailcurtain`). It signs with `TC_SIGN_IDENTITY` if set, otherwise with the first code-signing certificate in your keychain (a free Apple Development certificate from Xcode works), otherwise ad hoc. With a certificate the Accessibility permission survives rebuilds; without one it does not. A copy you built yourself can also install a release from the menu; macOS then asks for the permission again, so it never does that by itself. `./uninstall.sh` removes it, and the display comes back immediately.

`tools/make-dmg.sh` builds the disk image and the files for the updater; what it signs them with is explained at its top. With a Developer ID certificate and a notary profile it also notarizes it, and then macOS opens the app without the extra step.

## More

[TailCurtain in detail](docs/details.md): how it works, every option and environment variable, and what was measured on a real Mac.

## Support

TailCurtain is free. What helps is a [bug report](https://github.com/gunsyswll/TailCurtain/issues), or a note that it works on your Mac, above all from an Intel Mac.

## Credits

The gamma blackout and the event-source input filter are derived from [acamarata/curtain](https://github.com/acamarata/curtain) (MIT, © Aric Camarata), which does the same for Apple Screen Sharing sessions. See [NOTICE](NOTICE). TailCurtain adds the always-on mode and the process-ID rule that lets automation and other remote-desktop tools through.

TailCurtain is an independent project. It is not affiliated with TailRemote or RustDesk.

## License

MIT. See [LICENSE](LICENSE).
