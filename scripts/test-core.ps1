# Runs the PatrolCore package tests on Windows (no Apple frameworks needed).
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
if (-not (Get-Command swift -ErrorAction SilentlyContinue)) {
    Write-Error "swift not found on PATH. Install the Swift 6.2+ toolchain for Windows from https://www.swift.org/install/windows/ (needs Visual Studio Build Tools), reopen the terminal, then re-run."
    exit 127
}
& swift test --package-path (Join-Path $root 'PatrolCore') @args
exit $LASTEXITCODE
