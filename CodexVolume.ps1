<#
.SYNOPSIS
    Control the volume of the Codex desktop app's notification chime on Windows.

.DESCRIPTION
    On Windows, the Codex desktop app does not play its notification sound itself.
    For every chime it starts a hidden, short-lived powershell.exe that plays
    codex-notification.wav and exits about a second later. That is why the sound
    only flashes in the Volume Mixer (as "Windows PowerShell") and cannot be
    adjusted there in time.

    Windows remembers per-app volume by executable. This tool briefly starts the
    same powershell.exe that Codex uses, plays silence through it, sets the volume
    of that audio session while it is open, and Windows stores that level. Every
    later Codex chime then plays at the level you chose.

    Side effect: the saved level applies to any sound played by Windows PowerShell
    5.1 (powershell.exe). Normal PowerShell scripts rarely play sound.

.EXAMPLE
    .\CodexVolume.ps1                 # opens a small window with a slider
.EXAMPLE
    .\CodexVolume.ps1 -Volume 20      # set the Codex chime to 20 %
.EXAMPLE
    .\CodexVolume.ps1 -Mute           # silence the chime completely
.EXAMPLE
    .\CodexVolume.ps1 -Unmute -Volume 35
.EXAMPLE
    .\CodexVolume.ps1 -Test           # play the Codex chime at the current level
.EXAMPLE
    .\CodexVolume.ps1 -Status         # show the saved level
.EXAMPLE
    .\CodexVolume.ps1 -Reset          # back to 100 %, unmuted
.EXAMPLE
    .\CodexVolume.ps1 -Watch -Volume 20   # keep forcing 20 % on every Codex chime
#>
[CmdletBinding()]
param(
    [ValidateRange(0, 100)]
    [int]$Volume = -1,
    [switch]$Mute,
    [switch]$Unmute,
    [switch]$Test,
    [switch]$Status,
    [switch]$Reset,
    [switch]$Watch
)

$ErrorActionPreference = 'Stop'

# ---------------------------------------------------------------------------
# Core Audio interop (per-app audio sessions)
# ---------------------------------------------------------------------------
if (-not ('CodexVolume.Audio' -as [type])) {
Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Threading;

namespace CodexVolume {

[ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")]
class MMDeviceEnumeratorCom { }

[ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IMMDeviceEnumerator {
    [PreserveSig] int EnumAudioEndpoints(int dataFlow, int stateMask, out IMMDeviceCollection devices);
    [PreserveSig] int GetDefaultAudioEndpoint(int dataFlow, int role, out IMMDevice device);
}

[ComImport, Guid("0BD7A1BE-7A1A-44DB-8397-CC5392387B5E"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IMMDeviceCollection {
    [PreserveSig] int GetCount(out uint count);
    [PreserveSig] int Item(uint index, out IMMDevice device);
}

[ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IMMDevice {
    [PreserveSig] int Activate(ref Guid iid, int clsCtx, IntPtr activationParams,
                               [MarshalAs(UnmanagedType.IUnknown)] out object iface);
}

[ComImport, Guid("77AA99A0-1BD6-484F-8BC7-2C654C9A9B6F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IAudioSessionManager2 {
    [PreserveSig] int GetAudioSessionControl(IntPtr groupingParam, int flags, out IntPtr ctl);
    [PreserveSig] int GetSimpleAudioVolume(IntPtr groupingParam, int flags, out IntPtr vol);
    [PreserveSig] int GetSessionEnumerator(out IAudioSessionEnumerator sessionEnum);
}

[ComImport, Guid("E2F5BB11-0570-40CA-ACDD-3AA01277DEE8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IAudioSessionEnumerator {
    [PreserveSig] int GetCount(out int count);
    [PreserveSig] int GetSession(int index, out IAudioSessionControl2 session);
}

[ComImport, Guid("bfb7ff88-7239-4fc9-8fa2-07c950be9c6d"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IAudioSessionControl2 {
    [PreserveSig] int GetState(out int state);
    [PreserveSig] int GetDisplayName([MarshalAs(UnmanagedType.LPWStr)] out string name);
    [PreserveSig] int SetDisplayName([MarshalAs(UnmanagedType.LPWStr)] string name, ref Guid ctx);
    [PreserveSig] int GetIconPath([MarshalAs(UnmanagedType.LPWStr)] out string path);
    [PreserveSig] int SetIconPath([MarshalAs(UnmanagedType.LPWStr)] string path, ref Guid ctx);
    [PreserveSig] int GetGroupingParam(out Guid param);
    [PreserveSig] int SetGroupingParam(ref Guid param, ref Guid ctx);
    [PreserveSig] int RegisterAudioSessionNotification(IntPtr client);
    [PreserveSig] int UnregisterAudioSessionNotification(IntPtr client);
    [PreserveSig] int GetSessionIdentifier([MarshalAs(UnmanagedType.LPWStr)] out string id);
    [PreserveSig] int GetSessionInstanceIdentifier([MarshalAs(UnmanagedType.LPWStr)] out string id);
    [PreserveSig] int GetProcessId(out uint pid);
}

[ComImport, Guid("87CE5498-68D6-44E5-9215-6F45C23E0DE2"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface ISimpleAudioVolume {
    [PreserveSig] int SetMasterVolume(float level, ref Guid ctx);
    [PreserveSig] int GetMasterVolume(out float level);
    [PreserveSig] int SetMute([MarshalAs(UnmanagedType.Bool)] bool mute, ref Guid ctx);
    [PreserveSig] int GetMute([MarshalAs(UnmanagedType.Bool)] out bool mute);
}

[ComImport, Guid("1C158861-B533-4B30-B1CF-E853E51C59B8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IChannelAudioVolume {
    [PreserveSig] int GetChannelCount(out uint count);
    [PreserveSig] int SetChannelVolume(uint index, float level, ref Guid ctx);
    [PreserveSig] int GetChannelVolume(uint index, out float level);
}

// One session's volume. Some systems refuse ISimpleAudioVolume on sessions of other
// processes but allow IChannelAudioVolume, so fall back to setting every channel.
class SessionVolume {
    ISimpleAudioVolume simple;
    IChannelAudioVolume channels;
    public SessionVolume(object session) {
        simple = session as ISimpleAudioVolume;
        if (simple == null) channels = session as IChannelAudioVolume;
    }
    public bool Usable { get { return simple != null || channels != null; } }
    public float Get() {
        float v = 0;
        if (simple != null) { simple.GetMasterVolume(out v); return v; }
        uint n; channels.GetChannelCount(out n);
        for (uint i = 0; i < n; i++) { float c; channels.GetChannelVolume(i, out c); if (c > v) v = c; }
        return v;
    }
    public bool Muted() {
        if (simple != null) { bool m; simple.GetMute(out m); return m; }
        return false;
    }
    public void Set(float level) {
        Guid ctx = Guid.Empty;
        if (simple != null) { simple.SetMasterVolume(level, ref ctx); return; }
        uint n; channels.GetChannelCount(out n);
        for (uint i = 0; i < n; i++) channels.SetChannelVolume(i, level, ref ctx);
    }
    // Returns false if mute is not available (channel fallback); caller then uses level 0.
    public bool SetMute(bool mute) {
        Guid ctx = Guid.Empty;
        if (simple == null) return false;
        simple.SetMute(mute, ref ctx); return true;
    }
}

public class SessionInfo {
    public int ProcessId;
    public string DisplayName;
    public float Volume;
    public bool Muted;
    public int State;
}

public static class Audio {
    const int eRender = 0;
    const int DEVICE_STATE_ACTIVE = 1;
    const int CLSCTX_ALL = 23;

    static IEnumerable<KeyValuePair<IAudioSessionControl2, SessionVolume>> Sessions() {
        var result = new List<KeyValuePair<IAudioSessionControl2, SessionVolume>>();
        var enumerator = (IMMDeviceEnumerator)(new MMDeviceEnumeratorCom());
        IMMDeviceCollection devices;
        if (enumerator.EnumAudioEndpoints(eRender, DEVICE_STATE_ACTIVE, out devices) != 0) return result;
        uint count; devices.GetCount(out count);
        Guid iid = typeof(IAudioSessionManager2).GUID;
        for (uint d = 0; d < count; d++) {
            IMMDevice device;
            if (devices.Item(d, out device) != 0) continue;
            object o;
            if (device.Activate(ref iid, CLSCTX_ALL, IntPtr.Zero, out o) != 0) continue;
            var mgr = (IAudioSessionManager2)o;
            IAudioSessionEnumerator se;
            if (mgr.GetSessionEnumerator(out se) != 0) continue;
            int n; se.GetCount(out n);
            for (int i = 0; i < n; i++) {
                IAudioSessionControl2 ctl;
                if (se.GetSession(i, out ctl) != 0 || ctl == null) continue;
                var vol = new SessionVolume(ctl);
                if (vol.Usable) result.Add(new KeyValuePair<IAudioSessionControl2, SessionVolume>(ctl, vol));
            }
        }
        return result;
    }
    // Run audio work on an MTA thread: PowerShell and WinForms are STA, and Core Audio
    // session objects behave most consistently from MTA.
    static T Mta<T>(Func<T> work) {
        T result = default(T); Exception error = null;
        var t = new Thread(() => { try { result = work(); } catch (Exception e) { error = e; } });
        t.SetApartmentState(ApartmentState.MTA);
        t.Start(); t.Join();
        if (error != null) throw error;
        return result;
    }

    public static List<SessionInfo> List() { return Mta(() => ListCore()); }

    static List<SessionInfo> ListCore() {
        var list = new List<SessionInfo>();
        foreach (var kv in Sessions()) {
            var s = new SessionInfo();
            uint pid; kv.Key.GetProcessId(out pid); s.ProcessId = (int)pid;
            string name; kv.Key.GetDisplayName(out name); s.DisplayName = name;
            int st; kv.Key.GetState(out st); s.State = st;
            s.Volume = kv.Value.Get();
            s.Muted = kv.Value.Muted();
            list.Add(s);
        }
        return list;
    }

    // volume < 0 leaves volume alone; mute < 0 leaves mute alone. Returns number of sessions changed.
    public static int SetForPid(int pid, float volume, int mute) { return Mta(() => SetCore(pid, volume, mute)); }

    static int SetCore(int pid, float volume, int mute) {
        int changed = 0;
        foreach (var kv in Sessions()) {
            uint p; kv.Key.GetProcessId(out p);
            if ((int)p != pid) continue;
            if (volume >= 0) kv.Value.Set(Math.Min(1f, volume));
            if (mute >= 0 && !kv.Value.SetMute(mute == 1) && mute == 1) kv.Value.Set(0f);
            changed++;
        }
        return changed;
    }

    // Waits until the process opens an audio session, then applies the settings.
    public static bool WaitAndSet(int pid, float volume, int mute, int timeoutMs) {
        var start = Environment.TickCount;
        while (Environment.TickCount - start < timeoutMs) {
            if (SetForPid(pid, volume, mute) > 0) return true;
            Thread.Sleep(15);
        }
        return false;
    }

    // Waits for the session and returns its level (0..1); -1 if none appeared. muted is set as well.
    public static float WaitAndGet(int pid, int timeoutMs, out bool muted) {
        muted = false;
        var start = Environment.TickCount;
        while (Environment.TickCount - start < timeoutMs) {
            foreach (var s in List()) {
                if (s.ProcessId != pid) continue;
                muted = s.Muted;
                return s.Volume;
            }
            Thread.Sleep(15);
        }
        return -1;
    }
}
}
'@
}

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

# The same powershell.exe Codex launches ("powershell.exe" from a 64-bit app = System32).
function Get-HostPowerShellPath {
    $sysnative = Join-Path $env:SystemRoot 'Sysnative\WindowsPowerShell\v1.0\powershell.exe'
    if (-not [Environment]::Is64BitProcess -and (Test-Path $sysnative)) { return $sysnative }
    return (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe')
}

function Get-CodexSoundFile {
    $pkg = Get-AppxPackage -Name 'OpenAI.Codex' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($pkg) {
        $wav = Join-Path $pkg.InstallLocation 'app\resources\codex-notification.wav'
        if (Test-Path $wav) { return $wav }
    }
    $running = Get-Process -Name ChatGPT -ErrorAction SilentlyContinue |
        Where-Object { $_.Path -match 'OpenAI\.Codex' } | Select-Object -First 1
    if ($running) {
        $wav = Join-Path (Split-Path $running.Path) 'resources\codex-notification.wav'
        if (Test-Path $wav) { return $wav }
    }
    return $null
}

# A short silent WAV, so the session can be adjusted without an audible blast.
function Get-SilentWav {
    $path = Join-Path $env:TEMP 'codexvolume-silence.wav'
    if (Test-Path $path) { return $path }
    $rate = 44100; $seconds = 2; $dataLen = $rate * 2 * $seconds
    $ms = New-Object IO.MemoryStream
    $w = New-Object IO.BinaryWriter $ms
    $w.Write([Text.Encoding]::ASCII.GetBytes('RIFF')); $w.Write([int](36 + $dataLen))
    $w.Write([Text.Encoding]::ASCII.GetBytes('WAVEfmt ')); $w.Write([int]16)
    $w.Write([int16]1); $w.Write([int16]1); $w.Write([int]$rate); $w.Write([int]($rate * 2))
    $w.Write([int16]2); $w.Write([int16]16)
    $w.Write([Text.Encoding]::ASCII.GetBytes('data')); $w.Write([int]$dataLen)
    $w.Write((New-Object byte[] $dataLen))
    $w.Flush()
    [IO.File]::WriteAllBytes($path, $ms.ToArray())
    $w.Dispose()
    return $path
}

# Starts a hidden powershell.exe that plays a WAV, exactly like Codex does.
function Start-WavPlayer([string]$wav) {
    $cmd = "[System.Media.SoundPlayer]::new('$($wav.Replace("'", "''"))').PlaySync()"
    $enc = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($cmd))
    Start-Process -FilePath (Get-HostPowerShellPath) -WindowStyle Hidden -PassThru `
        -ArgumentList '-NoLogo', '-NoProfile', '-NonInteractive', '-EncodedCommand', $enc
}

# Sets and saves the level used for Codex chimes. $level 0..100 or -1; $mute 1/0/-1.
function Set-CodexChime([int]$level, [int]$mute) {
    $p = Start-WavPlayer (Get-SilentWav)
    try {
        $vol = if ($level -ge 0) { [float]($level / 100.0) } else { [float]-1 }
        $ok = [CodexVolume.Audio]::WaitAndSet($p.Id, $vol, $mute, 4000)
        if (-not $ok) { throw 'No audio session appeared. Is a speaker or headphone output enabled?' }
        Start-Sleep -Milliseconds 300   # let Windows store the new level
    } finally {
        if (-not $p.HasExited) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
    }
}

function Get-CodexChime {
    $p = Start-WavPlayer (Get-SilentWav)
    try {
        $muted = $false
        $v = [CodexVolume.Audio]::WaitAndGet($p.Id, 4000, [ref]$muted)
        if ($v -lt 0) { throw 'No audio session appeared. Is a speaker or headphone output enabled?' }
        [pscustomobject]@{ Volume = [int][Math]::Round($v * 100); Muted = $muted }
    } finally {
        if (-not $p.HasExited) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
    }
}

function Invoke-CodexChimeTest {
    $wav = Get-CodexSoundFile
    if (-not $wav) { throw 'Codex desktop app not found, so its sound file could not be located.' }
    $p = Start-WavPlayer $wav
    $p.WaitForExit(5000) | Out-Null
}

# Keeps forcing a level onto every powershell.exe started by the Codex app.
function Start-CodexWatch([int]$level, [int]$mute) {
    $vol = if ($level -ge 0) { [float]($level / 100.0) } else { [float]-1 }
    $seen = @{}
    Write-Host "Watching for Codex chimes (level $level %, mute $mute). Press Ctrl+C to stop."
    while ($true) {
        foreach ($s in [CodexVolume.Audio]::List()) {
            $id = $s.ProcessId
            if ($id -eq 0 -or $seen.ContainsKey($id)) { continue }
            $seen[$id] = $false
            $proc = Get-CimInstance Win32_Process -Filter "ProcessId=$id" -ErrorAction SilentlyContinue
            if (-not $proc -or $proc.Name -ne 'powershell.exe') { continue }
            $parent = Get-CimInstance Win32_Process -Filter "ProcessId=$($proc.ParentProcessId)" -ErrorAction SilentlyContinue
            if ($parent -and $parent.ExecutablePath -match 'OpenAI\.Codex') {
                [CodexVolume.Audio]::SetForPid($id, $vol, $mute) | Out-Null
                $seen[$id] = $true
                Write-Host ("{0:HH:mm:ss}  Codex chime (pid {1}) set to {2} %" -f (Get-Date), $id, $level)
            }
        }
        if ($seen.Count -gt 500) { $seen.Clear() }
        Start-Sleep -Milliseconds 40
    }
}

# ---------------------------------------------------------------------------
# Small window with a slider
# ---------------------------------------------------------------------------
function Show-CodexVolumeWindow {
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    [System.Windows.Forms.Application]::EnableVisualStyles()

    $form = New-Object System.Windows.Forms.Form
    $form.Text = 'Codex notification volume'
    $form.Size = New-Object System.Drawing.Size(400, 230)
    $form.FormBorderStyle = 'FixedDialog'; $form.MaximizeBox = $false
    $form.StartPosition = 'CenterScreen'
    $form.Font = New-Object System.Drawing.Font('Segoe UI', 9)
    $iconPath = Join-Path $PSScriptRoot 'assets\icon.ico'
    if ($PSScriptRoot -and (Test-Path $iconPath)) { $form.Icon = New-Object System.Drawing.Icon $iconPath }

    $title = New-Object System.Windows.Forms.Label
    $title.Text = 'Volume of the Codex notification chime'
    $title.Location = '16,14'; $title.AutoSize = $true
    $form.Controls.Add($title)

    $slider = New-Object System.Windows.Forms.TrackBar
    $slider.Minimum = 0; $slider.Maximum = 100; $slider.TickFrequency = 10
    $slider.SmallChange = 5; $slider.LargeChange = 10
    $slider.Location = '12,40'; $slider.Width = 300
    $form.Controls.Add($slider)

    $value = New-Object System.Windows.Forms.Label
    $value.Location = '320,44'; $value.AutoSize = $true
    $value.Font = New-Object System.Drawing.Font('Segoe UI', 11, [System.Drawing.FontStyle]::Bold)
    $form.Controls.Add($value)
    $slider.Add_ValueChanged({ $value.Text = "$($slider.Value) %" })

    $muteBox = New-Object System.Windows.Forms.CheckBox
    $muteBox.Text = 'Mute the chime'
    $muteBox.Location = '18,92'; $muteBox.AutoSize = $true
    $form.Controls.Add($muteBox)

    $apply = New-Object System.Windows.Forms.Button
    $apply.Text = 'Apply'; $apply.Location = '16,124'; $apply.Width = 110
    $form.Controls.Add($apply)

    $test = New-Object System.Windows.Forms.Button
    $test.Text = 'Apply && test';$test.Location = '136,124'; $test.Width = 110
    $form.Controls.Add($test)

    $reset = New-Object System.Windows.Forms.Button
    $reset.Text = 'Reset'; $reset.Location = '256,124'; $reset.Width = 110
    $form.Controls.Add($reset)

    $status = New-Object System.Windows.Forms.Label
    $status.Location = '16,162'; $status.Size = New-Object System.Drawing.Size(360, 20)
    $status.ForeColor = [System.Drawing.Color]::DimGray
    $form.Controls.Add($status)

    $run = {
        param($action, $message)
        $form.UseWaitCursor = $true; $form.Enabled = $false
        try { & $action; $status.Text = $message }
        catch { $status.Text = "Error: $($_.Exception.Message)" }
        finally { $form.Enabled = $true; $form.UseWaitCursor = $false }
    }

    $apply.Add_Click({
        & $run { Set-CodexChime $slider.Value ([int]$muteBox.Checked) } `
            ("Saved: {0} %{1}" -f $slider.Value, $(if ($muteBox.Checked) { ', muted' } else { '' }))
    })
    # Test saves the slider's level first, so what you hear is what you picked.
    $test.Add_Click({
        & $run { Set-CodexChime $slider.Value ([int]$muteBox.Checked); Invoke-CodexChimeTest } `
            ("Saved and played at {0} %{1}" -f $slider.Value, $(if ($muteBox.Checked) { ', muted' } else { '' }))
    })
    $reset.Add_Click({
        & $run { Set-CodexChime 100 0 } 'Reset to 100 %, unmuted.'
        $slider.Value = 100; $muteBox.Checked = $false
    })

    $form.Add_Shown({
        & $run {
            $cur = Get-CodexChime
            $slider.Value = $cur.Volume; $muteBox.Checked = $cur.Muted
        } 'Loaded the current level.'
        $value.Text = "$($slider.Value) %"
    })
    [void]$form.ShowDialog()
}

# ---------------------------------------------------------------------------
# Entry point
# ---------------------------------------------------------------------------
$muteArg = if ($Mute) { 1 } elseif ($Unmute) { 0 } else { -1 }
$anyAction = $Volume -ge 0 -or $Mute -or $Unmute -or $Test -or $Status -or $Reset -or $Watch

if (-not $anyAction) { Show-CodexVolumeWindow; return }

if ($Watch) {
    if ($Volume -lt 0 -and $muteArg -lt 0) { throw 'Use -Watch together with -Volume and/or -Mute.' }
    Start-CodexWatch $Volume $muteArg
    return
}

if ($Reset) {
    Set-CodexChime 100 0
    Write-Host 'Codex chime reset to 100 %, unmuted.'
} elseif ($Volume -ge 0 -or $muteArg -ge 0) {
    # Where real mute is unavailable, "mute" is stored as level 0; unmute then restores 100 %.
    if ($Unmute -and $Volume -lt 0 -and (Get-CodexChime).Volume -eq 0) { $Volume = 100 }
    Set-CodexChime $Volume $muteArg
    $cur = Get-CodexChime
    Write-Host ("Codex chime saved: {0} %{1}" -f $cur.Volume, $(if ($cur.Muted) { ', muted' } else { '' }))
}

if ($Status) {
    $cur = Get-CodexChime
    Write-Host ("Codex chime level: {0} %{1}" -f $cur.Volume, $(if ($cur.Muted) { ', muted' } else { '' }))
}

if ($Test) { Invoke-CodexChimeTest }
