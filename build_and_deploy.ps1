#Requires -Version 5.1
<#
.SYNOPSIS
  APK build and deploy script for photosensitive_test project.

.EXAMPLE
  .\build_and_deploy.ps1
  .\build_and_deploy.ps1 -DeviceId R5CX223B2KM
  .\build_and_deploy.ps1 -BuildOnly
  .\build_and_deploy.ps1 -SkipSync
#>

param(
    [string]$DeviceId = "",
    [switch]$SkipSync,
    [switch]$BuildOnly
)

$ErrorActionPreference = "Stop"

function Invoke-Flutter {
    param([Parameter(Mandatory = $true)][string[]]$Arguments)

    $prev = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        $output = & flutter @Arguments 2>&1
        $code = $LASTEXITCODE
        $output | ForEach-Object { Write-Host $_ }
        if ($null -eq $code) {
            return 0
        }
        return [int]$code
    }
    finally {
        $ErrorActionPreference = $prev
    }
}

function Invoke-FlutterPubGet {
    # pub.flutter-io.cn 镜像的 advisories 缓存与 pub 3.5.0 不兼容，会触发 Null check 崩溃
    $prevPubUrl = $env:PUB_HOSTED_URL
    $env:PUB_HOSTED_URL = "https://pub.dev"
    try {
        return Invoke-Flutter @("pub", "get")
    }
    finally {
        if ($null -eq $prevPubUrl) {
            Remove-Item Env:PUB_HOSTED_URL -ErrorAction SilentlyContinue
        }
        else {
            $env:PUB_HOSTED_URL = $prevPubUrl
        }
    }
}

$SourceDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$BuildDir  = "C:\Users\ThinkBook\photosensitive_test_build"
$ApkName   = "app-release.apk"

function Write-Step([string]$Message) {
    Write-Host ""
    Write-Host "==> $Message" -ForegroundColor Cyan
}

function Ensure-Flutter {
    if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
        throw "flutter command not found. Please add Flutter to PATH."
    }
}

function Sync-Project {
    Write-Step "Sync project to build directory: $BuildDir"

    if (-not (Test-Path $BuildDir)) {
        New-Item -ItemType Directory -Path $BuildDir | Out-Null
    }

    $robocopyArgs = @(
        $SourceDir, $BuildDir,
        "/E",
        "/XD", "build", ".dart_tool", ".gradle",
        "/XF", ".flutter-plugins", ".flutter-plugins-dependencies",
        "/NFL", "/NDL", "/NJH", "/NJS", "/nc", "/ns", "/np"
    )
    & robocopy @robocopyArgs | Out-Null
    if ($LASTEXITCODE -gt 7) {
        throw "Sync failed, robocopy exit code: $LASTEXITCODE"
    }
}

function Get-AndroidDevice {
    param([string]$PreferredId)

    $adb = Join-Path $env:LOCALAPPDATA "Android\sdk\platform-tools\adb.exe"
    if (-not (Test-Path $adb)) {
        throw "adb not found: $adb"
    }

    $lines = & $adb devices 2>&1 | Where-Object { $_ -match "\tdevice$" }
    $devices = @($lines | ForEach-Object {
        $id = ($_ -split "\t")[0].Trim()
        [PSCustomObject]@{
            id   = $id
            name = $id
        }
    })

    if ($devices.Count -eq 0) {
        throw "No Android device found. Connect phone and enable USB debugging."
    }

    if ($PreferredId) {
        $matched = $devices | Where-Object { $_.id -eq $PreferredId } | Select-Object -First 1
        if (-not $matched) {
            $list = ($devices | ForEach-Object { $_.id }) -join ", "
            throw "Device $PreferredId not found. Available: $list"
        }
        return $matched
    }

    return ($devices | Select-Object -First 1)
}

function Stop-GradleDaemons {
    $gradlew = Join-Path $BuildDir "android\gradlew.bat"
    if (-not (Test-Path $gradlew)) { return }

    Write-Step "Stop Gradle daemons"
    Push-Location (Join-Path $BuildDir "android")
    try {
        & .\gradlew.bat --stop 2>&1 | ForEach-Object { Write-Host $_ }
    }
    finally {
        Pop-Location
    }
}

function Invoke-FlutterBuildApk {
    param([int]$MaxAttempts = 2)

    for ($attempt = 1; $attempt -le $MaxAttempts; $attempt++) {
        if ($attempt -gt 1) {
            Write-Host ""
            Write-Host "Build failed, retrying after clean ($attempt/$MaxAttempts)..." -ForegroundColor Yellow
            Stop-GradleDaemons
            Start-Sleep -Seconds 2
            $cleanCode = Invoke-Flutter @("clean")
            if ($cleanCode -ne 0) { return $cleanCode }
            Start-Sleep -Seconds 1
        }

        Write-Step "flutter build apk --release --target-platform android-arm64"
        $code = Invoke-Flutter @("build", "apk", "--release", "--target-platform", "android-arm64")
        if ($code -eq 0) { return 0 }
    }

    return $code
}

function Copy-ApkBack {
    $srcApk = Join-Path $BuildDir "build\app\outputs\flutter-apk\$ApkName"
    $dstDir = Join-Path $SourceDir "build\app\outputs\flutter-apk"
    $dstApk = Join-Path $dstDir $ApkName

    if (-not (Test-Path $srcApk)) {
        throw "APK not found: $srcApk"
    }

    New-Item -ItemType Directory -Force -Path $dstDir | Out-Null
    Copy-Item -Path $srcApk -Destination $dstApk -Force
    return $dstApk
}

try {
    Ensure-Flutter

    Write-Host "========================================" -ForegroundColor Green
    Write-Host "  APK Build and Deploy" -ForegroundColor Green
    Write-Host "========================================" -ForegroundColor Green
    Write-Host "Source: $SourceDir"
    Write-Host "Build:  $BuildDir"

    if (-not $SkipSync) {
        Sync-Project
    }
    else {
        Write-Step "Skip sync (-SkipSync)"
    }

    Push-Location $BuildDir
    try {
        Write-Step "flutter pub get"
        $code = Invoke-FlutterPubGet
        if ($code -ne 0) { throw "flutter pub get failed" }

        Stop-GradleDaemons
        $code = Invoke-FlutterBuildApk
        if ($code -ne 0) { throw "APK build failed" }

        $apkPath = Copy-ApkBack
        Write-Host "APK saved: $apkPath" -ForegroundColor Green

        if (-not $BuildOnly) {
            Write-Step "Detect Android device"
            $device = Get-AndroidDevice -PreferredId $DeviceId
            Write-Host "Target device: $($device.name) ($($device.id))"

            Write-Step "Install to phone"
            $code = Invoke-Flutter @("install", "-d", $device.id, "--release")
            if ($code -ne 0) { throw "APK install failed" }

            Write-Host ""
            Write-Host "========================================" -ForegroundColor Green
            Write-Host "  Deploy completed!" -ForegroundColor Green
            Write-Host "  Device: $($device.name)" -ForegroundColor Green
            Write-Host "  APK:    $apkPath" -ForegroundColor Green
            Write-Host "========================================" -ForegroundColor Green
        }
        else {
            Write-Host ""
            Write-Host "Build completed (-BuildOnly, not installed)" -ForegroundColor Yellow
            Write-Host "APK: $apkPath" -ForegroundColor Green
        }
    }
    finally {
        Pop-Location
    }
}
catch {
    Write-Host ""
    Write-Host "Error: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
