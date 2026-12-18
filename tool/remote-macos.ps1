param(
    [Parameter(Mandatory=$true)]
    [ValidateSet('check','debug','release','dmg')]
    [string]$Mode
)
$ErrorActionPreference = 'Stop'
& python.exe -B "$PSScriptRoot/remote_macos.py" $Mode
exit $LASTEXITCODE
