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
#
# Then, at a terminal, it goes on to what your first app needs: it asks which
# kind of app you will make (PHP, Go or Rust), shows which of its tools are
# here (PHP and Composer, Node.js, pnpm, the Laravel CLI, Go, Rust), and asks
# y/n before installing each one that is missing, with its own installer or
# with winget.
# `highlevel setup` is that step, and can be run again at any time. -NoSetup
# (or HIGHLEVEL_SETUP=no) leaves it out; -Yes (or HIGHLEVEL_SETUP=yes) answers
# yes to each; -Stack php|go|rust and -Agent claude|opencode|grok|none (or
# HIGHLEVEL_STACK and HIGHLEVEL_AGENT) answer its two questions.

# Run with `irm | iex`, this script runs in your own session. Its options
# are named so as not to touch your variables (-Version is $HighlevelVersion),
# and it takes them, and its function, away when it ends.
param(
    [Alias('Version')] [string] $HighlevelVersion = $env:HIGHLEVEL_VERSION,
    [Alias('Dir')] [string] $HighlevelDir = $env:HIGHLEVEL_INSTALL_DIR,
    [Alias('NoPathUpdate')] [switch] $HighlevelNoPathUpdate,
    [Alias('Stack')] [string] $HighlevelStack = $env:HIGHLEVEL_STACK,
    [Alias('Agent')] [string] $HighlevelAgent = $env:HIGHLEVEL_AGENT,
    [Alias('Yes')] [switch] $HighlevelYes,
    [Alias('NoSetup')] [switch] $HighlevelNoSetup
)

function Install-Highlevel {
    param([string] $Version, [string] $Dir, [bool] $NoPathUpdate, [string] $Stack, [string] $Agent, [string] $Setup)

    $ErrorActionPreference = 'Stop'
    # Windows PowerShell draws a progress bar so slowly that it slows the download.
    $ProgressPreference = 'SilentlyContinue'
    # Windows PowerShell 5.1 may not offer TLS 1.2 unless asked, and GitHub needs it.
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

    if (-not $Setup) { $Setup = 'ask' }
    if (@('ask', 'yes', 'no') -notcontains $Setup) { throw "HIGHLEVEL_SETUP is ask, yes or no, not $Setup." }
    if ($Stack -and @('php', 'go', 'rust') -notcontains $Stack) { throw "-Stack is php, go or rust, not $Stack." }
    if ($Agent -and @('claude', 'opencode', 'grok', 'none') -notcontains $Agent) { throw "-Agent is claude, opencode, grok or none, not $Agent." }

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
        if (-not $onPath -and -not $NoPathUpdate) {
            $newPath = if ($userPath) { "$Dir;$userPath" } else { $Dir }
            [Environment]::SetEnvironmentVariable('Path', $newPath, 'User')
            $env:Path = "$Dir;$env:Path"
            Write-Host "Put $Dir on your PATH. Terminals opened from now on find highlevel; this one does already."
            $onPath = $true
        }

        # What your first app needs, after Highlevel itself: `highlevel setup`
        # shows which tools are here and installs the ones that are missing,
        # asking y/n before each. A release before 0.3.0 has no such command:
        # its console's Setup installs the tools.
        $asked = $false
        $missing = $false
        if ($Setup -ne 'no') {
            $has = $false
            try {
                & $installedExe setup --help *> $null
                $has = $LASTEXITCODE -eq 0
            } catch {
                $has = $false
            }
            if ($has) {
                $more = @()
                if ($Stack) { $more += @('--stack', $Stack) }
                if ($Agent) { $more += @('--agent', $Agent) }
                if ($Setup -eq 'yes') {
                    Write-Host ''
                    & $installedExe setup --yes @more
                    $missing = $LASTEXITCODE -ne 0
                    $asked = $true
                } elseif (-not $env:CI -and [Environment]::UserInteractive -and -not [Console]::IsInputRedirected -and -not [Console]::IsOutputRedirected) {
                    Write-Host ''
                    & $installedExe setup @more
                    $asked = $true
                }
            }
        }

        if ($onPath) {
            # `highlevel setup` has said what is next.
            if (-not $asked) {
                Write-Host 'Next: highlevel dev    (opens the console in your browser, to set up your stack and make your first project)'
                Write-Host 'Or: highlevel setup    (installs what your stack needs from the terminal, asking before each)'
            }
        } else {
            Write-Host ''
            Write-Host "$Dir is not on your PATH. Add it in Settings, under Environment Variables, or run:"
            Write-Host ''
            Write-Host "  [Environment]::SetEnvironmentVariable('Path', `"$Dir;`" + [Environment]::GetEnvironmentVariable('Path', 'User'), 'User')"
        }
        # Asked to install without asking, and something is still missing: say so to what ran this.
        if ($missing) {
            throw 'Highlevel is installed, and some of what the stack needs is not: `highlevel setup` says which.'
        }
    } finally {
        Remove-Item -Recurse -Force -Path $tmp -ErrorAction SilentlyContinue
    }
}

# Everything runs from here, so that a download cut short runs nothing.
try {
    Install-Highlevel -Version $HighlevelVersion -Dir $HighlevelDir -NoPathUpdate:$HighlevelNoPathUpdate.IsPresent `
        -Stack $HighlevelStack -Agent $HighlevelAgent `
        -Setup $(if ($HighlevelNoSetup.IsPresent) { 'no' } elseif ($HighlevelYes.IsPresent) { 'yes' } else { $env:HIGHLEVEL_SETUP })
} finally {
    Remove-Item -Path Function:\Install-Highlevel -ErrorAction SilentlyContinue
    Remove-Variable -Name HighlevelVersion, HighlevelDir, HighlevelNoPathUpdate, HighlevelStack, HighlevelAgent, HighlevelYes, HighlevelNoSetup -ErrorAction SilentlyContinue
}
