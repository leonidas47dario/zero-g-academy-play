# Zero-G Academy: Live Mode for Windows, in one line. In PowerShell:
#   irm https://leonidas47dario.github.io/zero-g-academy-play/get.ps1 | iex
# Downloads the game into %USERPROFILE%\zero-g-academy\game (replacing an older copy there), then starts it.
# The game checks this computer and asks before it installs anything.
& {
    $ErrorActionPreference = 'Stop'
    $ProgressPreference = 'SilentlyContinue'
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $site = if ($env:ZGA_SITE) { $env:ZGA_SITE } else { 'https://leonidas47dario.github.io/zero-g-academy-play' }
    $dest = Join-Path $env:USERPROFILE 'zero-g-academy\game'
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ('zga-' + [guid]::NewGuid().ToString('n'))
    New-Item -ItemType Directory -Path $tmp | Out-Null
    try {
        Write-Host ''
        Write-Host '  Downloading Zero-G Academy...'
        Invoke-WebRequest -UseBasicParsing -Uri "$site/zero-g-academy.zip" -OutFile (Join-Path $tmp 'game.zip')
        Expand-Archive -LiteralPath (Join-Path $tmp 'game.zip') -DestinationPath (Join-Path $tmp 'x') -Force
        New-Item -ItemType Directory -Force -Path (Split-Path $dest) | Out-Null
        if (Test-Path $dest) { Remove-Item -LiteralPath $dest -Recurse -Force }
        Move-Item -LiteralPath (Join-Path $tmp 'x\zero-g-academy') -Destination $dest
        Write-Host "  The game is in $dest"
    } finally { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue }
    & powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File (Join-Path $dest 'live\windows\play.ps1')
}
