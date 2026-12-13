# Run with powershell.exe -NoProfile -ExecutionPolicy Bypass -File tests/normalize-songs.ps1
$ErrorActionPreference = 'Stop'

function Assert-SongVolume([bool]$Condition, [string]$Description) {
    if (-not $Condition) { throw $Description }
    Write-Host "PASS $Description"
}

function Get-IntegratedLoudness([string]$File) {
    $filter = 'ebur128=metadata=1,ametadata=print:key=lavfi.r128.I:file=-'
    $data = & ffmpeg -v error -i $File -af $filter -f null -
    if ($LASTEXITCODE -ne 0 -or $data[-1] -notmatch '^lavfi\.r128\.I=(-?\d+\.\d+)$') {
        throw "Unable to measure $File"
    }
    return [double]$Matches[1]
}

function Invoke-TestNormalizer([string]$Mode, [bool]$ExpectSuccess = $true) {
    $ErrorActionPreference = 'Continue' # Capture stderr from the expected missing-reference failure.
    $log = & "$testDir\normalize-songs.cmd" $Mode 2>&1
    if (($LASTEXITCODE -eq 0) -ne $ExpectSuccess) {
        throw "Unexpected exit code $LASTEXITCODE for $Mode`n$($log -join [Environment]::NewLine)"
    }
    if ($Mode -eq '-Check') {
        Assert-SongVolume (@($log -match 'LUFS').Count -ge ($gains.Count + 1)) 'Check reports loudness for every audio file'
    }
}

$tempRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$testDir = Join-Path $tempRoot ("rinner-volume-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $testDir | Out-Null
Push-Location -LiteralPath $testDir
try {
    New-Item -ItemType Directory -Path tools | Out-Null
    Copy-Item -LiteralPath "$PSScriptRoot\..\normalize-songs.cmd" -Destination .
    Copy-Item -LiteralPath "$PSScriptRoot\..\tools\normalize-songs.ps1" -Destination tools
    $reference = 'Songs\Electric Dreams\Electric Dreams.mp3'
    $chart = 'Songs\조용한 곡\조용한 곡 (hard).json'
    $near = 'Songs\같은 크기\near.wav'
    $gains = [ordered]@{
        $reference = 0
        'Songs\조용한 곡\조용한 곡.wav' = -10
        'Songs\大きい 音\大きい 音.mp3' = 7
        'Songs\Another Song\Another Song.ogg' = 4
    }
    foreach ($song in $gains.Keys) {
        New-Item -ItemType Directory -Path (Split-Path $song) | Out-Null
        & ffmpeg -v error -f lavfi -i 'sine=frequency=1000:sample_rate=48000:duration=3' -ac 2 -af "volume=$($gains[$song])dB" $song
        if ($LASTEXITCODE -ne 0) { throw "Unable to create $song" }
    }
    New-Item -ItemType Directory -Path (Split-Path $near) | Out-Null
    & ffmpeg -v error -i $reference -af 'volume=0.05dB' $near
    if ($LASTEXITCODE -ne 0) { throw "Unable to create $near" }
    Set-Content -LiteralPath $chart -Value '{"notes":[]}'
    $target = Get-IntegratedLoudness $reference
    $original = @{}
    foreach ($file in @($gains.Keys) + @($near, $chart)) {
        $original[$file] = (Get-FileHash -LiteralPath $file).Hash
    }

    $backups = '.tools\song-volume-backups'
    Invoke-TestNormalizer '-Check'
    foreach ($file in $original.Keys) {
        Assert-SongVolume ((Get-FileHash -LiteralPath $file).Hash -eq $original[$file]) "Check preserves $file"
    }
    Assert-SongVolume (-not (Test-Path -LiteralPath $backups)) 'Check creates no backups'

    Invoke-TestNormalizer '-NoPause'
    $runs = @(Get-ChildItem -LiteralPath $backups -Directory)
    Assert-SongVolume ($runs.Count -eq 1) 'One backup directory'
    foreach ($file in $reference, $near, $chart) {
        Assert-SongVolume ((Get-FileHash -LiteralPath $file).Hash -eq $original[$file]) "Preserved $file"
    }
    $normalized = @{}
    foreach ($song in $gains.Keys) {
        if ($song -eq $reference) { continue }
        $backup = Join-Path $runs[0].FullName $song
        Assert-SongVolume ((Get-FileHash -LiteralPath $backup).Hash -eq $original[$song]) "Original backup for $song"
        $level = Get-IntegratedLoudness $song
        Assert-SongVolume ([Math]::Abs($target - $level) -le 0.10) "$song at $level LUFS vs $target LUFS"
        $normalized[$song] = (Get-FileHash -LiteralPath $song).Hash
    }
    Invoke-TestNormalizer '-NoPause'
    Remove-Item -LiteralPath $reference
    Invoke-TestNormalizer '-NoPause' $false
    foreach ($song in $normalized.Keys) {
        Assert-SongVolume ((Get-FileHash -LiteralPath $song).Hash -eq $normalized[$song]) "Stable on repeat and missing reference for $song"
    }
    Assert-SongVolume (@(Get-ChildItem -LiteralPath $backups -Recurse -File).Count -eq 3) 'Only changed songs backed up once'
} finally {
    Pop-Location
    $actual = (Resolve-Path -LiteralPath $testDir).Path
    if ($actual -eq $testDir -and $actual.StartsWith($tempRoot) -and (Split-Path -Leaf $actual) -match '^rinner-volume-[0-9a-f]{32}$') {
        Remove-Item -LiteralPath $actual -Recurse -Force
    }
}
