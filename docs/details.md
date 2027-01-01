# TailCurtain in detail

How it works, every option, and what was measured. The short version is in the [README](../README.md).

If you know Linux: this is `vlock -a` for the Mac desktop.

## How it works

| Piece | Mechanism |
| --- | --- |
| Blackout | `CGSetDisplayTransferByTable` with an all-zero table, re-applied every second and on display changes (macOS resets gamma on wake). `CGDisplayRestoreColorSyncSettings` on stop. |
| Backlight | The built-in screen's brightness is set to 0 through the private `DisplayServices.framework`, checked every second, and set back when the picture returns. With automatic brightness on, macOS learns from every brightness an app sets, so the screen gets the one it last had in the present light (sensor: `CurrentLux` in the IO registry; kept in `~/.cache/tailcurtain.light`). The old value is kept in `~/.cache/tailcurtain.brightness` meanwhile, for the next start after a crash. External monitors: colours only. |
| Updates | `update.json` in the newest GitHub release holds version, size, SHA-256 and notes of `TailCurtain.zip`, signed with Ed25519; the public key is in `Sources/Update.swift`. Checked before the swap: that signature, size and hash, the code signature, bundle ID and version, and that the new program starts at all. The two apps trade places with `renamex_np(RENAME_SWAP)` and launchd starts the new one, which keeps a running pause. The old version stays for a minute; a fourth start within that time puts it back. Releases are signed with the same self-signed certificate each time, which is why the permissions stay. |
| Input filter | `CGEventTap` at the HID level (session level with `block_system_shortcuts` off), kept in front of other apps' filters. Drops events with `eventSourceStateID == 1` (HID system state) **and** `eventSourceUnixProcessID == 0`. Everything else passes. |
| Desk combo | ⌃⌥⌘L is honoured from any HID-state event, so the person at the desk always has a way back even if their input carried a process ID. |
| Touch ID | Desk input while curtained opens `LAContext.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics)` with an `LAAuthenticationView` inside a full-screen black window (gamma restored so it is visible), so macOS shows no Touch ID panel of its own. Desk input stays blocked; esc cancels, also from a remote viewer, who sees this window too (macOS lets no window hide from screen capture). Turned on from the menu, the curtain waits for 1.5 s without desk input, at most 10 s, before a touch opens the prompt. Success pauses without locking. |
| Authenticator code | RFC 6238 TOTP (SHA-1, 6 digits, 30 s, one step of clock drift either way), computed locally. The input tap reads digits, Delete, Return and esc by key position while the prompt is up, and still drops every event. The key is stored in the login keychain, readable only by an app with the same signature: a rebuild signed with the same certificate keeps it, an ad hoc rebuild has to set it up again. The prompt closes after `prompt_timeout` without typing, 2 minutes at most. |
| Lock | `SACLockScreenImmediate` from the private `login.framework`. |
| Mac locked | No window can get in front of the lock screen, so the Touch ID prompt would stay out of sight, and the lock screen hides the desktop anyway. `CGSSessionScreenIsLocked` is read 10 times a second; while it is set, the curtain stands aside: normal colours, desk input passes, no blackout. Black windows wait behind the lock screen. After the unlock the desk keeps the screen only if it was used (or the lid was opened, or the Touch ID button woke the Mac) in the last 10 seconds and no key press of the last 30 seconds came from anywhere but a physical keyboard; the black windows stay up for the half second it takes to be sure. Otherwise the screen goes black behind them, and the curtain is back. The same goes for a Mac locked with ⌃⌥⌘L. |
| Staying awake | An IOKit `PreventUserIdleDisplaySleep` assertion while the curtain is up and the Mac is not locked. macOS drops it when the process ends. |
| Screen still black | While the curtain is open, a screen that stays black for half a second gets a plain linear colour table, at most twice a second: any screen for 30 s after the curtain or a wake, and at any time if every screen is black. Another program may have saved the black one and put it back; `CGDisplayRestoreColorSyncSettings` does not undo that. A custom colour profile may then need a new login to come back. |
| Viewer count | `libproc` socket scan of the remote-desktop app (TailRemote by default) for ESTABLISHED TCP on its port. Shown in the menu only. |

Environment variables in the LaunchAgent:

| Variable | Default | Meaning |
| --- | --- | --- |
| `TC_PAUSE_IDLE` | `300` | Desk-idle seconds before a desk pause ends |
| `TC_REMOTE_BUNDLE` | `com.reddawn.tailremote` | Remote-desktop app whose viewers are counted |
| `TC_REMOTE_PORT` | `17581` | Its local port |
| `TC_LEARN` | off | Log every distinct (event source, process) pair: use on a new Mac to check the filter |
| `TC_PROMPT_TIMEOUT` | `30` | Seconds before an unanswered Touch ID prompt gives up |
| `TC_NO_LOCK` | off | Test hook, only in builds with `-D TEST_HOOKS`: the desk combo pauses without locking |
| `TC_TEST_HOOKS` | off | Test hook, only in builds with `-D TEST_HOOKS`: `SIGUSR1` opens the Touch ID prompt as if the desk woke it |

## Options

The names in the last column are the matching options of `vlock`.

Every option is a line in `~/.config/tailcurtain/config`, and all but those marked "file only" are also in the Settings window (menu → Settings…). Changes apply within a second. Environment variables `TC_<KEY>` override the file.

| Option | What it does | vlock |
| --- | --- | --- |
| `block_system_shortcuts` | Catch input at the HID level, before WindowServer acts on system shortcuts. Without it a screenshot shortcut (⇧⌘3/4/5) at the desk would save the real desktop. | `-s` |
| `touch_id` | Desk key/trackpad → Touch ID prompt. Off: the desk only sees the cover message. | prompt |
| `desk_alerts` + `notify_command` | Run your command with one message argument when the desk is touched (also while the Mac is locked), unlocked, fails to unlock or gets five codes wrong, uses ⌃⌥⌘L, types while a password field is open, or when a screen does not go black. At most one per kind per 5 minutes. An example is in the [README](../README.md#desk-alerts). | auth log |
| `show_cover_message` + `cover_message` | Text on the cover when the desk is touched. | `VLOCK_MESSAGE` |
| `prompt_timeout`, `pause_idle` | Touch ID prompt timeout; desk-idle seconds before a desk pause ends. | `VLOCK_PROMPT_TIMEOUT` |
| `desk_helpers` | Apps that turn trackpad touches into clicks or keys of their own (MiddleClick, BetterTouchTool…). Their events count as the desk. File only (no switch in Settings). | |
| `tail_wag` | Animate the menu bar icon while the curtain is paused. Still when macOS Reduce Motion is on. | |
| `check_updates`, `install_updates` | Ask GitHub for a new version at the start and once a day (on); install it without asking, while the curtain is open (off). | |
| `learn` | Log every distinct event source / sender pid (use once on a new Mac). The log is `~/Library/Logs/TailCurtain/tailcurtain.log`. | |
| `remote_bundle`, `remote_port` | Remote-desktop app whose viewers the menu counts. | |

## What was measured

On a Mac with M5 Max and macOS 27, 2026-12-30 to 2027-01-01. Sleep, lid, lock screen and fingerprint were also tried on a MacBook Air (M3).

- Remote view during the blackout: normal (watched live through TailRemote for 20 s; used through RustDesk as well).
- The same with the backlight off, through TailRemote: normal. The Touch ID prompt is what a viewer sees as a black screen.
- Gamma read-back: black while on, restored after SIGTERM, menu quit and `kill -9`.
- Backlight of the built-in screen, read by a separate program: 0 while on, still 0 through a `kill -9` and the restart (colours normal for 1.2 s, backlight off), and back to the saved value when a real fingerprint opened the curtain.
- TailRemote's injected input: `eventSourceStateID 0`, TailRemote's PID: passes.
- `agent-desktop --headed` input: `eventSourceStateID 1`, the tool's own PID: passes (an earlier version filtered on the state ID alone and blocked it).
- A forged process ID of 0 is overwritten by the system with the real sender's PID.
- Desk combo pauses, is swallowed while curtained, and the curtain returns after the idle window.
- Touch ID prompt (via the test hook): black cover window at the screen-saver level (over the menu bar, Dock and notifications), display un-blacked while open, prompt cancelled at the timeout and blackout restored. The window list during the prompt holds only the cover, no system panel.
- Menu driven through Accessibility: on → pause 5 min → resume → quit, each checked by gamma read-back.
- Real desk input (mouse, keys): `eventSourceStateID 1`, process ID 0: blocked; a real fingerprint on the Touch ID prompt paused the curtain.
- TailRemote input with the HID-level tap on (`block_system_shortcuts`): `eventSourceStateID 0`, TailRemote's PID: passes.
- RustDesk 1.5.3 input (mouse move, click, drag, middle button, keyboard), HID-level tap on: `eventSourceStateID 0`, the PID of `RustDesk --server`: passes, no desk wake. RustDesk viewers are not counted in the menu (`remote_bundle` names one app).
- Desk wake without a flash: gamma and the cover window sampled every 5 ms during a wake and a failed unlock. The desktop showed in no sample over 3 runs.
- Embedded Touch ID view at the desk: a real fingerprint paused the curtain (twice) and esc cancelled the prompt.
- Lid closed and opened, an external monitor plugged in and pulled out, with the curtain on or the prompt up: a separate program read the colours and window positions of every screen and never found the desktop visible.
- A real password field in another program, real typing at the desk: one character reached it, then the cover was up.
- System shortcuts pressed at the desk under the curtain (⇧⌘3, ⇧⌘5, ⌥⌘Esc, ⌘Space) and trackpad swipes: nothing happened, and no screenshot file appeared.
- Updater, with a test copy and a local server: refused a forged `update.json`, a damaged download, a changed app, a wrong version number, a program that does not start and a version for a newer macOS; held back a differently signed one until somebody agrees; kept the old app when its folder could not be written. A good update kept the running pause. An update that crashed after each start was undone at the fourth one. On a real Mac with the permission granted: two builds signed with the release certificate traded places twice, the way the updater does it, and the Accessibility permission was there at once both times.
- Installing from the disk image: opened from Applications, the app adds its login item and moves over to it; a killed app comes back; one quit from the menu stays quit until it is opened again.

**Not measured:** Lock Screen. The comparison in the README describes how macOS works. Also open: that desk input reports process ID 0 on Macs other than these two (run with `TC_LEARN=1`, press some keys at the desk and check the log), and Intel Macs.
