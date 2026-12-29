# Records the trailer's clips (tools/trailer_clips.gd) as MP4 files: each clip
# is staged and played by the tool under Godot's Movie Maker (a steady 60 fps
# with its sound, however slow the PC), cut to the clip's own frames and
# encoded with Blender (H.264 + AAC, 1920x1080).
#
#   powershell -ExecutionPolicy Bypass -File tools/trailer_clips.ps1                    # every clip
#   powershell -ExecutionPolicy Bypass -File tools/trailer_clips.ps1 -Clips hero,leap   # some
#   powershell -ExecutionPolicy Bypass -File tools/trailer_clips.ps1 -Out D:\clips -KeepFrames
#
# Clips land in captures\trailer (gitignored). About 2 to 4 minutes a clip,
# and up to 1 GB of PNG frames at a time in %TEMP%\golf_trailer_frames.
# Movie Maker records at the project's viewport size, which only a project
# setting changes: a temporary override.cfg (gitignored), removed afterwards.
# Other sessions launching the game during the recording also get that size.
# Paths: $env:GODOT and $env:BLENDER, else C:\Games\Godot and C:\games\Blender.
param(
	[string[]]$Clips = @(),
	[string]$Out = "",
	[string]$Size = "1920x1080",
	[switch]$KeepFrames
)

$root = Split-Path -Parent $PSScriptRoot
$godot = if ($env:GODOT) { $env:GODOT } else { "C:\Games\Godot\Godot_v4.7.2-stable_win64_console.exe" }
$blender = if ($env:BLENDER) { $env:BLENDER } else { "C:\games\Blender\blender.exe" }
if (-not (Test-Path $godot)) { Write-Host "Godot not found at $godot (set `$env:GODOT)"; exit 1 }
if (-not (Test-Path $blender)) { Write-Host "Blender not found at $blender (set `$env:BLENDER)"; exit 1 }
if ($Out -eq "") { $Out = Join-Path $root "captures\trailer" }
New-Item -ItemType Directory -Force $Out | Out-Null
$work = Join-Path $env:TEMP "golf_trailer_frames"

$Clips = @($Clips | ForEach-Object { $_ -split "," } | Where-Object { $_ -ne "" })
if ($Clips.Count -eq 0) {
	$line = & $godot --headless --path $root -s res://tools/trailer_clips.gd -- --list | Where-Object { $_ -like "Clips: *" }
	$Clips = @(($line -replace "^Clips: ", "") -split ", ")
}

$w, $h = $Size -split "x"
$override = Join-Path $root "override.cfg"
if (Test-Path $override) { Write-Host "$override already exists; remove it first"; exit 1 }
# The HUD keeps the size it has in a window that big (the project's base width is 1152).
$scale = ([double]$w / 1152).ToString("0.####", [Globalization.CultureInfo]::InvariantCulture)
Set-Content -Encoding ascii $override "[display]`n`nwindow/size/viewport_width=$w`nwindow/size/viewport_height=$h`nwindow/stretch/scale=$scale`n"
$failed = @()
try {
	foreach ($clip in $Clips) {
		$dir = Join-Path $work $clip
		if (Test-Path $dir) { Remove-Item -Recurse -Force $dir }
		New-Item -ItemType Directory -Force $dir | Out-Null
		$mark = Join-Path $dir "mark.json"
		Write-Host "Recording $clip"
		& $godot --path $root --fixed-fps 60 --position 6000,3000 --write-movie (Join-Path $dir "f.png") `
			-s res://tools/trailer_clips.gd -- --desktop "--clip=$clip" "--mark=$mark" |
			Where-Object { $_ -match "^\s+\d+\.\d+ s: |^CLIP |REFUSED|SCRIPT ERROR|FATAL" } | ForEach-Object { Write-Host "  $_" }
		if (-not (Test-Path $mark)) { Write-Host "  $clip did not finish"; $failed += $clip; continue }
		$m = Get-Content $mark -Raw | ConvertFrom-Json
		$mp4 = Join-Path $Out "$clip.mp4"
		& $blender -b --factory-startup -P (Join-Path $PSScriptRoot "trailer_encode.py") -- $dir $m.start $m.end $mp4 $w $h |
			Where-Object { $_ -match "^Wrote |^Missing |Error" } | ForEach-Object { Write-Host "  $_" }
		if (-not (Test-Path $mp4)) { Write-Host "  $clip was not encoded"; $failed += $clip; continue }
		Copy-Item $mark (Join-Path $Out "$clip.json") -Force
		if (-not $KeepFrames) { Remove-Item -Recurse -Force $dir }
	}
} finally {
	Remove-Item $override -ErrorAction SilentlyContinue
}
if ($failed.Count -gt 0) { Write-Host ("Failed: " + ($failed -join ", ")); exit 1 }
Write-Host "Clips are in $Out"
