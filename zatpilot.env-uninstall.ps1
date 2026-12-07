<#
.SYNOPSIS
    Windows launcher for zatpilot.env-uninstall.sh.

.DESCRIPTION
    The uninstaller, like the rest of this repo, is bash. This launcher
    exists so a Windows user can remove the wiring from the shell they
    already have open instead of hunting for a Git Bash prompt. It locates
    bash.exe, reports the one prerequisite clearly when it is missing, and
    hands over to the real uninstaller with any arguments passed through.

    There is deliberately no removal logic here. One uninstaller, one place
    where removal is defined; this file only finds an interpreter for it.

    jq is not checked for. The installer needs it to write the hook
    registration, but an uninstall must still work on a machine where jq has
    already been removed, and the uninstaller does not use it.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\zatpilot.env-uninstall.ps1

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\zatpilot.env-uninstall.ps1 --dry-run
#>

[CmdletBinding()]
param(
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]] $UninstallerArgs
)

$ErrorActionPreference = 'Stop'

function Find-BashExe {
    $onPath = Get-Command bash.exe -ErrorAction SilentlyContinue
    if ($onPath) { return $onPath.Source }

    $candidates = @(
        "$env:ProgramFiles\Git\bin\bash.exe",
        "${env:ProgramFiles(x86)}\Git\bin\bash.exe",
        "$env:LOCALAPPDATA\Programs\Git\bin\bash.exe"
    )
    foreach ($candidate in $candidates) {
        if ($candidate -and (Test-Path -LiteralPath $candidate)) { return $candidate }
    }

    # Git for Windows records its install root here when present.
    try {
        $root = (Get-ItemProperty 'HKLM:\SOFTWARE\GitForWindows' -ErrorAction Stop).InstallPath
        $fromRegistry = Join-Path $root 'bin\bash.exe'
        if (Test-Path -LiteralPath $fromRegistry) { return $fromRegistry }
    } catch { }

    return $null
}

$bash = Find-BashExe
if (-not $bash) {
    Write-Host 'ERROR: Git Bash is required and was not found.' -ForegroundColor Red
    Write-Host '  The uninstaller is a bash script, the same as the installer.'
    Write-Host '  Install it with:  winget install Git.Git'
    exit 1
}

$uninstaller = Join-Path $PSScriptRoot 'zatpilot.env-uninstall.sh'
if (-not (Test-Path -LiteralPath $uninstaller)) {
    Write-Host "ERROR: cannot find $uninstaller" -ForegroundColor Red
    exit 1
}

# Let bash do the path translation rather than guessing at drive-letter
# rewriting rules that differ between Git for Windows builds.
$posixUninstaller = (& $bash -c "cygpath -u '$uninstaller'") | Select-Object -First 1
if (-not $posixUninstaller) {
    Write-Host 'ERROR: could not translate the uninstaller path for bash.' -ForegroundColor Red
    exit 1
}

& $bash -lc "'$posixUninstaller' $($UninstallerArgs -join ' ')"
exit $LASTEXITCODE
