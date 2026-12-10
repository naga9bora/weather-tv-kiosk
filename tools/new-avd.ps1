# Create (or reuse) a second AVD on a modern system image, for WebView
# compatibility testing next to the Chrome 74 TV box.
#
# The kiosk ships against the Chrome 74 WebView on the box, but that WebView is
# old enough to ignore things a current one honours - the system font scale and
# the system dark theme are the two that have already bitten. Test both:
#
#   powershell -ExecutionPolicy Bypass -File tools\new-avd.ps1
#   python tools\smoke.py --device emulator-5556
#
# The AVD is disposable, lives outside the repo, and mirrors the panel
# (1280x720 at 160 dpi) so layout measurements stay comparable. Never point
# these commands at the real TV; each tool takes an explicit --device.
#
# The image is not downloaded implicitly - that is ~1.5 GB. Pass -Install once:
#
#   powershell -ExecutionPolicy Bypass -File tools\new-avd.ps1 -Install
#
# Notes:
#  * The console port must be even. adb listens on port+1 and only accepts odd
#    ports; -port 5555 yields "device offline" forever. The script refuses it.
#  * Default 5556 leaves the usual 5554 free for a second AVD.

param(
    [string]$Sdk = (Join-Path $PSScriptRoot "..\.sdk"),
    [int]$Api = 36,
    [string]$Name = "",
    [string]$Tag = "google_apis",
    [string]$Abi = "x86_64",
    [int]$Port = 5556,
    [int]$RamMb = 3072,
    [string]$Gpu = "swiftshader_indirect",
    [switch]$Install,
    [switch]$Recreate,
    [switch]$NoStart
)

$ErrorActionPreference = "Stop"

$Sdk        = [IO.Path]::GetFullPath($Sdk)
$Emulator   = Join-Path $Sdk "emulator\emulator.exe"
$Adb        = Join-Path $Sdk "platform-tools\adb.exe"
$AvdManager = Join-Path $Sdk "cmdline-tools\latest\bin\avdmanager.bat"
$AndroidCli = Join-Path $Sdk "cmdline-tools\latest\bin\android.exe"

foreach ($tool in @($Emulator, $Adb, $AvdManager)) {
    if (-not (Test-Path $tool)) {
        throw "missing $tool - run python tools\fetch_sdk.py and install the emulator + cmdline-tools into .sdk"
    }
}

# adb maps "emulator-<console>" to localhost:<console+1>, and refuses an even
# adb port. An odd console port therefore produces a device that never appears.
if ($Port % 2 -ne 0) {
    throw "console port must be even (got $Port); adb would listen on $($Port + 1) and reject it"
}
if ($Port -lt 5554) { throw "console port must be 5554 or higher (got $Port)" }
if (-not $Name) { $Name = "kiosk720-api$Api" }

$ImageKey  = "system-images;android-$Api;$Tag;$Abi"   # avdmanager wants semicolons
$ImageSlug = "system-images/android-$Api/$Tag/$Abi"   # the android CLI wants slashes
$ImageDir  = Join-Path $Sdk "system-images\android-$Api\$Tag\$Abi"

if (-not (Test-Path (Join-Path $ImageDir "system.img"))) {
    if (-not $Install) {
        throw "system image for API $Api is not installed`n" +
              "1.5 GB download; re-run with -Install, or install it yourself:`n" +
              "  $AndroidCli --sdk `"$Sdk`" sdk install `"$ImageSlug`""
    }
    Write-Host "installing $ImageSlug (~1.5 GB)..." -ForegroundColor Cyan
    $env:ANDROID_HOME = $Sdk
    $env:ANDROID_SDK_ROOT = $Sdk
    & $AndroidCli --sdk $Sdk sdk install $ImageSlug
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path (Join-Path $ImageDir "system.img"))) {
        throw "image install failed - run the command above by hand and read its output"
    }
}

$AvdHome = if ($env:ANDROID_AVD_HOME) { $env:ANDROID_AVD_HOME } else { Join-Path $env:USERPROFILE ".android\avd" }
$AvdDir  = Join-Path $AvdHome "$Name.avd"
$IniFile = Join-Path $AvdHome "$Name.ini"

if ($Recreate -and (Test-Path $IniFile)) {
    Write-Host "deleting existing AVD $Name" -ForegroundColor Yellow
    & $Adb disconnect "emulator-$Port" 2>$null | Out-Null
    "no" | & $AvdManager delete avd -n $Name | Out-Null
}

if (-not (Test-Path $IniFile)) {
    Write-Host "creating AVD $Name ($ImageKey)" -ForegroundColor Cyan
    "no" | & $AvdManager create avd -n $Name -k $ImageKey -d tv_720p --force | Out-Null
    if (-not (Test-Path $IniFile)) { throw "avdmanager did not create $Name" }
}

# The tv_720p profile ships hw.screen=no-touch, which leaves the window with no
# touchscreen device: `adb shell input tap` still works, but the mouse does not.
# multi-touch is the only value that attaches a touchscreen; `touch` does not.
function Set-Config([string]$Key, [string]$Value) {
    $lines = @(Get-Content $AvdDir\config.ini)
    $found = $false
    $lines = $lines | ForEach-Object {
        if ($_ -match "^\s*$([regex]::Escape($Key))=") { $found = $true; "$Key=$Value" } else { $_ }
    }
    if (-not $found) { $lines += "$Key=$Value" }
    # Written before the emulator starts, so plain ASCII is safe here.
    [IO.File]::WriteAllLines((Join-Path $AvdDir "config.ini"), $lines)
}

Set-Config "hw.screen"             "multi-touch"
Set-Config "hw.lcd.width"          "1280"
Set-Config "hw.lcd.height"         "720"
Set-Config "hw.lcd.density"        "160"   # same CSS-pixel panel as the TV
Set-Config "hw.ramSize"            "$RamMb"
Set-Config "hw.gpu.mode"           "$Gpu"
Set-Config "hw.initialOrientation" "landscape"
Set-Config "hw.keyboard"           "yes"
Set-Config "hw.dPad"               "yes"

$Serial = "emulator-$Port"

if ($NoStart) {
    Write-Host "AVD $Name ready. Start it with:" -ForegroundColor Green
    Write-Host "  `"$Emulator`" -avd $Name -port $Port -no-audio -no-boot-anim -gpu $Gpu -no-snapshot-save"
    return
}

$listening = Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue
if ($listening) { throw "port $Port is already in use - stop that emulator or pass another even -Port" }

Write-Host "starting $Name on $Serial..." -ForegroundColor Cyan
Start-Process -FilePath $Emulator -WorkingDirectory (Join-Path $Sdk "emulator") -ArgumentList @(
    "-avd", $Name, "-port", "$Port", "-no-audio", "-no-boot-anim",
    "-gpu", $Gpu, "-no-snapshot-save"
) | Out-Null

$deadline = (Get-Date).AddSeconds(420)
do {
    Start-Sleep -Seconds 5
    # A native tool writing to stderr terminates under Stop; "device offline"
    # during boot is expected, so catch it and keep polling.
    try { $boot = (& $Adb -s $Serial shell getprop sys.boot_completed 2>&1 | Out-String).Trim() }
    catch { $boot = "" }
} while ($boot -ne "1" -and (Get-Date) -lt $deadline)

if ($boot -ne "1") {
    throw "$Serial did not boot within 7 minutes - check the emulator window and try -Gpu host"
}

$size = (& $Adb -s $Serial shell wm size | Out-String).Trim()
$webview = (& $Adb -s $Serial shell dumpsys webviewupdate |
    Select-String "Current WebView package" | Select-Object -First 1 | Out-String).Trim()
$webview = ($webview -replace ".*version\): \((.*)\)", '$1')

Write-Host "`n$Name is up: $Serial" -ForegroundColor Green
Write-Host "  $size"
Write-Host "  WebView $webview"
Write-Host @"

Deploy and check against this serial, never the TV:
  python tools\build_apk.py
  adb -s $Serial install -r dist\weather-kiosk.apk
  powershell -ExecutionPolicy Bypass -File scripts\update-page.ps1 -Adb <adb> -Device $Serial
  python tools\smoke.py --device $Serial

Then vary what the old WebView ignores:
  adb -s $Serial shell settings put system font_scale 2.0    # page must stay 16px
  adb -s $Serial shell cmd uimode night yes                  # palette must not invert
  adb -s $Serial shell wm size 1920x1080                     # 1080p panel
Restore with: font_scale 1.0, "cmd uimode night no", "wm size reset".
"@
