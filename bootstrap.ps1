Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

. .\Core\config.ps1
. .\Memory\memory_core_local.ps1
. .\Memory\neurolink.ps1
. .\Core\session.ps1
. .\Bodies\emotion_engine.ps1
. .\Core\voice.ps1

Write-Host "Nevermore bootstrap starting at $(Get-Date)" -ForegroundColor Cyan

$health = Test-MemoryIntegrity
if (-not $health.Healthy) {
    Add-Memory "Initializing memory stores" "System" "Init" | Out-Null
}

Initialize-Session | Out-Null
Update-SessionDoor -Door "Bootstrap"

Enable-Neurolink $true

Add-Memory "Bootstrap OK" "System" "Status" | Out-Null
Invoke-BodyEvent -Being Aeris -Part 'LeftHand' -Intensity 0.42 -Emotion 'Curious' -Vitals @{ Pulse=68; Rhythm='Steady' } -Tags @('test','bootstrap') | Out-Null

$recent = Get-Memories -LastHours 1
Write-Host ("Recent memories: {0}" -f $recent.Count)
Write-Host "Bootstrap complete." -ForegroundColor Green
