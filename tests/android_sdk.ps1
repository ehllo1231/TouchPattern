# Run with powershell.exe -NoProfile -ExecutionPolicy Bypass -File tests/android_sdk.ps1
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\tools\android-sdk.ps1')

function Assert-RinnerToolchain {
    param([bool]$Condition, [string]$Description)
    if (-not $Condition) { throw $Description }
    Write-Host "PASS $Description"
}

$tempRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$testDir = Join-Path $tempRoot ("rinner-sdk-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $testDir | Out-Null
try {
    $settings = Join-Path $testDir 'editor_settings-4.7.tres'
    $homePc = Join-Path $testDir ('Home ' + [char]0xD55C)
    $other = Join-Path $testDir 'Other PC'
    foreach ($root in $homePc, $other) {
        foreach ($file in 'jdk\bin\java.exe', 'jdk\bin\javac.exe', 'jdk\bin\keytool.exe', 'jdk\bin\jarsigner.exe',
                'sdk\platform-tools\adb.exe', 'sdk\build-tools\35.0.1\apksigner.bat', 'sdk\build-tools\35.0.1\lib\apksigner.jar') {
            New-Item -ItemType File -Force -Path (Join-Path $root $file) | Out-Null
        }
        [IO.File]::WriteAllText("$root\jdk\release", 'JAVA_VERSION="17.0.8"')
    }

    $studio = New-Item -ItemType Directory -Force -Path "$testDir\Google\AndroidStudio2024.3.2\options"
    [IO.File]::WriteAllText("$studio\android.sdk.path.xml",
        ('<application><component name="AndroidSdkPathStore"><option name="androidSdkAbsolutePath" value="' +
        [Security.SecurityElement]::Escape("$homePc\sdk") + '"/></component></application>'))
    $sdk = Get-RinnerStudioSdkPaths "$testDir\Google"
    $tools = Resolve-RinnerAndroidTools $settings "$homePc\jdk" $sdk
    Assert-RinnerToolchain ($tools.Android -eq "$homePc\sdk" -and -not (Test-Path -LiteralPath $settings)) 'Fresh PC uses Android Studio and lets Godot initialize settings'

    $prefix = "[resource]" + [Environment]::NewLine + 'other/setting = "keep this"' + [Environment]::NewLine
    $stale = $prefix + 'export/android/java_sdk_path = ""' + [Environment]::NewLine + 'export/android/android_sdk_path = "Z:/missing"'
    [IO.File]::WriteAllText($settings, $stale)
    $tools = Resolve-RinnerAndroidTools $settings "$homePc\jdk" $sdk
    $repaired = [IO.File]::ReadAllText($settings)
    Assert-RinnerToolchain ($repaired.StartsWith($prefix) -and $repaired.Contains($tools.Android.Replace('\','/')) -and
        $repaired.Contains($tools.Java.Replace('\','/'))) 'Repairs empty and missing paths without changing other settings'

    $tools = Resolve-RinnerAndroidTools $settings "$other\jdk" "$other\sdk"
    Assert-RinnerToolchain ($tools.Java -eq "$homePc\jdk" -and $tools.Android -eq "$homePc\sdk" -and
        [IO.File]::ReadAllText($settings) -ceq $repaired) 'Valid per-PC paths take precedence over other installed tools'

    [IO.File]::WriteAllText("$homePc\jdk\release", 'JAVA_VERSION="11.0.1"')
    $tools = Resolve-RinnerAndroidTools $settings "$other\jdk" "$other\sdk"
    Assert-RinnerToolchain ($tools.Java -eq "$other\jdk" -and $tools.Android -eq "$homePc\sdk") 'Only the incompatible JDK changes'
    Remove-Item -LiteralPath "$homePc\sdk\build-tools\35.0.1\apksigner.bat"
    $before = [IO.File]::ReadAllText($settings)
    $failed = $false
    try { Resolve-RinnerAndroidTools $settings "$homePc\jdk" "$testDir\missing" }
    catch { $failed = $_.Exception.Message -like '*apksigner*' }
    Assert-RinnerToolchain ($failed -and [IO.File]::ReadAllText($settings) -ceq $before) 'A missing signer fails before any settings are changed'
} finally {
    $actual = (Resolve-Path -LiteralPath $testDir).Path
    if ($actual -eq $testDir -and $actual.StartsWith($tempRoot) -and (Split-Path -Leaf $actual) -match '^rinner-sdk-[0-9a-f]{32}$') {
        Remove-Item -LiteralPath $actual -Recurse -Force
    }
}
