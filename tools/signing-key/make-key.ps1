# Makes the key that signs the Android app, once, on your own computer.
#
# Puts three files in Documents\lekha-signing-key, outside the project:
#   lekha-release.p12   the key
#   password.txt        its password, made up here
#   for-github.txt      the key as text, for the GitHub secret
#
# Keep a copy of the folder somewhere else, such as a password manager or a
# drive. If the key is lost, the app can never be updated again.

param(
    [string]$Folder = (Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'lekha-signing-key')
)

$ErrorActionPreference = 'Stop'
$key = Join-Path $folder 'lekha-release.p12'
if (Test-Path $key) {
    Write-Host "There is already a key in $folder. Nothing was changed."
    exit 0
}

$openssl = @(
    "$env:ProgramFiles\Git\usr\bin\openssl.exe",
    "$env:ProgramFiles\Git\mingw64\bin\openssl.exe",
    "$env:LOCALAPPDATA\Programs\Git\usr\bin\openssl.exe"
) | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $openssl) { throw 'This needs Git for Windows, which includes openssl.' }

New-Item -ItemType Directory -Force $folder | Out-Null
$password = Join-Path $folder 'password.txt'
$private = Join-Path $folder 'private.tmp'
$certificate = Join-Path $folder 'certificate.tmp'

function Invoke-OpenSsl {
    # openssl reports progress on stderr, which PowerShell would call an error.
    $ErrorActionPreference = 'Continue'
    & $openssl @args 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "openssl failed: $($args[0])" }
}

try {
    $bytes = New-Object byte[] 24
    [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
    $text = -join ($bytes | ForEach-Object { $_.ToString('x2') })
    [IO.File]::WriteAllText($password, $text)

    # 100 years: Android refuses updates once the certificate has run out.
    Invoke-OpenSsl req -x509 -newkey rsa:4096 -sha256 -days 36500 -nodes `
        -subj '/CN=Lekha' -keyout $private -out $certificate
    Invoke-OpenSsl pkcs12 -export -name lekha -inkey $private -in $certificate `
        -out $key -passout "file:$password"
    [IO.File]::WriteAllText(
        (Join-Path $folder 'for-github.txt'),
        [Convert]::ToBase64String([IO.File]::ReadAllBytes($key)))
}
finally {
    Remove-Item $private, $certificate -Force -ErrorAction SilentlyContinue
}

Write-Host "Done. Your key is in $folder"
Write-Host 'Back the folder up, then add these two secrets on GitHub:'
Write-Host '  ANDROID_KEY_BASE64    everything in for-github.txt'
Write-Host '  ANDROID_KEY_PASSWORD  everything in password.txt'
