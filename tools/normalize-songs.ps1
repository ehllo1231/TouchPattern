[CmdletBinding()]
param(
    [switch]$Check,
    [switch]$NoPause
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$songs = Join-Path $root 'Songs'
$reference = Join-Path $songs 'Electric Dreams\Electric Dreams.mp3'
$tolerance = 0.10

function Find-AudioTool([string]$Name) {
    foreach ($folder in '.tools\ffmpeg\bin', '.tools\ffmpeg', '.tools') {
        $candidate = Join-Path $root "$folder\$Name.exe"
        if (Test-Path -LiteralPath $candidate -PathType Leaf) { return $candidate }
    }
    $command = Get-Command "$Name.exe" -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($command) { return $command.Source }
    throw "$Name.exe 파일이 없습니다. winget install -e --id Gyan.FFmpeg 실행 후 새 창에서 다시 시도하거나 .tools\ffmpeg\bin에 ffmpeg.exe와 ffprobe.exe를 넣어 주세요."
}

function Invoke-AudioTool([string]$Program, [string[]]$Options) {
    # Windows PowerShell 5.1 wraps even successful FFmpeg stderr in ErrorRecord.
    $ErrorActionPreference = 'Continue'
    $lines = & $Program @Options 2>&1 | ForEach-Object { "$_" }
    if ($LASTEXITCODE -ne 0) { throw (($lines | Select-Object -Last 6) -join "`n") }
    return $lines -join "`n"
}

function Measure-Song([string]$Path) {
    $log = Invoke-AudioTool $ffmpeg @(
        '-nostdin', '-hide_banner', '-nostats', '-xerror', '-i', $Path, '-map', '0:a:0',
        '-af', 'loudnorm=dual_mono=true:print_format=json', '-f', 'null', '-'
    )
    $match = [regex]::Match($log, '\{\s*"input_i"[^{}]+\}', 'RightToLeft')
    if (!$match.Success) { throw '음량 측정 결과를 읽을 수 없습니다.' }
    $level = $match.Value | ConvertFrom-Json
    if ($level.input_i -eq '-inf') { throw '무음이거나 음량을 측정하기에 너무 짧습니다.' }
    return [pscustomobject]@{ LUFS = [double]$level.input_i; Peak = [double]$level.input_tp }
}

function Get-AudioInfo([string]$Path) {
    $json = Invoke-AudioTool $ffprobe @(
        '-v', 'error', '-select_streams', 'a:0', '-show_entries',
        'stream=codec_name,sample_rate,channels,time_base,start_pts,duration_ts', '-of', 'json', $Path
    )
    $info = ($json | ConvertFrom-Json).streams[0]
    if (!$info.duration_ts) { throw '음원 길이를 확인할 수 없습니다.' }
    return $info
}

function Write-MatchedSong([string]$Source, [string]$OutputPath, $Level) {
    $info = Get-AudioInfo $Source
    $encoder = switch ([IO.Path]::GetExtension($Source).ToLowerInvariant()) {
        '.mp3' { '-c:a', 'libmp3lame', '-q:a', '0' }
        '.ogg' { '-c:a', 'libvorbis', '-q:a', '9' }
        '.wav' { '-c:a', $info.codec_name }
    }
    # Use constant gain unless a transient would approach clipping. Compensate
    # limiter lookahead so chart timing stays aligned with the original.
    $gain = $target - $Level.LUFS
    $limit = -1.0
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        $filter = "volume=${gain}dB"
        if ($Level.Peak + $gain -gt -0.5 -or $limit -lt -1.0) {
            $ceiling = [Math]::Pow(10.0, $limit / 20.0)
            $filter += ",alimiter=limit=${ceiling}:level=false:latency=true"
        }
        $options = @(
            '-nostdin', '-v', 'error', '-xerror', '-y', '-i', $Source,
            '-map', '0:a:0', '-map', '0:v?', '-map_metadata', '0', '-c:v', 'copy',
            '-af', $filter, '-ar', $info.sample_rate
        ) + $encoder + @($OutputPath)
        $null = Invoke-AudioTool $ffmpeg $options
        $result = Get-AudioInfo $OutputPath
        foreach ($field in 'codec_name', 'sample_rate', 'channels', 'time_base', 'start_pts', 'duration_ts') {
            if ($info.$field -ne $result.$field) { throw "음원 정보가 달라져 원본을 유지합니다 ($field)." }
        }
        $verified = Measure-Song $OutputPath
        $difference = [Math]::Round($target - $verified.LUFS, 2)
        if ([Math]::Abs($difference) -le $tolerance -and $verified.Peak -le 0) { return $verified }
        # Always retry from the original, never from a lossy intermediate.
        $gain += $difference
        if ($verified.Peak -gt 0) { $limit -= $verified.Peak + 0.5 }
    }
    throw "보정 후 검증 실패 ($($verified.LUFS) LUFS, $($verified.Peak) dBTP). 원본을 유지합니다."
}

function Invoke-SongNormalization {
    if (!(Test-Path -LiteralPath $reference -PathType Leaf)) { throw "기준 음원이 없습니다. $reference" }
    $ffmpeg = Find-AudioTool 'ffmpeg'
    $ffprobe = Find-AudioTool 'ffprobe'
    Write-Host '기준 음량 측정 중 ... Electric Dreams'
    $target = (Measure-Song $reference).LUFS
    Write-Host "기준 $target LUFS  /  허용 차이 ±$tolerance LU"
    if ($Check) { Write-Host '검사 모드입니다. 파일을 변경하지 않습니다.' }
    $backup = Join-Path $root ('.tools\song-volume-backups\' + (Get-Date -Format 'yyyyMMdd-HHmmss-fff'))
    $files = Get-ChildItem -LiteralPath $songs -File -Recurse | Where-Object {
        $_.Extension -in '.mp3', '.ogg', '.wav' -and $_.FullName -ne $reference
    }
    $adjust = 0
    $skipped = 0
    $failed = 0
    foreach ($file in $files) {
        $source = $file.FullName
        $name = $source.Substring($root.Length + 1)
        $temp = $null
        try {
            Write-Host "`n$name"
            $hash = (Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash
            $level = Measure-Song $source
            $gain = [Math]::Round($target - $level.LUFS, 2)
            if ([Math]::Abs($gain) -le $tolerance) {
                Write-Host "  $($level.LUFS) LUFS  유지"
                $skipped++
                continue
            }
            Write-Host ('  {0:F2} LUFS  {1:+0.00;-0.00} dB' -f $level.LUFS, $gain)
            if (!$Check) {
                $original = Join-Path $backup $name
                $null = [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($original))
                $temp = Join-Path $backup ([guid]::NewGuid().ToString() + $file.Extension)
                $verified = Write-MatchedSong $source $temp $level
                if ((Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash -ne $hash) {
                    throw '작업 중 원본이 변경되어 덮어쓰지 않았습니다.'
                }
                [IO.File]::Replace($temp, $source, $original)
                Write-Host "  적용 완료  $($verified.LUFS) LUFS  /  $($verified.Peak) dBTP"
            }
            $adjust++
        } catch {
            $failed++
            Write-Warning "$name  $($_.Exception.Message)"
        } finally {
            if ($temp -and [IO.File]::Exists($temp)) { [IO.File]::Delete($temp) }
        }
    }
    $action = if ($Check) { '보정 대상' } else { '보정 완료' }
    Write-Host "`n$action ${adjust}곡  /  유지 ${skipped}곡  /  실패 ${failed}곡  /  기준곡 제외"
    if (!$Check -and $adjust) { Write-Host "원본 백업  $backup\Songs" }
    if ($failed) { throw '처리하지 못한 곡이 있습니다. 위의 경고를 확인해 주세요.' }
}

$code = 0
try {
    Invoke-SongNormalization
} catch {
    Write-Host $_.Exception.Message -ForegroundColor Red
    $code = 1
}
if (!$Check -and !$NoPause) { $null = Read-Host 'Enter 키를 누르면 닫힙니다' }
exit $code
