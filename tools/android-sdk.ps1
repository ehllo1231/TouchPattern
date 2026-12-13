# Windows PowerShell 5.1. No machine-specific SDK paths belong in export_presets.cfg.
function Get-RinnerStudioSdkPaths {
    param([string]$GoogleConfig)

    $files = Get-ChildItem -Path "$GoogleConfig\AndroidStudio*\options\android.sdk.path.xml" -File -ErrorAction SilentlyContinue
    foreach ($file in ($files | Sort-Object LastWriteTime -Descending)) {
        try {
            $xml = [xml][IO.File]::ReadAllText($file.FullName)
            $option = $xml.SelectSingleNode('/application/component[@name="AndroidSdkPathStore"]/option[@name="androidSdkAbsolutePath"]')
            if ($option) { $option.value.Replace('$USER_HOME$', $env:USERPROFILE) }
        } catch {
            Write-Warning "Could not read Android Studio SDK location from $($file.FullName)."
        }
    }
}

function Find-RinnerJdk {
    param([string[]]$Candidates)

    foreach ($dir in $Candidates) {
        if (-not $dir -or -not [IO.Path]::IsPathRooted($dir)) { continue }
        if (-not ([IO.File]::Exists("$dir\bin\java.exe") -and [IO.File]::Exists("$dir\bin\javac.exe") -and
                [IO.File]::Exists("$dir\bin\keytool.exe") -and [IO.File]::Exists("$dir\bin\jarsigner.exe"))) { continue }
        if ([IO.File]::Exists("$dir\release") -and
                [IO.File]::ReadAllText("$dir\release") -match '(?m)^JAVA_VERSION="(\d+)' -and [int]$Matches[1] -ge 17) {
            return [IO.Path]::GetFullPath($dir)
        }
    }
    throw 'JDK 17 or later not found. Install a JDK or Android Studio, then set JAVA_HOME to the JDK root (not bin).'
}

function Find-RinnerAndroidSdk {
    param([string[]]$Candidates)

    foreach ($dir in $Candidates) {
        if (-not $dir -or -not [IO.Path]::IsPathRooted($dir)) { continue }
        if (-not [IO.File]::Exists("$dir\platform-tools\adb.exe")) { continue }
        $versions = Get-ChildItem -LiteralPath "$dir\build-tools" -Directory -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -match '^\d+\.\d+\.\d+$' } | Sort-Object { [version]$_.Name } -Descending
        foreach ($version in $versions) {
            $tools = $version.FullName
            if ([IO.File]::Exists("$tools\apksigner.bat") -and [IO.File]::Exists("$tools\lib\apksigner.jar")) {
                return [PSCustomObject]@{ Home = [IO.Path]::GetFullPath($dir); Signer = "$tools\lib\apksigner.jar" }
            }
        }
    }
    throw 'Android SDK not found or incomplete. Install Android SDK Platform-Tools (adb) and Build-Tools (apksigner) in Android Studio SDK Manager, then set ANDROID_HOME to the SDK root.'
}

function Resolve-RinnerAndroidTools {
    param([string]$SettingsPath, [string[]]$JavaCandidates, [string[]]$AndroidCandidates)

    # Godot uses environment variables as defaults only. Previously saved empty
    # or stale settings take precedence, so repair just those entries if present.
    $content = if ([IO.File]::Exists($SettingsPath)) { [IO.File]::ReadAllText($SettingsPath) } else { '' }
    $paths = @{}
    $entries = @{}
    foreach ($key in 'java_sdk_path', 'android_sdk_path') {
        $entry = [regex]::Match($content, '(?m)^export/android/' + $key + '\s*=\s*"([^"\r\n]*)"')
        $entries[$key] = $entry
        $paths[$key] = $entry.Groups[1].Value.Replace('\\', '\')
    }
    $java = Find-RinnerJdk (@($paths.java_sdk_path) + $JavaCandidates)
    $android = Find-RinnerAndroidSdk (@($paths.android_sdk_path) + $AndroidCandidates)

    $updated = $content
    $resolved = @{ java_sdk_path = $java; android_sdk_path = $android.Home }
    foreach ($key in $resolved.Keys) {
        $entry = $entries[$key]
        $path = $resolved[$key].Replace('\', '/')
        if ($entry.Success -and $paths[$key].Replace('\', '/') -ne $path) {
            $updated = $updated.Replace($entry.Value, ('export/android/' + $key + ' = "' + $path + '"'))
        }
    }
    if ($updated -cne $content) {
        $temp = "$SettingsPath.$PID.tmp"
        try {
            [IO.File]::WriteAllText($temp, $updated, [Text.UTF8Encoding]::new($false))
            if ([IO.File]::ReadAllText($SettingsPath) -cne $content) {
                throw 'Godot settings changed during SDK detection. Retry the build.'
            }
            [IO.File]::Replace($temp, $SettingsPath, [NullString]::Value)
        } finally {
            if ([IO.File]::Exists($temp)) { Remove-Item -LiteralPath $temp }
        }
        Write-Host "Repaired local Godot SDK paths in $SettingsPath"
    }
    return [PSCustomObject]@{ Java = $java; Android = $android.Home; Signer = $android.Signer }
}

function Get-RinnerAndroidTools {
    param([string]$Engine, [string]$Version)

    $engineDir = Split-Path -Parent $Engine
    $config = Join-Path $env:APPDATA 'Godot'
    if ((Test-Path -LiteralPath "$engineDir\_sc_") -or (Test-Path -LiteralPath "$engineDir\._sc_")) {
        $config = Join-Path $engineDir 'editor_data'
    }
    $minor = [regex]::Match($Version, '^\d+\.\d+').Value
    $java = @($env:JAVA_HOME, $env:JDK_HOME)
    $android = @($env:ANDROID_HOME, $env:ANDROID_SDK_ROOT)
    $android += @(Get-RinnerStudioSdkPaths "$env:APPDATA\Google")
    $android += "$env:LOCALAPPDATA\Android\Sdk"
    foreach ($tool in Get-Command -Name javac.exe, adb.exe -CommandType Application -All -ErrorAction SilentlyContinue) {
        $root = Split-Path -Parent (Split-Path -Parent $tool.Source)
        if ($tool.Name -eq 'javac.exe') { $java += $root } else { $android += $root }
    }
    $java += "$env:ProgramFiles\Android\Android Studio\jbr"
    foreach ($folder in 'Java', 'Eclipse Adoptium', 'Microsoft', 'Android\openjdk') {
        $java += @(Get-ChildItem -LiteralPath "$env:ProgramFiles\$folder" -Directory -Filter 'jdk*' -ErrorAction SilentlyContinue |
            Sort-Object Name -Descending | Select-Object -ExpandProperty FullName)
    }
    Resolve-RinnerAndroidTools "$config\editor_settings-$minor.tres" $java $android
}
