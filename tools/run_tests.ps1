# Runs every headless test suite (tests/test_*.gd) and reports pass/fail.
#
#   powershell -ExecutionPolicy Bypass -File tools/run_tests.ps1
#   powershell -ExecutionPolicy Bypass -File tools/run_tests.ps1 -Import    # re-import first (after adding class_name scripts)
#   powershell -ExecutionPolicy Bypass -File tools/run_tests.ps1 physics    # only suites whose name contains "physics"
#   powershell -ExecutionPolicy Bypass -File tools/run_tests.ps1 -Quick     # everything except the slow generator suite
#   powershell -ExecutionPolicy Bypass -File tools/run_tests.ps1 -Content   # also the content suites (tiles, set pieces)
#   powershell -ExecutionPolicy Bypass -File tools/run_tests.ps1 new_tiles  # naming a content suite runs it too
#   powershell -ExecutionPolicy Bypass -File tools/run_tests.ps1 -Jobs 1    # one suite at a time (default 6 side by side)
#
# Godot path: $env:GODOT, else the console build in C:\Games\Godot.
# Exit code 0 when every suite passes, 1 otherwise. Full logs go to .godot/test_logs/.
param(
	[string]$Filter = "",
	[switch]$Import,
	[switch]$Quick,
	[switch]$Content,
	[int]$Jobs = 6
)

# Not "Stop": Windows PowerShell turns Godot's stderr warnings into errors.
$ErrorActionPreference = "Continue"
$root = Split-Path -Parent $PSScriptRoot
$godot = if ($env:GODOT) { $env:GODOT } else { "C:\Games\Godot\Godot_v4.7.2-stable_win64_console.exe" }
if (-not (Test-Path $godot)) { Write-Host "Godot not found at $godot (set `$env:GODOT)"; exit 1 }

$logDir = Join-Path $root ".godot\test_logs"
New-Item -ItemType Directory -Force $logDir | Out-Null

if ($Import) {
	Write-Host "Importing project (refreshes the class_name cache)..."
	& $godot --headless --path $root --import 2>&1 | ForEach-Object { "$_" } | Out-File -Encoding utf8 (Join-Path $logDir "import.log")
}

$suites = Get-ChildItem (Join-Path $root "tests") -Filter "test_*.gd" | Where-Object { $_.BaseName -like "*$Filter*" } | Sort-Object Name
# -Quick skips the slow suites (Casey, 2026-11-28: quick tests while working,
# the full run before each push).
$slow = @("test_generator", "test_sculpt_bot", "test_set_pieces")
if ($Quick) { $suites = $suites | Where-Object { $slow -notcontains $_.BaseName } }
# Content suites (Casey, 2026-12-03: many more tiles and set pieces are coming
# and must not keep growing every test run) only run with -Content or when
# the filter names them. test_mound (the barrow prototype, 2026-12-11) is
# kept out the same way until the scenery generator settles, and
# test_gen_profiles (generator profiles, 2026-12-13, about 80 s).
$contentSuites = @("test_new_tiles", "test_set_pieces", "test_pipes", "test_mound", "test_barrow_chain", "test_crypt_props", "test_gen_profiles", "test_tile_kit", "test_hole_plans")
if (-not $Content -and $Filter -eq "") { $suites = $suites | Where-Object { $contentSuites -notcontains $_.BaseName } }
# The other suites ignore the set piece library, so it can grow freely.
$env:GOLF_TEST_NO_LIBRARY = "1"
# Timing checks allow for suites running side by side (test_generator).
$env:GOLF_TEST_JOBS = "$Jobs"
if (-not $suites) { Write-Host "No test suites match '$Filter'"; exit 1 }

# Suites must use scratch settings files, never the player's own (2026-12-18:
# test_ghost and test_hub wrote into it). A suite that changes it fails, and the
# file is put back as it was.
$userSettings = Join-Path $env:APPDATA "Godot\app_userdata\Golf\settings.cfg"
function Read-UserSettings { if (Test-Path $userSettings) { [IO.File]::ReadAllBytes($userSettings) } else { $null } }

# Suites run side by side, -Jobs at a time (default 6; -Jobs 1 runs them one
# by one as before). Slowest first, by the times of the last run. Suites in
# $solo run alone after the rest: test_net runs two real copies on a
# timer and fails under load.
$solo = @("test_net")
$timesFile = Join-Path $logDir "times.csv"
$times = @{}
if (Test-Path $timesFile) { Import-Csv $timesFile | ForEach-Object { $times[$_.suite] = [double]$_.seconds } }
$ordered = @($suites | Sort-Object @{ Expression = { if ($times.ContainsKey($_.BaseName)) { $times[$_.BaseName] } else { 1000 } }; Descending = $true }, Name)
$queue = [Collections.Generic.List[object]]::new()
$ordered | Where-Object { $solo -notcontains $_.BaseName } | ForEach-Object { $queue.Add($_) }
$ordered | Where-Object { $solo -contains $_.BaseName } | ForEach-Object { $queue.Add($_) }

function Read-Suite($s, $log, $code, $seconds) {
	$lines = @(Get-Content $log)
	$fails = @($lines | Where-Object { $_ -match "^\s*FAIL " })
	$errors = @($lines | Where-Object { $_ -match "SCRIPT ERROR|Parse Error|String formatting error" })
	# A script error (parse error, bad call) fails the suite even if it printed PASS.
	$ok = ($code -eq 0) -and ($lines -match "^PASS \(").Count -gt 0 -and $errors.Count -eq 0
	$status = if ($ok) { "PASS" } else { "FAIL" }
	Write-Host ("{0}  {1,-20} {2,5:N1}s" -f $status, $s.BaseName, $seconds)
	if (-not $ok) {
		($fails + $errors) | Select-Object -First 15 | ForEach-Object { Write-Host "      $_" }
		if (-not $fails -and -not $errors) { Write-Host "      exit code $code, no PASS line; see $log" }
	}
	return $ok
}

$failed = @()
$total = [Diagnostics.Stopwatch]::StartNew()
$before = Read-UserSettings
$running = @{}
$next = 0
while ($next -lt $queue.Count -or $running.Count -gt 0) {
	$s = if ($next -lt $queue.Count) { $queue[$next] } else { $null }
	$isSolo = $s -and ($solo -contains $s.BaseName)
	# A solo suite waits for the others to finish, and nothing starts beside it.
	$room = if ($isSolo) { $running.Count -eq 0 } else { $running.Count -lt [Math]::Max(1, $Jobs) -and -not ($running.Values | Where-Object { $_.solo }) }
	if ($s -and $room) {
		$log = Join-Path $logDir "$($s.BaseName).log"
		$p = Start-Process -FilePath $godot -ArgumentList "--headless", "--fixed-fps", "90", "--path", "`"$root`"", "-s", "res://tests/$($s.Name)" -RedirectStandardOutput $log -RedirectStandardError "$log.err" -NoNewWindow -PassThru
		$null = $p.Handle  # keeps the exit code readable after it ends
		$running[$s.BaseName] = @{ suite = $s; p = $p; log = $log; sw = [Diagnostics.Stopwatch]::StartNew(); solo = $isSolo }
		$next++
		continue
	}
	Start-Sleep -Milliseconds 100
	foreach ($k in @($running.Keys)) {
		$r = $running[$k]
		if (-not $r.p.HasExited) { continue }
		$r.p.WaitForExit()
		$r.sw.Stop()
		Get-Content "$($r.log).err" | Add-Content -Encoding utf8 $r.log
		Remove-Item "$($r.log).err" -Force
		$times[$k] = $r.sw.Elapsed.TotalSeconds
		if (-not (Read-Suite $r.suite $r.log $r.p.ExitCode $r.sw.Elapsed.TotalSeconds)) { $failed += $k }
		$running.Remove($k)
	}
}
$times.GetEnumerator() | ForEach-Object { [pscustomobject]@{ suite = $_.Key; seconds = [Math]::Round($_.Value, 1) } } | Export-Csv -NoTypeInformation $timesFile
$after = Read-UserSettings
$same = ($null -eq $before -and $null -eq $after) -or ($null -ne $before -and $null -ne $after -and [Linq.Enumerable]::SequenceEqual([byte[]]$before, [byte[]]$after))
if (-not $same) {
	$failed += "settings.cfg"
	Write-Host "FAIL  a suite changed the player's real settings.cfg (put back); use a scratch settings_path. Run with -Jobs 1 to see which."
	if ($null -eq $before) { Remove-Item $userSettings -Force } else { [IO.File]::WriteAllBytes($userSettings, $before) }
}
$total.Stop()

Write-Host ""
if ($failed) {
	Write-Host ("FAILED: {0} of {1} suites ({2}) in {3:N0}s. Logs: .godot/test_logs/" -f $failed.Count, $suites.Count, ($failed -join ", "), $total.Elapsed.TotalSeconds)
	exit 1
}
Write-Host ("ALL PASSED: {0} suites in {1:N0}s" -f $suites.Count, $total.Elapsed.TotalSeconds)
exit 0
