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
	robocopy $root $src /MIR /NFL /NDL /NJH /NJS /NP /XD (Join-Path $root "builds") (Join-Path $root ".git") (Join-Path $root "addons\godot_ai") (Join-Path $root "addons\godot_mcp") (Join-Path $root "tests") (Join-Path $root "tools") (Join-Path $root "docs") (Join-Path $root "android") (Join-Path $src "android") /XF "*.tmp" | Out-Null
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
	if (-not (Test-Path (Join-Path $src "android\build\build.gradle"))) {
		Remove-Item -Recurse -Force (Join-Path $src "android") -ErrorAction SilentlyContinue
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

	# Epic Online Services on Android (the EOSG README's manual steps; its export plugin only
	# handles desktop): the EOS SDK aar and the androidx libraries it needs, the login scheme
	# built from the client id, and loading + initialising libEOSSDK.so before Godot starts.
	$gradle = Join-Path $src "android\build\build.gradle"
	$g = Get-Content $gradle -Raw
	$clientId = ""
	$cred = Join-Path $src "eos_credentials.cfg"
	if (Test-Path $cred) {
		$m = Select-String -Path $cred -Pattern '^\s*client_id\s*=\s*"([^"]*)"' | Select-Object -First 1
		if ($m) { $clientId = $m.Matches[0].Groups[1].Value }
	}
	if (-not $clientId) { Write-Host "WARNING: no client_id in eos_credentials.cfg, online play won't sign in" }
	if ($g -notmatch "EOS SDK dependencies") {
		$deps = @"
dependencies {
    // EOS SDK dependencies (export_quest.ps1)
    implementation 'androidx.appcompat:appcompat:1.5.1'
    implementation 'androidx.constraintlayout:constraintlayout:2.1.4'
    implementation 'androidx.security:security-crypto:1.0.0'
    implementation 'androidx.browser:browser:1.4.0'
    implementation 'androidx.webkit:webkit:1.7.0'
    implementation files('../../addons/epic-online-services-godot/bin/android/eossdk-StaticSTDC-release.aar')

"@
		$g = ([regex]'(?m)^dependencies \{\r?\n').Replace($g, $deps.Replace("`r`n", "`n"), 1)
		$g = $g.Replace("        missingDimensionStrategy 'products', 'template'", "        missingDimensionStrategy 'products', 'template'`n`n        // EOS login scheme (export_quest.ps1)`n        resValue('string', 'eos_login_protocol_scheme', 'eos.' + 'EOS_CLIENT_ID'.toLowerCase())")
	}
	if ($g -notmatch "coreLibraryDesugaringEnabled") {
		# The EOS aar needs core library desugaring (its AAR metadata check fails the build otherwise).
		$g = $g.Replace("        targetCompatibility versions.javaVersion`n    }", "        targetCompatibility versions.javaVersion`n        coreLibraryDesugaringEnabled true`n    }")
		$g = $g.Replace("        targetCompatibility versions.javaVersion`r`n    }", "        targetCompatibility versions.javaVersion`r`n        coreLibraryDesugaringEnabled true`r`n    }")
		$g = $g.Replace("    // EOS SDK dependencies (export_quest.ps1)", "    // EOS SDK dependencies (export_quest.ps1)`n    coreLibraryDesugaring 'com.android.tools:desugar_jdk_libs:2.1.4'")
		if (-not ($g.Contains("coreLibraryDesugaringEnabled true") -and $g.Contains("desugar_jdk_libs"))) { Stop-Build "could not enable desugaring in build.gradle" }
	}
	$g = $g -replace "'eos\.' \+ '[^']*'\.toLowerCase\(\)", ("'eos.' + '" + $clientId + "'.toLowerCase()")
	[IO.File]::WriteAllText($gradle, $g)
	if (-not ($g.Contains("eossdk-StaticSTDC-release.aar") -and $g.Contains("eos_login_protocol_scheme"))) { Stop-Build "could not patch build.gradle for EOS" }

	$app = Join-Path $src "android\build\src\main\java\com\godot\game\GodotApp.java"
	$j = Get-Content $app -Raw
	if ($j -notmatch "EOSSDK") {
		$j = $j.Replace("import org.godotengine.godot.GodotActivity;", "import org.godotengine.godot.GodotActivity;`nimport com.epicgames.mobile.eossdk.EOSSDK;")
		$j = $j.Replace("public class GodotApp extends GodotActivity {`n	static {", "public class GodotApp extends GodotActivity {`n	static {`n		System.loadLibrary(`"EOSSDK`");")
		$j = $j.Replace("public class GodotApp extends GodotActivity {`r`n	static {", "public class GodotApp extends GodotActivity {`r`n	static {`r`n		System.loadLibrary(`"EOSSDK`");")
		$j = ([regex]'EdgeToEdge\.enable\(this\);').Replace($j, "EdgeToEdge.enable(this);`n		EOSSDK.init(this);", 1)
		[IO.File]::WriteAllText($app, $j)
		if (-not ($j.Contains('System.loadLibrary("EOSSDK")') -and $j.Contains("EOSSDK.init(this)"))) { Stop-Build "could not patch GodotApp.java for EOS" }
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
