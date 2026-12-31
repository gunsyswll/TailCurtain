<img src="docs/icon.png" width="96" alt="TailCurtain icon: a cat peeking out from behind vertical blinds, its tail curling on the floor">

# TailCurtain

**Lock the desk, not the Mac.** A black screen for the room, a normal screen for you.

Lock Screen closes the whole session. Background programs carry on, but anything that clicks or types on the
screen now faces the lock screen. And once you unlock the Mac from another device, the monitor on the desk shows
everything you do.

TailCurtain closes only the desk. The Mac's own screens are black and its keyboard and trackpad do nothing. The
session stays open: automation keeps clicking, and your remote-desktop view is normal.

## Lock Screen or TailCurtain?

| | Lock Screen | TailCurtain |
| --- | --- | --- |
| Background programs, downloads, servers | Keep running, as long as the Mac does not sleep | The same |
| Automation that clicks or types on the screen | **Stops working**: it meets the lock screen | **Keeps working** |
| You work on the Mac remotely | After you unlock, the desk shows everything | **The desk stays black** |
| Someone at the desk | Sees the lock screen, needs your password or fingerprint | Sees black, needs your fingerprint or a 6-digit code |
| Someone who wants to break in | **Built to stop them** | Not built for that |
| If it crashes | Stays locked | The desktop comes back until it restarts |

**Use TailCurtain** when the Mac has to stay logged in and nobody nearby should see or touch it:

- a script or an AI agent works on the screen around the clock;
- you control a Mac at home or in the office from somewhere else, and the people around it should not watch;
- the Mac is a server that also runs apps with windows.

**Use Lock Screen** when you walk away from your laptop, in a café or at work, or when nothing on the Mac needs the
screen. It is safer, and TailCurtain does not replace it.

Some remote-desktop tools can blank the desk too, but only while you are connected. Apple's
[High Performance screen sharing](https://support.apple.com/guide/remote-desktop/apdf8e09f5a9/mac) does when you sign
in as the user who is logged in. TailCurtain is up all the time, whether you are connected
or not. Tested with TailRemote and RustDesk.

## What it does

If you know Linux: this is `vlock -a` for the Mac desktop.

- **Local screen black, remote view normal.** The display's gamma table is set to zero. Gamma
  is applied after the framebuffer that screen capture reads, so TailRemote, Screen Sharing and
  similar tools still see the real desktop.
- **Desk input blocked, remote and automation input passes.** An event tap drops events whose
  source is the hardware (HID state, no sending process). Injected input passes: remote-desktop
  apps and local automation (for example `agent-desktop --headed`) carry their own process ID.
- **Touch ID to get the desk back.** Press any key or touch the trackpad: a black cover with a
  Touch ID glyph appears (Apple's embedded view, no separate system panel). Your fingerprint pauses the curtain without locking the Mac
  (automation keeps running); a wrong finger, esc or 30 s puts the blackout back. The curtain
  returns after 5 minutes without desk input.
- **Or a 6-digit code.** Set up Google Authenticator (or any TOTP app) in Settings and type its code on the
  cover, when Touch ID does not work or there is none. TailCurtain reads the digits itself, offline: no key
  pressed at the desk reaches another app. A code works once; five wrong ones stop codes for 5 minutes, then longer.
- **Password fallback.** <kbd>⌃⌥⌘L</kbd> locks the Mac and pauses the curtain, for when Touch ID
  is not an option.
- **Menu bar app.** Status, remote viewers, counters, pause (5 minutes to 2 hours, custom, or until resumed), settings window,
  lock now, log, quit.
- **Fails open.** Gamma tables and event taps belong to the process: if TailCurtain quits or
  crashes, macOS restores the display and input by itself. It never blacks out unless its input
  tap is live, so you can never be left at a dark screen with no way back.

> **This is a privacy convenience, not a security boundary.** It keeps a passer-by from
> watching or typing. It does not stop malicious software on the Mac (any local process can
> post input), and it does nothing against theft. Use FileVault for that.

## Options (borrowed from vlock)

Every option is a switch or an input field in the Settings window (menu → Settings…) and a line in `~/.config/tailcurtain/config`;
changes apply within a second. Environment variables `TC_<KEY>` override the file.

| Option | What it does | vlock |
| --- | --- | --- |
| `block_system_shortcuts` | Catch input at the HID level, before WindowServer acts on system shortcuts. Without it a screenshot shortcut (⇧⌘3/4/5) at the desk would save the real desktop. | `-s` |
| `touch_id` | Desk key/trackpad → Touch ID prompt. Off: the desk only sees the cover message. | prompt |
| `desk_alerts` + `notify_command` | Run your command with one message argument when the desk wakes the curtain, fails Touch ID or uses ⌃⌥⌘L. Rate-limited to one per kind per 5 minutes. | auth log |
| `show_cover_message` + `cover_message` | Text on the cover when the desk is touched. | `VLOCK_MESSAGE` |
| `prompt_timeout`, `pause_idle` | Touch ID prompt timeout; desk-idle seconds before a desk pause ends. | `VLOCK_PROMPT_TIMEOUT` |
| `desk_helpers` | Apps that turn trackpad touches into clicks or keys of their own (MiddleClick, BetterTouchTool…). Their events count as the desk. File only. | |
| `tail_wag` | The cat in the menu bar icon moves while the curtain is paused: its tail wags, and now and then it walks out for a look. Still when macOS Reduce Motion is on. | |
| `learn` | Log every distinct event source / sender pid (use once on a new Mac). | |
| `remote_bundle`, `remote_port` | Remote-desktop app whose viewers the menu counts. | |

## What it does not stop

TailCurtain was attacked on purpose while it was being built, and the holes that could be closed were. What is left:

- **Password fields.** While one has the focus, macOS hides keys from every input filter. TailCurtain notices a
  physical key within about 0.1 s and puts the cover up, which takes the keyboard, so the rest of the typing goes
  nowhere. The first key or two still reach the field, each time the cover has gone and someone starts typing again.
  A device that types very fast gets more in. Closing this fully needs a helper running as root.
- **Programs already running as you.** They can quit TailCurtain, which gives the display back.
- **Screens changing without warning.** macOS restores the normal colours when screens are added, removed or
  rearranged. For the lid and for DisplayPort/USB-C monitors TailCurtain gets a signal first and has black windows up in
  time. Without such a signal (virtual displays, some ports, Intel Macs) the desktop can flash for up to about 0.2 s.
- **Screens that ignore colour tables** (some USB display adapters may). The log and a desk alert say so if macOS reports it.
- **Someone who keeps touching the desk** can keep the cover up, and it takes the focus from GUI automation.
- **After an unlock** the desk works until it has been idle for `pause_idle` seconds.

## If something goes wrong

TailCurtain fails open: a crash or quit gives the display and input back (verified with `kill -9`).
From another machine: `ssh` in and `launchctl bootout gui/$(id -u)/local.tailcurtain` (or
`./uninstall.sh`). From the remote view: menu → Pause or Quit. At the desk without Touch ID
or a code: <kbd>⌃⌥⌘L</kbd>, then your password. Without Accessibility permission it never blacks out.

## Install

You need macOS 13 or later. Tested on macOS 27 with Apple silicon (M5 Max); the app is also built for Intel, but
nobody has tried that yet.

1. Download **[TailCurtain.dmg](https://github.com/gunsyswll/tailcurtain/releases/latest/download/TailCurtain.dmg)**, open it, and drag TailCurtain to Applications.
2. Open TailCurtain from Applications. The app is not notarized by Apple, so the first time macOS says
   *"TailCurtain" Not Opened*. Click **Done**, then go to System Settings → Privacy & Security, scroll down and click
   **Open Anyway**. macOS asks this once per download. If you would rather not, build it from source (below). Apple only removes
   this step for members of its developer program (US$99 a year).
3. A **Set Up TailCurtain** window opens. It checks each step live and ticks it off:
   1. **Allow Accessibility** (required): opens the right page in System Settings; switch TailCurtain on.
   2. **Start at Login**: already done; warns if the background item is switched off in System Settings.
   3. **Unlock at the Desk**: warns if the Mac has no fingerprint yet, and offers an authenticator app instead.
      Without either, ⌃⌥⌘L and the password.
   4. **Check Your Way In**: is your remote-desktop app running, and is a device connected?
   5. **Try It for 15 Seconds**: the screen goes black and comes back by itself.

The screen never goes black before you press **Turn On the Curtain** there (or set `setup_done = on` in
the config, for an unattended install). Open the window again any time from the menu: **Check Setup…**.
It also opens by itself if the Accessibility grant goes missing.

**Update:** quit TailCurtain from its menu, drag the new version over the old one and open it. macOS treats it as a
different app and ignores the old Accessibility grant, even though System Settings still shows it switched on: remove
TailCurtain there with "−" and add it again. An authenticator has to be set up again too.

**Uninstall:** quit TailCurtain from its menu and drag it to the Trash. The login item it leaves behind does nothing
without the app; to remove that too: `rm ~/Library/LaunchAgents/local.tailcurtain.plist`.

### Build from source

Needs the Xcode command line tools (`xcode-select --install`).

```sh
git clone https://github.com/gunsyswll/tailcurtain.git
cd tailcurtain
./install.sh
```

`install.sh` puts `TailCurtain.app` in `~/Applications`, signs it and starts it as a login item (LaunchAgent
`local.tailcurtain`). It signs with `TC_SIGN_IDENTITY` if set, otherwise with the first code-signing certificate in
your keychain (a free Apple Development certificate from Xcode works), otherwise ad hoc. With a certificate the
Accessibility grant survives rebuilds; ad hoc it does not (see Update above). `./uninstall.sh` removes it, and the
display comes back immediately.

`tools/make-dmg.sh` builds the disk image. With a Developer ID certificate and a notary profile it also notarizes
it, and then macOS opens the app without the extra step.

## Using it

| Menu bar icon | Meaning |
| --- | --- |
| closed blinds, a cat asleep behind them | Curtain on: screen black, desk input blocked |
| blinds drawn aside, a short tail wagging behind them; now and then the cat walks out for a look | Paused |
| fingerprint | The desk is being asked to unlock |
| ⚠ | No Accessibility permission yet: nothing is blacked out |

The menu shows the current state, how many remote viewers are connected, how many desk events
were blocked and how many automation events were let through. From it you can pause (5 minutes
to 2 hours, a custom time, or until resumed), resume, open Settings, lock the screen, open the log or quit. Quitting from the menu
stays quit until the next login; a crash is restarted.

At the desk, press any key (or touch the trackpad) and put your finger on Touch ID. The desk
works normally until it has been idle for 5 minutes. Without Touch ID, press <kbd>⌃⌥⌘L</kbd>: the
Mac locks and you unlock with your password. While the Touch ID prompt is up, a remote viewer
sees the black cover for those seconds (macOS 27 lets no window hide from screen capture).

## How it works

| Piece | Mechanism |
| --- | --- |
| Blackout | `CGSetDisplayTransferByTable` with an all-zero table, re-applied every second and on display changes (macOS resets gamma on wake). `CGDisplayRestoreColorSyncSettings` on stop. |
| Input filter | `CGEventTap` at the HID level (session level with `block_system_shortcuts` off), kept in front of other apps' filters. Drops events with `eventSourceStateID == 1` (HID system state) **and** `eventSourceUnixProcessID == 0`. Everything else passes. |
| Desk combo | ⌃⌥⌘L is honoured from any HID-state event, so the person at the desk always has a way back even if their input carried a process ID. |
| Touch ID | Desk input while curtained opens `LAContext.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics)` with an `LAAuthenticationView` inside a full-screen black window (gamma restored so it is visible), so macOS shows no Touch ID panel of its own. Desk input stays blocked; esc cancels. Success pauses without locking. |
| Authenticator code | RFC 6238 TOTP (SHA-1, 6 digits, 30 s, one step of clock drift either way), computed locally. The input tap reads digits, Delete, Return and esc by key position while the prompt is up, and still drops every event. The key is stored in the login keychain, readable only by an app with the same signature: a rebuild signed with the same certificate keeps it, an ad hoc rebuild has to set it up again. The prompt closes after `prompt_timeout` without typing, 2 minutes at most. |
| Lock | `SACLockScreenImmediate` from the private `login.framework`. |
| Viewer count | `libproc` socket scan of the remote-desktop app (TailRemote by default) for ESTABLISHED TCP on its port. Shown in the menu only. |

Settings (environment variables in the LaunchAgent):

| Variable | Default | Meaning |
| --- | --- | --- |
| `TC_PAUSE_IDLE` | `300` | Desk-idle seconds before a desk pause ends |
| `TC_REMOTE_BUNDLE` | `com.reddawn.tailremote` | Remote-desktop app whose viewers are counted |
| `TC_REMOTE_PORT` | `17581` | Its local port |
| `TC_LEARN` | off | Log every distinct (event source, process) pair: use on a new Mac to check the filter |
| `TC_PROMPT_TIMEOUT` | `30` | Seconds before an unanswered Touch ID prompt gives up |
| `TC_NO_LOCK` | off | Test hook, only in builds with `-D TEST_HOOKS`: the desk combo pauses without locking |
| `TC_TEST_HOOKS` | off | Test hook, only in builds with `-D TEST_HOOKS`: `SIGUSR1` opens the Touch ID prompt as if the desk woke it |

## What was measured

All on one Mac (M5 Max, macOS 27), 2026-12-30 to 2027-01-01:

- Remote view during the blackout: normal (watched live through TailRemote for 20 s).
- Gamma read-back: black while on, restored after SIGTERM, menu quit and `kill -9`.
- TailRemote's injected input: `eventSourceStateID 0`, TailRemote's PID: passes.
- `agent-desktop --headed` input: `eventSourceStateID 1`, the tool's own PID: passes
  (an earlier version filtered on the state ID alone and blocked it).
- A forged process ID of 0 is overwritten by the system with the real sender's PID.
- Desk combo pauses, is swallowed while curtained, and the curtain returns after the idle window.
- Touch ID prompt (via the test hook): black cover window at the screen-saver level (over the menu bar, Dock and notifications), display un-blacked
  while open, prompt cancelled at the timeout and blackout restored. The window list
  during the prompt holds only the cover, no system panel.
- Menu driven through Accessibility: on → pause 5 min → resume → quit, each checked by gamma read-back.

- Real desk input (mouse, keys): `eventSourceStateID 1`, process ID 0: blocked; a real fingerprint
  on the Touch ID prompt paused the curtain.
- TailRemote input with the HID-level tap on (`block_system_shortcuts`): `eventSourceStateID 0`,
  TailRemote's PID: passes.
- RustDesk 1.5.3 input (mouse move, click, drag, middle button, keyboard), HID-level tap on:
  `eventSourceStateID 0`, the PID of `RustDesk --server`: passes, no desk wake. RustDesk viewers are not counted in the menu
  (`remote_bundle` names one app).

- Desk wake without a flash: gamma and the cover window sampled every 5 ms during a wake and a failed
  unlock. The desktop showed in no sample over 3 runs.
- Embedded Touch ID view at the desk: a real fingerprint paused the curtain (twice) and esc cancelled the prompt.
- Lid closed and opened, an external monitor plugged in and pulled out, with the curtain on or the prompt up: a separate program
  read the colours and window positions of every screen and never found the desktop visible.
- A real password field in another program, real typing at the desk: one character reached it, then the cover was up.

- System shortcuts pressed at the desk under the curtain (⇧⌘3, ⇧⌘5, ⌥⌘Esc, ⌘Space) and trackpad swipes: nothing
  happened, and no screenshot file appeared.
- Installing from the disk image: opened from Applications, the app adds its login item and moves over to it; a killed
  app comes back; one quit from the menu stays quit until it is opened again.

**Not measured:** Lock Screen. The comparison at the top describes how macOS works. Also open: that desk input reports
process ID 0 on other Macs (run with `TC_LEARN=1`, press some keys at the desk and check the log), and Intel Macs.

## Support

TailCurtain is free. What helps is a [bug report](https://github.com/gunsyswll/tailcurtain/issues), or a note that it works
on your Mac, above all from an Intel Mac.

## Credits

The gamma blackout and the event-source input filter are derived from
[acamarata/curtain](https://github.com/acamarata/curtain) (MIT, © Aric Camarata), which does the
same for Apple Screen Sharing sessions. See [NOTICE](NOTICE). TailCurtain adds the always-on
server mode, the process-ID rule that lets automation through, and works with any remote tool.

## License

MIT. See [LICENSE](LICENSE).
