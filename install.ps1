# Installs Highlevel on Windows: the prebuilt binary, from the latest release
# on GitHub or the one named, checked against its SHA-256 sum, in a folder
# that is put on your PATH.
#
#   irm https://raw.githubusercontent.com/hlorg/highlevel/main/install.ps1 | iex
#
# With options, or the environment variables HIGHLEVEL_VERSION and
# HIGHLEVEL_INSTALL_DIR before the line above:
#
#   & ([scriptblock]::Create((irm https://raw.githubusercontent.com/hlorg/highlevel/main/install.ps1))) -Version v0.1.0 -Dir C:\Tools\Highlevel
#
# -NoPathUpdate leaves your PATH as it is. Highlevel is not tested on Windows
# yet: under WSL, install.sh installs the Linux binary, which is.

# Run with `irm | iex`, this script runs in your own session. Its options
# are named so as not to touch your variables (-Version is $HighlevelVersion),
# and it takes them, and its function, away when it ends.
param(
    [Alias('Version')] [string] $HighlevelVersion = $env:HIGHLEVEL_VERSION,
    [Alias('Dir')] [string] $HighlevelDir = $env:HIGHLEVEL_INSTALL_DIR,
    [Alias('NoPathUpdate')] [switch] $HighlevelNoPathUpdate
)

function Install-Highlevel {
    param([string] $Version, [string] $Dir, [bool] $NoPathUpdate)

    $ErrorActionPreference = 'Stop'
    # Windows PowerShell draws a progress bar so slowly that it slows the download.
    $ProgressPreference = 'SilentlyContinue'
    # Windows PowerShell 5.1 may not offer TLS 1.2 unless asked, and GitHub needs it.
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

    $releases = if ($env:HIGHLEVEL_RELEASES) { $env:HIGHLEVEL_RELEASES } else { 'https://github.com/hlorg/highlevel/releases' }
    if (-not $Dir) { $Dir = Join-Path $env:LOCALAPPDATA 'Programs\Highlevel' }

    # One binary for Windows: x86_64, which Windows on Arm runs too. The
    # computer's architecture, also from a 32-bit PowerShell.
    $arch = if ($env:PROCESSOR_ARCHITEW6432) { $env:PROCESSOR_ARCHITEW6432 } else { $env:PROCESSOR_ARCHITECTURE }
    if ($arch -ne 'AMD64' -and $arch -ne 'ARM64') {
        throw "There is no Highlevel binary for Windows on $arch. Build it from its source, as https://github.com/hlorg/highlevel#install says."
    }
    $target = 'x86_64-pc-windows-msvc'

    if (-not $Version) {
        # The latest release's tag, from where its page redirects to.
        $request = [System.Net.WebRequest]::Create("$releases/latest")
        $request.AllowAutoRedirect = $false
        try {
            $response = $request.GetResponse()
        } catch [System.Net.WebException] {
            $response = $_.Exception.Response
        }
        $location = if ($response) { $response.Headers['Location'] } else { $null }
        if ($response) { $response.Close() }
        $Version = if ($location) { ($location -split '/')[-1] } else { '' }
        if ($Version -notmatch '^v[0-9]') {
            throw "Found no release of Highlevel at $releases."
        }
    }
    if (-not $Version.StartsWith('v')) { $Version = "v$Version" }

    $name = "highlevel-$Version-$target"
    $download = "$releases/download/$Version"
    $tmp = Join-Path ([System.IO.Path]::GetTempPath()) ("highlevel-" + [System.Guid]::NewGuid())
    New-Item -ItemType Directory -Path $tmp | Out-Null
    try {
        Write-Host "Downloading Highlevel $Version for $target."
        $zip = Join-Path $tmp "$name.zip"
        try {
            Invoke-WebRequest -UseBasicParsing -Uri "$download/$name.zip" -OutFile $zip
        } catch {
            throw "Could not download $download/$name.zip. Is $Version a release of Highlevel? They are listed at $releases."
        }
        try {
            $sum = (Invoke-WebRequest -UseBasicParsing -Uri "$download/$name.zip.sha256").Content
        } catch {
            throw "Could not download the SHA-256 sum, $download/$name.zip.sha256. Nothing was installed."
        }
        if ($sum -is [byte[]]) { $sum = [System.Text.Encoding]::ASCII.GetString($sum) }
        $expected = ("$sum".Trim() -split '\s+')[0]
        $actual = (Get-FileHash -Algorithm SHA256 -Path $zip).Hash
        if (-not $expected -or $actual -ne $expected) {
            throw "The download does not match its SHA-256 sum (expected $expected, got $($actual.ToLower())). Nothing was installed."
        }

        Expand-Archive -Path $zip -DestinationPath $tmp -Force
        $exe = Join-Path (Join-Path $tmp $name) 'highlevel.exe'
        if (-not (Test-Path $exe)) {
            throw "$name.zip holds no highlevel.exe. Nothing was installed."
        }

        New-Item -ItemType Directory -Path $Dir -Force | Out-Null
        $installedExe = Join-Path $Dir 'highlevel.exe'
        $before = $null
        if (Test-Path $installedExe) {
            try { $before = (& $installedExe --version) 2>$null } catch { $before = $null }
        }
        try {
            Copy-Item -Path $exe -Destination $installedExe -Force
        } catch {
            throw "Could not write $installedExe. If Highlevel is running, stop it and run this again; or choose another folder with -Dir. Nothing was installed."
        }

        $installed = & $installedExe --version
        if ($LASTEXITCODE -ne 0 -or -not $installed) {
            throw "$installedExe was installed but does not run on this computer."
        }
        if ($before -and $before -ne $installed) {
            Write-Host "Installed $installed in $Dir, in place of $before."
        } else {
            Write-Host "Installed $installed in $Dir."
        }

        $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
        $onPath = @(("$userPath;$env:Path") -split ';' | Where-Object { $_ -and $_.TrimEnd('\') -eq $Dir.TrimEnd('\') }).Count -gt 0
        if ($onPath) {
            Write-Host 'Next: highlevel dev    (opens the console in your browser, to set up your stack and make your first project)'
        } elseif ($NoPathUpdate) {
            Write-Host ''
            Write-Host "$Dir is not on your PATH. Add it in Settings, under Environment Variables, or run:"
            Write-Host ''
            Write-Host "  [Environment]::SetEnvironmentVariable('Path', `"$Dir;`" + [Environment]::GetEnvironmentVariable('Path', 'User'), 'User')"
        } else {
            $newPath = if ($userPath) { "$Dir;$userPath" } else { $Dir }
            [Environment]::SetEnvironmentVariable('Path', $newPath, 'User')
            $env:Path = "$Dir;$env:Path"
            Write-Host "Put $Dir on your PATH. Terminals opened from now on find highlevel; this one does already."
            Write-Host 'Next: highlevel dev    (opens the console in your browser, to set up your stack and make your first project)'
        }
    } finally {
        Remove-Item -Recurse -Force -Path $tmp -ErrorAction SilentlyContinue
    }
}

# Everything runs from here, so that a download cut short runs nothing.
try {
    Install-Highlevel -Version $HighlevelVersion -Dir $HighlevelDir -NoPathUpdate:$HighlevelNoPathUpdate.IsPresent
} finally {
    Remove-Item -Path Function:\Install-Highlevel -ErrorAction SilentlyContinue
    Remove-Variable -Name HighlevelVersion, HighlevelDir, HighlevelNoPathUpdate -ErrorAction SilentlyContinue
}
