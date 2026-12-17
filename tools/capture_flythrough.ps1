# Records a scripted camera pass over one hole with Godot's Movie Maker
# (CAPTURE.md). The game runs in a window at a fixed 60 fps, the capture kit
# hides the HUD, flies from behind the tee to high over the cup, and quits.
#
#   powershell -ExecutionPolicy Bypass -File tools/capture_flythrough.ps1
#   powershell -ExecutionPolicy Bypass -File tools/capture_flythrough.ps1 -Hole res://holes/crypt_sampler.json -Seconds 12
#   powershell -ExecutionPolicy Bypass -File tools/capture_flythrough.ps1 -Out C:\clips\pass.avi -Size 3840x2160
#
# Other sessions launching the game during the recording also get that size.
# .avi is MJPEG (big, any editor reads it). Give -Out a .png path for a
# numbered PNG sequence (lossless). Godot path: $env:GODOT, else C:\Games\Godot.
param(
	[string]$Hole = "res://holes/crypt_sampler.json",
	[int]$Seconds = 10,
	[string]$Out = "",
	[string]$Size = "1920x1080"
)

$root = Split-Path -Parent $PSScriptRoot
$godot = if ($env:GODOT) { $env:GODOT } else { "C:\Games\Godot\Godot_v4.7.2-stable_win64_console.exe" }
if (-not (Test-Path $godot)) { Write-Host "Godot not found at $godot (set `$env:GODOT)"; exit 1 }
if ($Out -eq "") {
	$dir = Join-Path $env:APPDATA "Godot\app_userdata\Golf\captures"
	New-Item -ItemType Directory -Force $dir | Out-Null
	$name = [IO.Path]::GetFileNameWithoutExtension($Hole)
	$Out = Join-Path $dir ("fly_{0}_{1}.avi" -f $name, (Get-Date -Format "yyyy-MM-dd_HH-mm-ss"))
}
# Movie Maker records at the project's viewport size, which only a project
# setting changes: a temporary override.cfg (gitignored), removed afterwards.
$w, $h = $Size -split "x"
$override = Join-Path $root "override.cfg"
if (Test-Path $override) { Write-Host "$override already exists; remove it first"; exit 1 }
Set-Content -Encoding ascii $override "[display]`n`nwindow/size/viewport_width=$w`nwindow/size/viewport_height=$h`n"
try {
	Write-Host "Recording $Hole for $Seconds s at $Size to $Out"
	& $godot --path $root --write-movie $Out --fixed-fps 60 -- --desktop "--hole=$Hole" "--capture-fly=$Seconds"
} finally {
	Remove-Item $override -ErrorAction SilentlyContinue
}
Write-Host "Saved $Out"
