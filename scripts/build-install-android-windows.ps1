param(
    [Parameter(Mandatory = $true)]
    [string] $Rpx,
    [string] $GameData,
    [string] $SdkRoot = (Join-Path $env:LOCALAPPDATA 'Android\Sdk'),
    [string] $Msys2Root = 'C:\msys64',
    [string] $Serial,
    [switch] $BuildOnly
)

$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$rpxPath = (Resolve-Path -LiteralPath $Rpx).Path
$rpxExtension = [IO.Path]::GetExtension($rpxPath)
if (-not [string]::Equals($rpxExtension, '.rpx', [StringComparison]::OrdinalIgnoreCase)) {
    throw "Rpx must point to the game's Gambit.rpx file."
}
if ($GameData) {
    $gameDataPath = (Resolve-Path -LiteralPath $GameData).Path
    foreach ($directory in @('content', 'meta')) {
        if (-not (Test-Path (Join-Path $gameDataPath $directory) -PathType Container)) {
            throw "GameData must contain both content and meta directories; missing $directory."
        }
    }
}

$bash = Join-Path $Msys2Root 'usr\bin\bash.exe'
$cygpath = Join-Path $Msys2Root 'usr\bin\cygpath.exe'
$ucrtBin = Join-Path $Msys2Root 'ucrt64\bin'
$sdkManager = Join-Path $SdkRoot 'cmdline-tools\latest\bin\sdkmanager.bat'
$cmake = Join-Path $SdkRoot 'cmake\3.22.1\bin\cmake.exe'
$adb = Join-Path $SdkRoot 'platform-tools\adb.exe'
$sdkBuildTools = Join-Path $SdkRoot 'build-tools\35.0.0'
$ndk = Join-Path $SdkRoot 'ndk\28.2.13676358'

foreach ($required in @($bash, $cygpath, $sdkManager)) {
    if (-not (Test-Path $required)) {
        throw "Required tool is missing: $required. Install Android Studio command-line tools and MSYS2 as described in docs/DEVELOPMENT.md."
    }
}

$javac = Get-Command javac.exe -ErrorAction SilentlyContinue
if (-not $javac) {
    throw 'JDK 17 is required. Install a 64-bit JDK 17 and add its bin directory to PATH.'
}
$javaHome = Split-Path (Split-Path $javac.Source -Parent) -Parent
$javaRelease = Join-Path $javaHome 'release'
if (-not (Test-Path -LiteralPath $javaRelease -PathType Leaf)) {
    throw "Cannot identify the JDK version: release metadata not found at $javaRelease."
}
$javaVersionLine = Get-Content -LiteralPath $javaRelease |
    Where-Object { $_ -match '^JAVA_VERSION=' } |
    Select-Object -First 1
if ($javaVersionLine -notmatch '^JAVA_VERSION="?17(?:\.|")') {
    $foundVersion = if ($javaVersionLine) { $javaVersionLine -replace '^JAVA_VERSION=', '' } else { 'unknown' }
    throw "JDK 17 is required; javac on PATH is from $javaHome ($foundVersion). Install JDK 17 and put its bin directory first on PATH."
}
$env:JAVA_HOME = $javaHome
$env:PATH = "$(Join-Path $javaHome 'bin');$env:PATH"

Write-Host 'Installing required Android SDK components (NDK 28.2.13676358, CMake 3.22.1, API 35, Build Tools 35.0.0)...'
& $sdkManager "--sdk_root=$SdkRoot" --install 'platform-tools' 'ndk;28.2.13676358' 'cmake;3.22.1' 'platforms;android-35' 'build-tools;35.0.0'
if ($LASTEXITCODE -ne 0) {
    throw 'sdkmanager failed. Accept the Android SDK licenses, then rerun this script.'
}

foreach ($required in @($cmake, $adb, (Join-Path $sdkBuildTools 'aapt2.exe'),
        (Join-Path $ndk 'build\cmake\android.toolchain.cmake'),
        (Join-Path $ndk 'toolchains\llvm\prebuilt\windows-x86_64\bin\llvm-strip.exe'))) {
    if (-not (Test-Path $required)) {
        throw "Android SDK installation did not provide the required file: $required"
    }
}
foreach ($tool in @('g++.exe', 'ninja.exe', 'python.exe', 'zip.exe', 'unzip.exe', 'xz.exe',
        'sha256sum.exe', 'tar.exe', 'curl.exe')) {
    if (-not (Test-Path (Join-Path $ucrtBin $tool)) -and -not (Test-Path (Join-Path $Msys2Root "usr\bin\$tool"))) {
        throw "MSYS2 tool '$tool' is missing. Install the UCRT64 build packages listed in docs/DEVELOPMENT.md."
    }
}

function Convert-ToMsysPath([string] $Path) {
    $converted = & $cygpath -u $Path
    if ($LASTEXITCODE -ne 0) {
        throw "Could not convert path for MSYS2: $Path"
    }
    return ($converted | Out-String).Trim()
}

function Quote-Bash([string] $Text) {
    return "'" + $Text.Replace("'", "'\''") + "'"
}

$repoMsys = Convert-ToMsysPath $repo
$rpxMsys = Convert-ToMsysPath $rpxPath
$sdkMsys = Convert-ToMsysPath $SdkRoot
$cmakeMsys = Convert-ToMsysPath $cmake
$javaHomeMsys = Convert-ToMsysPath $javaHome

$env:MSYSTEM = 'UCRT64'
$env:CHERE_INVOKING = 'yes'
$env:MSYS2_PATH_TYPE = 'inherit'
$env:ANDROID_SDK_ROOT = $sdkMsys
$env:ANDROID_HOME = $sdkMsys
$env:ANDROID_NDK_ROOT = "$sdkMsys/ndk/28.2.13676358"
$env:CMAKE = $cmakeMsys
$env:JAVA_HOME = $javaHomeMsys
$env:PATH = "$ucrtBin;$Msys2Root\usr\bin;$SdkRoot\platform-tools;$env:PATH"

$buildCommand = "cd $(Quote-Bash $repoMsys) && scripts/build-android-game-apk.sh $(Quote-Bash $rpxMsys)"
Write-Host 'Building the flat-screen Android APK. The initial build downloads and compiles dependencies and may take a while.'
& $bash -lc $buildCommand
if ($LASTEXITCODE -ne 0) {
    throw 'Android APK build failed. Review the build output above.'
}

$apk = Join-Path $repo 'build\quest\splatoon.apk'
if (-not (Test-Path $apk)) {
    throw "Build finished without producing the expected APK: $apk"
}
Write-Host "Built: $apk"
if ($BuildOnly) {
    return
}

$devices = @(& $adb devices | Select-Object -Skip 1 | ForEach-Object {
        $columns = ($_ -split '\s+')
        if ($columns.Count -ge 2 -and $columns[1] -eq 'device') { $columns[0] }
    } | Where-Object { $_ })
if ($Serial) {
    $devices = @($devices | Where-Object { $_ -eq $Serial })
    if ($devices.Count -eq 0) {
        throw "Requested device '$Serial' is not connected and authorized; check 'adb devices'."
    }
}
if ($devices.Count -eq 0) {
    Write-Warning "No authorized Android device found. APK is ready; connect a device and run: adb install -r `"$apk`""
    return
}

$installed = 0
foreach ($device in $devices) {
    $abi = (& $adb -s $device shell getprop ro.product.cpu.abi | Out-String).Trim()
    if ($LASTEXITCODE -ne 0) {
        throw "Could not query the Android ABI on $device."
    }
    if ($abi -ne 'arm64-v8a') {
        Write-Warning "Skipping $($device): this APK requires arm64-v8a; device reports $abi."
        continue
    }
    Write-Host "Installing on $device..."
    & $adb -s $device install -r $apk
    if ($LASTEXITCODE -ne 0) {
        throw "APK installation failed on $device. If this is a signing conflict, back up saves and remove the older app before retrying."
    }
    if ($GameData) {
        $root = "/sdcard/Android/data/com.cpstest.splatquest/files"
        & $adb -s $device shell mkdir -p $root
        if ($LASTEXITCODE -ne 0) { throw "Could not create game data directory on $device." }
        foreach ($directory in @('content', 'meta')) {
            & $adb -s $device push (Join-Path $gameDataPath $directory) "$root/"
            if ($LASTEXITCODE -ne 0) { throw "Could not copy $directory to $device." }
        }
        & $adb -s $device shell am start -n com.cpstest.splatquest/.SplatoonActivity `
            --es rbrew_env RBREW_ANDROID_EXTERNAL_ROOT=1
        if ($LASTEXITCODE -ne 0) { throw "Could not launch SplatQuest on $device." }
    }
    $installed++
}
if ($installed -eq 0) {
    Write-Warning "No connected device reported arm64-v8a. Use an ARM64 Android emulator image or an ARM64 phone."
}
if (-not $GameData) {
    if ($installed -gt 0) {
        Write-Host "Installed on $installed device(s). Pass -GameData with a folder containing your game's content and meta directories to copy them and launch the game."
    }
}
