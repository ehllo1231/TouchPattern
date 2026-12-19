# A Play upload key is per-app. Only the first build may explicitly create one.
# Keep both files outside the source tree and OneDrive. DPAPI binds the password
# to the current Windows login. A portable backup must use a separate password.
function Invoke-RinnerSigning {
    param([string]$Jdk, [string]$Bundle, [string]$Destination,
          [switch]$CreateUploadKey, [string]$BackupPath)
    $folder = Join-Path $env:LOCALAPPDATA 'RINNER\signing'
    $key = Join-Path $folder 'rinner-upload.p12'
    $secret = Join-Path $folder 'upload.dpapi'
    $alias = 'rinner-upload'
    $previous = $env:RINNER_STORE_PASS
    try {
        if ($CreateUploadKey) {
            if ((Test-Path $key) -or (Test-Path $secret)) {
                throw 'An upload key or password already exists. Use build-play.cmd without -CreateUploadKey.'
            }
            New-Item -ItemType Directory -Force -Path $folder | Out-Null
            $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
            $bytes = New-Object byte[] 32
            try { $rng.GetBytes($bytes) } finally { $rng.Dispose() }
            $env:RINNER_STORE_PASS = [Convert]::ToBase64String($bytes)
            $protected = ConvertTo-SecureString $env:RINNER_STORE_PASS -AsPlainText -Force
            ConvertFrom-SecureString $protected | Out-File -LiteralPath $secret -Encoding ascii -NoClobber
            & "$Jdk\bin\keytool.exe" -genkeypair -alias $alias -dname 'CN=RINNER Upload' -keyalg RSA -keysize 3072 -validity 10950 -keystore $key -storetype PKCS12 -storepass:env RINNER_STORE_PASS
            if ($LASTEXITCODE -ne 0) { throw 'Key generation failed. Check the local signing folder before retrying.' }
        }
        if (-not ((Test-Path $key) -and (Test-Path $secret))) {
            throw 'Missing upload key. Restore it first. Only for a new app: build-play.cmd -CreateUploadKey'
        }
        $protected = ConvertTo-SecureString (Get-Content -LiteralPath $secret -Raw).Trim()
        $env:RINNER_STORE_PASS = [Net.NetworkCredential]::new('', $protected).Password
        if ($BackupPath) {
            if (Test-Path -LiteralPath $BackupPath) { throw 'Please use a new backup file.' }
            & "$Jdk\bin\keytool.exe" -importkeystore -srckeystore $key -srcstoretype PKCS12 -srcstorepass:env RINNER_STORE_PASS -destkeystore $BackupPath -deststoretype PKCS12
            if ($LASTEXITCODE -ne 0) { throw 'Backup failed.' }
            return
        }
        & "$Jdk\bin\jarsigner.exe" -keystore $key -storetype PKCS12 -storepass:env RINNER_STORE_PASS -signedjar $Destination $Bundle $alias
        if ($LASTEXITCODE -ne 0) { throw 'AAB signing failed.' }
        & "$Jdk\bin\jarsigner.exe" -verify -strict -keystore $key -storetype PKCS12 -storepass:env RINNER_STORE_PASS $Destination $alias
        if ($LASTEXITCODE -ne 0) { throw 'AAB signature verification failed.' }
    } finally {
        $env:RINNER_STORE_PASS = $previous
    }
}
