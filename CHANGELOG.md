# Changelog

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
