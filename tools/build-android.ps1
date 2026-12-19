param(
    [string]$OutputPath,
    [switch]$Play,
    [switch]$Preview,
    [switch]$CreateUploadKey,
    [string]$BackupPath
)
$ErrorActionPreference = 'Stop'
$RinnerRoot = Split-Path -Parent $PSScriptRoot
$RinnerVersion = '4.7.2-stable'
$RinnerEngine = Join-Path $RinnerRoot ".tools\Godot_v${RinnerVersion}_win64_console.exe"
$RinnerTemplates = Join-Path $RinnerRoot '.tools\export_templates\4.7.2.stable'

. (Join-Path $PSScriptRoot 'android-sdk.ps1')
$RinnerTools = Get-RinnerAndroidTools -Engine $RinnerEngine -Version $RinnerVersion
Write-Host "Java SDK: $($RinnerTools.Java)"
Write-Host "Android SDK: $($RinnerTools.Android)"

if ($Play) {
    . (Join-Path $PSScriptRoot 'play-signing.ps1')
    if ($BackupPath) {
        Invoke-RinnerSigning -Jdk $RinnerTools.Java -BackupPath $BackupPath
        return
    }
    if (-not $OutputPath) { $OutputPath = 'builds/android/RINNER-play.aab' }
} elseif (-not $OutputPath) {
    $OutputPath = if ($Preview) { 'builds/android/RINNER-preview.apk' } else { 'builds/android/RINNER-debug.apk' }
}
if (-not (Test-Path $RinnerEngine)) {
    & (Join-Path $PSScriptRoot 'setup-godot.ps1')
    if ($LASTEXITCODE -ne 0) { throw 'Godot setup failed.' }
}
$template = if ($Play) { 'android_source.zip' } else { 'android_debug.apk' }
if (-not (Test-Path (Join-Path $RinnerTemplates $template))) {
    $RinnerArchiveName = "Godot_v${RinnerVersion}_export_templates.tpz"
    $RinnerRelease = "https://github.com/godotengine/godot/releases/download/$RinnerVersion"
    $RinnerArchive = Join-Path ([IO.Path]::GetTempPath()) $RinnerArchiveName
    Write-Host 'Downloading the official export template archive (about 1.2 GB, first build only)...'
    $ProgressPreference = 'SilentlyContinue'
    Invoke-WebRequest -UseBasicParsing -Uri "$RinnerRelease/$RinnerArchiveName" -OutFile $RinnerArchive
    $RinnerSums = (Invoke-WebRequest -UseBasicParsing -Uri "$RinnerRelease/SHA512-SUMS.txt").Content
    if ($RinnerSums -is [byte[]]) {
        $RinnerSums = [Text.Encoding]::UTF8.GetString($RinnerSums)
    }
    $RinnerLine = $RinnerSums -split "`n" | Where-Object { $_.TrimEnd() -match ([regex]::Escape($RinnerArchiveName) + '$') }
    if (-not $RinnerLine) { throw 'Official export template checksum not found.' }
    $RinnerExpected = ($RinnerLine.Trim() -split '\s+')[0]
    if ((Get-FileHash -Path $RinnerArchive -Algorithm SHA512).Hash -ne $RinnerExpected) {
        throw 'Export template SHA512 verification failed.'
    }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    New-Item -ItemType Directory -Force -Path $RinnerTemplates | Out-Null
    $RinnerZip = [IO.Compression.ZipFile]::OpenRead($RinnerArchive)
    try {
        foreach ($RinnerFile in @('android_debug.apk', 'android_release.apk', 'android_source.zip', 'version.txt')) {
            $RinnerEntry = $RinnerZip.GetEntry("templates/$RinnerFile")
            if ($null -eq $RinnerEntry) { throw "Missing template: $RinnerFile" }
            [IO.Compression.ZipFileExtensions]::ExtractToFile($RinnerEntry, (Join-Path $RinnerTemplates $RinnerFile), $true)
        }
    } finally {
        $RinnerZip.Dispose()
    }
    Remove-Item $RinnerArchive
}
if (-not [IO.Path]::IsPathRooted($OutputPath)) {
    $OutputPath = Join-Path $RinnerRoot $OutputPath
}
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $OutputPath) | Out-Null
$previousJava = $env:JAVA_HOME
$previousAndroid = $env:ANDROID_HOME
$previousGradle = $env:GRADLE_OPTS
try {
    $env:JAVA_HOME = $RinnerTools.Java
    $env:ANDROID_HOME = $RinnerTools.Android
    & $RinnerEngine --headless --path $RinnerRoot --editor --quit
    if ($LASTEXITCODE -ne 0) { throw 'Godot project import failed.' }
    & $RinnerEngine --headless --path $RinnerRoot --script res://tools/sync_songs.gd
    if ($LASTEXITCODE -ne 0) { throw 'Song bundling failed. Check the JSON charts and audio paths under Songs.' }
    & $RinnerEngine --headless --path $RinnerRoot --editor --quit
    if ($LASTEXITCODE -ne 0) { throw 'Song audio import failed.' }
    $free = (Get-Content -LiteralPath "$RinnerRoot\assets\charts\lite_songs.json" -Raw -Encoding UTF8 | ConvertFrom-Json)
    if ($free.Count -ne 6 -or @($free | Select-Object -Unique).Count -ne 6) {
        throw 'Choose six different song folders for Lite.'
    }
    $songs = Get-ChildItem -Directory -LiteralPath "$RinnerRoot\Songs"
    foreach ($name in $free) {
        if (($songs.Name -cnotcontains $name) -or -not (Get-ChildItem -LiteralPath "$RinnerRoot\Songs\$name" -Filter '*.json')) {
            throw "Invalid Lite folder: $name"
        }
    }
    if ($Play) {
        # Godot sets JAVA_HOME from the editor. Pin only the Gradle VM, keeping the
        # user's other JDKs untouched. The 4.7.2 template ships with Gradle 8.11.1.
        $candidates = @($RinnerTools.Java, "$env:ProgramFiles\Android\Android Studio\jbr", $env:JAVA_HOME, $previousJava)
        $jdk = $candidates | Where-Object {
            $_ -and (Test-Path "$_\release") -and
                ([IO.File]::ReadAllText("$_\release") -match '(?m)^JAVA_VERSION="(17|21)\.')
        } | Select-Object -First 1
        if (-not $jdk) { throw 'Install JDK 17 or 21 and set JAVA_HOME for Gradle.' }
        $env:GRADLE_OPTS = "$previousGradle -Dorg.gradle.daemon=false `"-Dorg.gradle.java.home=$jdk`""
        $install = @()
        if (-not (Test-Path "$RinnerRoot\android\build\build.gradle")) {
            $install = @('--install-android-build-template')
        }
        $unsigned = "$RinnerRoot\.tools\unsigned-$PID.aab"
        $signed = "$OutputPath.$PID.aab"
        try {
            & $RinnerEngine --headless --path $RinnerRoot @install --export-release 'Android Play' $unsigned
            if ($LASTEXITCODE -ne 0 -or -not (Test-Path $unsigned)) { throw 'Google Play export failed.' }
            Invoke-RinnerSigning -Jdk $jdk -Bundle $unsigned -Destination $signed -CreateUploadKey:$CreateUploadKey
            Move-Item -LiteralPath $signed -Destination $OutputPath -Force
        } finally {
            Remove-Item -LiteralPath $signed, $unsigned -ErrorAction SilentlyContinue
        }
        Write-Host "Verified Play bundle: $OutputPath"
        return
    }
    $preset = if ($Preview) { 'Android Lite Preview' } else { 'Android' }
    & $RinnerEngine --headless --path $RinnerRoot --export-debug $preset $OutputPath
    if ($LASTEXITCODE -ne 0) { throw 'Android export failed. See the Godot export errors above.' }
    & "$($RinnerTools.Java)\bin\java.exe" -jar $RinnerTools.Signer verify $OutputPath
    if ($LASTEXITCODE -ne 0) { throw 'APK signature verification failed.' }
} finally {
    $env:JAVA_HOME = $previousJava
    $env:ANDROID_HOME = $previousAndroid
    $env:GRADLE_OPTS = $previousGradle
}
$RinnerApk = Get-Item $OutputPath
Write-Host ('APK ready: {0} ({1:N1} MB)' -f $RinnerApk.FullName, ($RinnerApk.Length / 1MB))
