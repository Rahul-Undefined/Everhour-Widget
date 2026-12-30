# Everhour Widget

A modern desktop widget for Windows that shows the [Everhour](https://everhour.com) timer you're running — live, always on your desktop, styled like an iPhone / Android home-screen widget. Start, stop and switch tasks without opening the browser.

No admin rights. One PowerShell script, a few launchers and some open-source fonts.

<p>
  <img src="docs/large-running.png" alt="Large widget with a running timer" width="300">
  <img src="docs/large-stopped.png" alt="Large widget, no timer running" width="300">
</p>

## It changes with what you're doing

| | |
| --- | --- |
| <img src="docs/wide-running.png" width="300"> | **Working** — your theme. The big timer is the task's whole day, the same as Everhour; come back to a task and it carries on from there, with **session** showing this run on its own. The dots round the edge fill up once a minute, Nothing-phone style. |
| <img src="docs/wide-break.png" width="300"> | **On a break** — calm teal gradient with a steaming cup. The bar shows how much of today's break allowance is used. |
| <img src="docs/wide-overbreak.png" width="300"> | **Break over the limit** — fast red-orange gradient, chasing lights and warning stripes. |
| <img src="docs/wide-stopped.png" width="300"> | **No timer running** — the whole widget turns red, a red dot circles the edge, and the timer counts how long you've been off. |
| <img src="docs/wide-clockedout.png" width="300"> | **Clocked out** — calm night blue with a clock button. Nothing counts and nothing turns red until you clock in again. |

Only the task named exactly **Break Time** counts as a break (capitals, spaces and dashes don't matter; another name can be set in Settings → Breaks). A task like *Cost breakdown* is work. The allowance is 1 hour a day by default.

## Three shapes, plus auto-hide

| Large (default) | Square | Wide |
| --- | --- | --- |
| <img src="docs/large-running.png" width="200"> | <img src="docs/square-running.png" width="170"> | <img src="docs/wide-running.png" width="250"> |
| Always shows today's tasks | Compact; click to open the list | Slim bar; click to open the list |

**Auto-hide** slides the widget into the nearest screen edge when you're not using it. A slim dot strip stays visible and keeps showing the status (working, break, red) — hover it and the widget slides back.
<img src="docs/peek-stopped.png" alt="Auto-hide edge strip" height="110">

Whatever the shape, the widget never goes off screen: opening it near an edge makes it grow the other way.

## How to use

Right-click the widget and choose **How to use...** for a three-minute animated tour inside the widget's own settings window (also in Settings → How to use). The same tour as a web page is `assets/guide.html`; both work offline.

## Today and This week

The list on the widget has two groups, **Today** and **This week** — click a heading to open or close it (only one is open at a time, so the widget never grows too tall). Each shows five tasks; scroll with the mouse wheel for the rest. **Double-click any task to start its timer again.**

## Clock in and clock out

If you use Everhour timecards, the widget clocks you in and out: the **Clock in / Clock out** button sits next to *Stop* (a gear takes Settings' place), and it's in the right-click menu too. Clocking out stops a running timer first. While you're clocked out the widget rests — no red, no "off for" counter — and once you clock in, the time off counts from that moment. Clock in from the Everhour website or app and the widget follows within about 15 seconds. Turn it off in Settings → Widget → *Clock in / clock out*.

**Screen lock = break.** Lock the screen (Win+L, or Windows locking it) while you're clocked in and working, and the timer switches to your break task with the note *Screen inactive* — so exactly the locked time counts as break. Unlock and your task starts again, with its note. Clocked out, already on a break or no timer running: locking changes nothing. On accounts without timecards your work hours decide. It is always on: there is no switch for it.

The only work a lock leaves alone is an **internal meeting**: a task with *internal meeting* in its name (*Internal team meeting* and *Meeting - internal* count too). Client meetings, calls, training and everything else become a break, also in the middle of a Teams or Zoom call. The break task is found by its name, *Break Time*.

**Reminder every 5 minutes.** While no timer runs, a small window in the corner of the screen says so after five minutes, and again every five minutes, until you start a timer or clock out. It has buttons to resume your last task, choose another or clock out, and never takes the keyboard from what you're typing in. If a work day has begun and you haven't clocked in, it asks you to. After you clock out it stays quiet. This is always on too.

<img src="docs/reminder.png" alt="No timer is running" width="360">

<img src="docs/large-clockedout.png" alt="Clocked out" width="260">

## Focus sessions and favourites

<img src="docs/large-focus.png" alt="Focus session with quick-switch chips" width="300" align="right">

- **Focus sessions** — 25 / 45 / 50 minutes (or your own). The edge lights count down; at the end you get a chime and a break, and the widget can switch to your break task and back for you.
- **Favourite tasks** — star up to 5 tasks in the task picker. They show as one-click **Quick switch** chips on the widget and in the right-click menu.
- **Sounds** — soft chimes for start, stop, focus and breaks, and an alert when a break runs over (Settings → Sounds).
- **Comment** — the speech bubble on the widget (or right-click → *Comment...*) changes the comment on the running entry without stopping your time.
- **Add missed time** — right-click → *Add missed time...*: pick a task, a day and how long; it's added to Everhour without starting a timer.

<br clear="right">

## Features

- **Edge lights** — a dot-matrix ring that tracks seconds, focus sessions and breaks
- **One-click start / stop** — the round button resumes your last task
- **Task picker** — favourites first, recent tasks, live search, an optional note, confirm before switching
- **Automatic, signed updates** — a new version installs itself, but only if it carries the maintainer's signature; if it doesn't start properly, the previous version comes back by itself
- **Global shortcut** — `Ctrl+Alt+E` starts or stops the timer from anywhere
- **Win+R → `Everhour`** — opens the widget, or brings it to the front if it's already running
- **Comment from the widget** — the speech bubble next to the eye adds or changes the comment on the running entry, posted to Everhour (filled when there is one; hover to read it)
- **Stays on Show desktop** — Win+D or the taskbar corner don't hide it (Settings → Widget)
- **Real-time timer** — synced to Everhour's clock (network delay is taken out), refreshed every 10 s by default
- **Hidden from screen sharing** — Teams, Zoom, Meet and screenshots don't see it
- **Modern fonts** — Inter (iPhone style), Doto (Nothing dot-matrix), Space Grotesk, Geist, Poppins, Manrope, Outfit, Sora and more
- **Themes** — Graphite, Ocean, Midnight, Forest, Sunset, Light
- **Never freezes** — Everhour calls run in the background; offline shows a tag and keeps counting
- **Light on the PC** — draws less when nothing moves, when it's covered and on battery, and nothing at all while the screen is locked
- **Looks after itself** — if the window ever stops answering, it notes where it was stuck in its log and starts again within about half a minute; your timer keeps running in Everhour
- **Silent start** — no console windows flash at login
- **High-DPI and multi-monitor** aware; API token stored encrypted (Windows DPAPI)

## Setup: one question at a time

On first run the widget asks a short series of questions, like setting up a new phone — connect your account (Everhour opens in the browser on the page with your API token; copy it and the widget connects by itself), then theme, shape, font, size, work hours, breaks and daily target — and ends with **Start tracking**. Every answer saves on its own and shows on the widget straight away.

<p>
  <img src="docs/hub-setup-connect.png" alt="Connect Everhour" width="240">
  <img src="docs/hub-setup-shape.png" alt="Choose a shape" width="240">
  <img src="docs/hub-setup-workday.png" alt="Work hours wheels" width="240">
</p>

## Settings

Right-click → **Settings**. A compact list: look (theme, shape, font, text size S/M/L, background), widget switches, focus and breaks, work hours, an **Advanced** page (daily target, refresh, auto-collapse, keyboard shortcut) and your account at the bottom. No Save button — changes apply and save instantly.

<img src="docs/hub-settings-home.png" alt="Settings" width="300">

## Install

1. Download this repository (Code → Download ZIP) and unzip it.
2. Double-click **`Install Everhour Widget.cmd`** (if Windows asks, choose *More info → Run anyway*).
3. Answer the setup questions.

It installs to `%LOCALAPPDATA%\Programs\EverhourWidget` for your Windows user, starts automatically at login (from the Run list and a sign-in task, so one blocked entry doesn't stop it), adds `Everhour` to Win+R, and keeps working if you delete the download. To run it in place instead, use **`Start Everhour Widget.cmd`**.

### Uninstall

Windows **Settings → Apps → Installed apps → Everhour Widget → Uninstall**, or in the widget **Settings → Account → Uninstall the widget**, or double-click **`Uninstall Everhour Widget.bat`**. It asks first, then stops the widget, removes it from start-up, Win+R and the Apps list, and deletes its folder; tick the box to also delete your settings and saved token. No admin rights needed, and your time in Everhour is not touched. (For scripts: `EverhourWidget.ps1 -Uninstall -Quiet [-KeepSettings]`.)

### Set it up for a team

Run **`Make Team Package.bat`**. A window asks once for the company's answers — work hours and days, the name of the break task, break allowance, daily target and look — and writes `Share\Everhour Widget.zip`. Whoever installs from it only pastes their own API token; everything else is filled in and can still be changed in Settings, except what is the same for everyone: the break task's name, the break on a screen lock and the reminder. Someone who already has the widget keeps every setting they changed themselves.

**`Build Share Folder.bat`** makes the same zip without company answers. Your token and settings are never included in either.

### Updating

- **Version 8 and later:** with *Install updates automatically* on (the default), a new version installs itself shortly after start-up or within about three hours — no clicks. It waits while the screen is locked, a window of the widget is open or a focus session runs; without a connection it tries again after 10–20 minutes. With it off, an **Update to v…** pill appears on the widget; click it to install. **Settings → Account and updates** shows where things stand, with *Check for updates* and *Download and install*. Settings and token are always kept.
- **Version 7:** shows a *"Widget update"* notification — click it, or right-click → *Install update*.
- **Coming from version 6 or older** (no updater yet): download the new ZIP (Code → Download ZIP), unzip it, and double-click **`Install Everhour Widget.cmd`** once. It replaces the old copy and keeps your settings. From then on updates are automatic.
- **What an update is checked for:** `assets/release.json` lists every file with its SHA-256 fingerprint and is signed with the maintainer's private key; the widget carries only the public half. A wrong signature, a changed file or an older version is refused. Versions up to 9.7 did not check this yet, so the step to 9.8 is the last unsigned one.
- **If a new version doesn't start:** the previous one is kept next to it, comes back within about a minute and a half, and the broken version is not tried again.

## Using it

| Action | What it does |
| --- | --- |
| Round button | Start / stop (resumes your last task) |
| Click the widget | Open / close today's list (Wide and Square) |
| Drag | Move it — position is remembered |
| Right-click | Start, resume, stop, refresh, change shape, settings, setup guide, exit |
| `Ctrl+Alt+E` | Start / stop from anywhere |
| Win+R, `Everhour` | Open the widget / bring it to the front |

## Files

| File | Purpose |
| --- | --- |
| `EverhourWidget.ps1` | The widget (generated from `src/`, don't edit it directly) |
| `src/` | The widget's source, in 25 parts |
| `tools/` | Build, release and signing-key backup |
| `Install Everhour Widget.cmd` | Installs for this user and starts it |
| `Start Everhour Widget.cmd` | Runs it from this folder |
| `Make Team Package.bat` | Makes a zip with your company's answers filled in |
| `Build Share Folder.bat` | Makes a plain zip to give to others |
| `Stop Widget.bat` | Closes it for this session |
| `Test Autostart Now.bat` | Proves it will start at login — no reboot needed |
| `Troubleshoot.bat` | Checks the PC, autostart and your token; writes `troubleshoot-log.txt` |
| `Uninstall Everhour Widget.bat` | Removes the widget from this PC (asks first; can keep your settings) |
| `assets/fonts/` | Open-source fonts (SIL OFL 1.1), loaded privately |

Settings and the encrypted token live in `%APPDATA%\EverhourWidget\config.json`; errors go to `error.log` in the same folder.

## Requirements

Windows 10 (2004 or later) or Windows 11, with Windows PowerShell 5.1 (built in).

## For developers

Edit the parts in `src/`, then:

```powershell
# Join src\*.ps1 into EverhourWidget.ps1 (-Check only compares)
powershell -NoProfile -ExecutionPolicy Bypass -File tools\build.ps1

# Draw sample images of every widget state, the edge strip and every settings page, then exit
powershell -NoProfile -ExecutionPolicy Bypass -File .\EverhourWidget.ps1 -RenderPreview .\preview

# Refresh the tour's pictures, the ones in this file, and assets\guide.html
powershell -NoProfile -ExecutionPolicy Bypass -File tools\build-guide.ps1

# Set the version, build, fingerprint and sign; then commit and push to main
powershell -NoProfile -ExecutionPolicy Bypass -File tools\release.ps1 -Version 9.10 -Notes "What changed"

# Before the push: would every widget accept the last commit? After it, with -Online: does GitHub serve it?
powershell -NoProfile -ExecutionPolicy Bypass -File tools\check-release.ps1
```

The repository's name, its `main` branch and its being public are part of the update address inside every installed widget: renaming it or making it private stops updates for everyone.

Releases are signed with a certificate in the maintainer's Windows certificate store. **Back it up** with `tools\Backup signing key.bat`: without that key no installed widget can ever be updated again.
