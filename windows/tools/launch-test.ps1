# Opens Cadence the way a person does and checks that something shows up.
# Usage: launch-test.ps1 <Cadence.exe> <folder for screenshots> [an older Cadence.exe]
param([string]$Exe, [string]$Out, [string]$Old)
$ErrorActionPreference = "Stop"
New-Item -ItemType Directory -Force $Out | Out-Null
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type @"
using System; using System.Text; using System.Runtime.InteropServices; using System.Collections.Generic;
public static class Win {
  delegate bool Cb(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] static extern bool EnumWindows(Cb cb, IntPtr l);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out int pid);
  public static string Visible(int pid) { var r = new List<string>(); EnumWindows((h, l) => { int p; GetWindowThreadProcessId(h, out p);
    if (p == pid && IsWindowVisible(h)) { var s = new StringBuilder(200); GetWindowText(h, s, 200); r.Add("[" + s + "]"); } return true; }, IntPtr.Zero); return string.Join(" ", r); }
}
"@
$script:fails = 0
function Check($name, $ok, $detail) {
  $line = "$(if ($ok) { 'PASS' } else { 'FAIL' })  $name  $detail"
  Add-Content "$Out/launch.txt" $line; Write-Host $line
  if (-not $ok) { $script:fails++; Write-Host "::error::$line" }
}
function Shot($name) {
  $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
  $bmp = New-Object System.Drawing.Bitmap $b.Width, $b.Height
  [System.Drawing.Graphics]::FromImage($bmp).CopyFromScreen(0, 0, 0, 0, $bmp.Size)
  $bmp.Save((Join-Path (Resolve-Path $Out) "$name.png"))
}
function WaitFor($app, $title, $seconds = 20) {
  for ($i = 0; $i -lt $seconds * 2; $i++) {
    if (-not $app.HasExited -and [Win]::Visible($app.Id).Contains("[$title]")) { return $true }
    Start-Sleep -Milliseconds 500
  }
  return $false
}
$Exe = Resolve-Path $Exe
$settings = "$env:APPDATA\Cadence\settings.json"
function Settings($json) { New-Item -ItemType Directory -Force (Split-Path $settings) | Out-Null; Set-Content $settings $json }
(New-Object -ComObject Shell.Application).MinimizeAll()
# Nobody touches this machine, so it always counts as "away"; test that part last.
Settings '{ "AwayScreen": false }'

if ($Old) { $o = Start-Process (Resolve-Path $Old) -PassThru; Start-Sleep 8 }
$app = Start-Process $Exe -PassThru
$ok = WaitFor $app "Cadence"; Start-Sleep 2; Shot "1-opened"
Check "Opening Cadence shows its window" $ok ([Win]::Visible($app.Id))
if ($Old) { Check "It replaces an older copy that was still running" $o.HasExited "" }

$app.Refresh(); $app.CloseMainWindow() | Out-Null; Start-Sleep 2
Check "Closing the window keeps it running" (-not $app.HasExited -and -not [Win]::Visible($app.Id).Contains("[Cadence]")) ""
$second = Start-Process $Exe -PassThru
Check "Opening it again brings the window back" (WaitFor $app "Cadence") ""
Start-Sleep 1; Check "Only one copy runs" $second.HasExited ""

$player = Start-Process $Exe "--fake-player" -PassThru
Start-Sleep 10; Shot "2-song-in-window"
$app.Refresh(); $app.CloseMainWindow() | Out-Null
$ok = WaitFor $app "Cadence lyrics" 30; Start-Sleep 3; Shot "3-song-on-desktop"
Check "Lyrics appear on the desktop when a song plays" $ok ([Win]::Visible($app.Id))

Stop-Process $app; Start-Sleep 1
Settings '{ "AwayScreen": true }'
$app = Start-Process $Exe "--background" -PassThru
Start-Sleep 12; Shot "4-away"
Check "The Away screen fills in when nobody is there" ([Win]::Visible($app.Id).Contains("[Cadence]")) ([Win]::Visible($app.Id))

Stop-Process $app, $player -ErrorAction SilentlyContinue
$log = Get-Content "$env:LOCALAPPDATA\Cadence\cadence.log"
$log | Set-Content "$Out/cadence.log"; $log | Write-Host
Check "No errors in the log" (-not ($log -match "unexpected error|couldn't start")) ""
exit $(if ($script:fails) { 1 } else { 0 })
