# Builds the standalone Quest APK (debug) and optionally installs it on a headset over USB.
#
#   powershell -ExecutionPolicy Bypass -File tools/export_quest.ps1            # build builds/quest/golf_dungeon.apk
#   powershell -ExecutionPolicy Bypass -File tools/export_quest.ps1 -Install   # build, install and start on the Quest
#   powershell -ExecutionPolicy Bypass -File tools/export_quest.ps1 -Install -NoBuild
#   powershell -ExecutionPolicy Bypass -File tools/export_quest.ps1 -Release -Install   # release template, closer to real perf
#
# -Release signs with the debug keystore too (fine for sideloading, not for a store upload).
#
# The build runs on a copy of the project in builds/quest_src, so the open editor is never
# touched. In the copy the godot_ai plugin, its _mcp_game_helper autoload and the dev folders
# (tests, tools, docs) are removed; the "Meta Quest" preset also filters them out.
# Needs the C:\Android setup (JDK 17, SDK, debug keystore, self-contained Godot with export
# templates; see HANDOVER.md "Quest build"). The first Gradle build needs internet.
param(
	[switch]$Install,
	[switch]$NoBuild,
	[switch]$Release
)

$ErrorActionPreference = "Continue"
$root = Split-Path -Parent $PSScriptRoot
# A self-contained Godot copy (._sc_ file, own editor_data with the export templates and the
# JDK, SDK and keystore paths), so builds never depend on or rewrite the editor's AppData settings.
$godot = if ($env:GODOT_QUEST) { $env:GODOT_QUEST } else { "C:\Android\godot\Godot_v4.7.2-stable_win64_console.exe" }
$apk = Join-Path $root ("builds\quest\golf_dungeon" + $(if ($Release) { "_release" } else { "" }) + ".apk")
$src = Join-Path $root "builds\quest_src"
$sdk = if ($env:ANDROID_HOME) { $env:ANDROID_HOME } else { "C:\Android\Sdk" }
$adb = Join-Path $sdk "platform-tools\adb.exe"
$package = "com.craunva.golfdungeon"

function Stop-Build([string]$why) { Write-Host "FAILED: $why"; exit 1 }

if (-not $NoBuild) {
	if (-not (Test-Path $godot)) { Stop-Build "Godot not found at $godot (set `$env:GODOT)" }
	$proj = Get-Content (Join-Path $root "project.godot") -Raw
	if ($proj -notmatch "(?m)^quality/shadow_splits\.android=2") {
		Stop-Build "project.godot lost golf/quality/shadow_splits.android=2 (the editor can drop it on save); put it back first"
	}

	Write-Host "Copying project to $src ..."
	# /MIR keeps the copy's .godot import cache between builds, so only changed files reimport.
	robocopy $root $src /MIR /NFL /NDL /NJH /NJS /NP /XD (Join-Path $root "builds") (Join-Path $root ".git") (Join-Path $root "addons\godot_ai") (Join-Path $root "addons\godot_mcp") (Join-Path $root "tests") (Join-Path $root "tools") (Join-Path $root "docs") (Join-Path $root "android") /XF "*.tmp" | Out-Null
	if ($LASTEXITCODE -ge 8) { Stop-Build "robocopy failed ($LASTEXITCODE)" }

	# Strip godot_ai from the copy's project.godot: its autoload and its editor plugin entry.
	$p = Join-Path $src "project.godot"
	$text = Get-Content $p -Raw
	$text = $text -replace '(?m)^_mcp_game_helper=.*\r?\n', ''
	$text = $text -replace ',\s*"res://addons/godot_ai/plugin.cfg"', '' -replace '"res://addons/godot_ai/plugin.cfg",\s*', ''
	[IO.File]::WriteAllText($p, $text)
	if ((Get-Content $p -Raw) -match "godot_ai") { Stop-Build "godot_ai is still named in the copy's project.godot" }

	$logDir = Join-Path $root "builds\quest"
	New-Item -ItemType Directory -Force $logDir | Out-Null
	$log = Join-Path $logDir "export.log"

	Write-Host "Importing ..."
	& $godot --headless --path $src --import 2>&1 | ForEach-Object { "$_" } | Out-File -Encoding utf8 $log
	if (-not (Test-Path (Join-Path $src "android\build"))) {
		# What Project > Install Android Build Template does: unpack android_source.zip into
		# android/build, hide it from the importer and stamp the template version.
		Write-Host "Installing the Android build template ..."
		$templates = Join-Path (Split-Path -Parent $godot) "editor_data\export_templates\4.7.2.stable"
		$zip = Join-Path $templates "android_source.zip"
		if (-not (Test-Path $zip)) { Stop-Build "no android_source.zip in $templates" }
		Expand-Archive $zip -DestinationPath (Join-Path $src "android\build") -Force
		Set-Content -NoNewline -Encoding ascii (Join-Path $src "android\build\.gdignore") ""
		Set-Content -NoNewline -Encoding ascii (Join-Path $src "android\.build_version") (Get-Content (Join-Path $templates "version.txt") -Raw).Trim()
	}
	Write-Host "Exporting (first Gradle build downloads dependencies and takes a few minutes) ..."
	if (Test-Path $apk) { Remove-Item $apk }
	# No Gradle daemon: a daemon left running keeps the output pipe open and the script never returns.
	$env:GRADLE_OPTS = "-Dorg.gradle.daemon=false"
	$mode = "--export-debug"
	if ($Release) {
		$mode = "--export-release"
		$env:GODOT_ANDROID_KEYSTORE_RELEASE_PATH = "C:\Android\debug.keystore"
		$env:GODOT_ANDROID_KEYSTORE_RELEASE_USER = "androiddebugkey"
		$env:GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD = "android"
	}
	& $godot --headless --path $src $mode "Meta Quest" $apk 2>&1 | ForEach-Object { "$_" } | Out-File -Append -Encoding utf8 $log
	if (-not (Test-Path $apk)) {
		Get-Content $log -Tail 40
		Stop-Build "no APK made; full log in $log"
	}
	Write-Host ("Built {0} ({1:N0} MB)" -f $apk, ((Get-Item $apk).Length / 1MB))
}

if ($Install) {
	if (-not (Test-Path $adb)) { Stop-Build "adb not found at $adb" }
	$devices = & $adb devices | Select-String "\tdevice$"
	if (-not $devices) { Stop-Build "no headset over adb: plug in the Quest, put it on and allow USB debugging" }
	Write-Host "Installing on the headset ..."
	& $adb install -r $apk
	if ($LASTEXITCODE -ne 0) { Stop-Build "adb install failed" }
	& $adb shell am force-stop $package
	& $adb shell monkey -p $package -c android.intent.category.LAUNCHER 1 | Out-Null
	Write-Host "Started. Put the headset on. Logs: $adb logcat -s godot"
}
