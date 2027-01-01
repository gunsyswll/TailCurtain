# Changelog

## 1.1.12 — 2027-01-01

- After waking the Mac with the Touch ID button, the finger that unlocks it is enough. 1.1.11 saw the button, but took its press for a key typed remotely.
- When the curtain comes back after an unlock, the log says why.

## 1.1.11 — 2027-01-01

- Recognises a wake with the Touch ID button also when the finger is very quick.

## 1.1.10 — 2027-01-01

- Recognises a wake with the Touch ID button as somebody at the desk. The second question for the finger went away in 1.1.12.

## 1.1.9 — 2027-01-01

- Fixed: in a dark room the screen could come back at 40 % instead of the dim brightness macOS had chosen, when TailCurtain had been started in the dark and had not yet remembered a brightness in the light.

## 1.1.8 — 2027-01-01

- Fewer steps to allow the permission: TailCurtain is already in the list when System Settings opens, macOS 27.0 to 27.2 no longer shows a second dialog, and the setup window comes back by itself once it is allowed.
- An entry left by an older build, which looks switched on but does nothing, is now cleared for you. Before, you had to find it and remove it.
- macOS 27.3: the setup window now says to add TailCurtain with the + button, and notices when it was allowed for single apps only.

## 1.1.7 — 2027-01-01

- Fixed: the setup window told you to look for "Accessibility", which macOS 27 calls "Device Control and Data Access" and macOS 27.3 "System & App Protection Override". It now uses the name your macOS uses, and says which choice is needed on 27.3.

## 1.1.6 — 2027-01-01

- Fixed: after the first unlock in a new light, 1.1.5 remembered its own guess of 40 % as the right brightness for that light. Now it remembers only what you or macOS chose. What 1.1.5 remembered is not used.
- Fixed: just after the lid opens, the light sensor reads far too low. TailCurtain now looks at it again for two seconds.
- On a Mac that never reports any light, the screen comes back at 40 % or brighter.

## 1.1.5 — 2027-01-01

- Changed: the input filter is off while the Mac is locked, and TailCurtain only listens whether someone is at the desk. With the filter on, a password typed from a remote viewer was seen not to get through while a hand moved on the trackpad of the Mac.
- Fixed: with "Automatically adjust brightness" on, the screen could be very dim after an unlock, and get dimmer over time. TailCurtain put back the brightness from before the curtain, even if the room had been dark then, and macOS learned from it. Now the screen gets the brightness it last had in the light there is now.

## 1.1.4 — 2027-01-01

- Changed: while the Mac is locked, the curtain stands aside by itself. The lock screen already hides the desktop, so the screen shows it in normal colours and takes the password at once. Until now it was black until someone touched the desk.
- Fixed: with BetterDisplay running, the screen could flicker after sleep, or stay black: it found the curtain's black colours and put them back. They are no longer there while the Mac is locked, and a screen that is still black without the curtain is now brought back within about half a second instead of two.
- Fixed: a remote unlock could show the desktop at the desk for up to about 0.1 s before the curtain was back.
- Fixed: after opening the lid and unlocking with a fingerprint only, the curtain came back and asked for it again.

## 1.1.3 — 2027-01-01

- Fixed: after ⌃⌥⌘L at the desk, unlocking the Mac from a remote viewer showed the desktop at the desk, and the desk could use it until it had been idle for 5 minutes. Now the curtain returns at once, unless the Mac was unlocked at the desk.

## 1.1.2 — 2027-01-01

- Fixed: when the Mac had locked itself, for example after sleep, the curtain could come down over the lock screen, and nobody at the desk could see it or type the password. Now the first touch brings the lock screen back. If the Mac is then unlocked from somewhere else, the curtain returns.
- The Mac no longer turns its screen off, locks or goes to sleep by itself while the curtain is up, on battery either. Closing the lid, choosing Sleep and locking still work.
- If a screen stays black after the curtain has opened, TailCurtain notices and brings the picture back.

## 1.1.1 — 2027-01-01

- Turning the curtain on from the menu no longer brings up the Touch ID prompt because your hand is still on the trackpad. The prompt covers the screen for remote viewers too.
- esc from a remote viewer closes the Touch ID prompt.

## 1.1.0 — 2027-01-01
- TailCurtain looks for updates: install them from the menu or Settings, or let it do so by itself while the curtain is open.
- Updates from now on keep the Accessibility permission. Coming from 1.0.x you have to allow it once more.

## 1.0.1 — 2027-01-01
- Fixed: on a macOS 27.2 beta the app crashed a second after Accessibility was allowed, and started again every 10 seconds.
- The backlight of the built-in screen is off while the curtain is up. On an LCD (MacBook Air) black was dark grey, with lighter and darker patches. The brightness comes back with the picture.

## 1.0.0 — 2027-01-01
First release.

- The Mac's own screens are black and its keyboard and trackpad do nothing, while automation and remote desktops keep working.
- Unlock at the desk with Touch ID or a 6-digit authenticator code. ⌃⌥⌘L locks the Mac and lets you use the password.
- Stays closed when the lid moves, a monitor comes or goes, or someone types while a password field is open. "What it does not stop" in the README has the limits.
- Menu bar app with a setup window that checks each step live, a Settings window, pause, and optional alerts when someone touches the desk.
- Install from a disk image, or build from source. macOS 13 or later, Apple silicon and Intel (Intel not tried yet).
