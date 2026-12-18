<p align="center">
  <img src="assets/icon.png" width="112" alt="Codex Chime Volume Controller icon">
</p>

<h1 align="center">Codex Chime Volume Controller</h1>

<p align="center">
  Turn down, or mute, the notification chime of the <b>Codex desktop app on Windows</b>.<br>
  The Windows Volume Mixer can't adjust it in time, but this tool can.
</p>

<p align="center">
  <img src="assets/screenshot.png" alt="Codex Chime Volume Controller window">
</p>

---

## The problem

The Codex chime is often much louder than everything else on your PC, and you can't turn it
down in the **Volume Mixer**: by the time the chime appears there, it has already disappeared.

## Why it happens

On Windows, Codex doesn't play the notification sound itself. For each notification it starts a
hidden `powershell.exe` that plays `codex-notification.wav` and closes about a second later. In
the Volume Mixer the sound appears briefly as **"Windows PowerShell"** and then disappears, so
its slider is gone before you can reach it.

## How this tool fixes it

Windows remembers a separate volume level for each app. This tool:

1. starts the same `powershell.exe` that Codex uses,
2. plays a moment of **silence** through it, so you hear nothing,
3. sets that app's volume while it's open, and Windows saves the level.

Every Codex chime after that plays at the level you picked.

- Nothing keeps running in the background.
- The setting stays after a reboot.
- It doesn't change the Codex app.
- It doesn't need admin rights and installs nothing.

## Quick start

1. **Download** this repository (green **Code** button → **Download ZIP**) and unzip it.
2. Double-click **`CodexVolume.cmd`**.
3. Move the slider and click **Apply & test**. It saves the level and plays the Codex chime so
   you hear it right away.

> If Windows SmartScreen warns about a downloaded file, click **More info → Run anyway**, or
> right-click the files → **Properties** → tick **Unblock**.

## Command line

Run these from inside the unzipped folder:

```powershell
.\CodexVolume.cmd -Volume 20          # set the chime to 20 %
.\CodexVolume.cmd -Mute               # silence it
.\CodexVolume.cmd -Unmute -Volume 30  # unmute at 30 %
.\CodexVolume.cmd -Status             # show the saved level
.\CodexVolume.cmd -Test               # play the Codex chime at the saved level
.\CodexVolume.cmd -Reset              # back to 100 %, unmuted
.\CodexVolume.cmd -Watch -Volume 20   # keep forcing 20 % onto every chime as it plays
```

`-Watch` is optional. It's only needed if Windows forgets the saved level, which some audio
driver updates can cause. Press `Ctrl+C` to stop it.

## Good to know

- **It affects all Windows PowerShell sound.** The saved level applies to anything that plays
  sound through Windows PowerShell 5.1 (`powershell.exe`). Ordinary scripts almost never play
  sound. PowerShell 7 (`pwsh.exe`) is not affected.
- **If every level sounds the same,** something after Windows is evening out the volume.
  Common causes are *Loudness Equalization* or other sound enhancements, the Realtek / Dolby /
  DTS audio apps, or a receiver or soundbar with "night mode" / dynamic range compression.
  Turn those off and test again.
- **On some PCs mute is stored as 0 %.** Windows doesn't allow a true mute on some audio
  drivers, so the tool sets the level to 0 % instead. `-Unmute` then restores 100 % unless
  you give `-Volume`.
- **To undo everything:** run `.\CodexVolume.cmd -Reset`.

## Requirements

- Windows 10 or 11
- The built-in Windows PowerShell 5.1
- The Codex desktop app (only needed for the test sound)

## Files

| File | What it is |
|---|---|
| `CodexVolume.cmd` | Double-click launcher (runs the script without changing your execution policy) |
| `CodexVolume.ps1` | The tool: window, command-line options and Windows audio code |
| `assets/` | Icon and screenshot |

## Disclaimer

This is an independent community tool. It is not affiliated with or endorsed by OpenAI.
"Codex" is mentioned only to describe which app's sound this tool adjusts.

## License

[MIT](LICENSE)
