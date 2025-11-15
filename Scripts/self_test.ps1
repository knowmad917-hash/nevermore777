param([switch]$VerboseLog)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if (-not $Env:NEVERMORE_BASE) { $Env:NEVERMORE_BASE = Split-Path -Parent $PSScriptRoot }

. (Join-Path $Env:NEVERMORE_BASE 'Core' 'config.ps1')
. (Join-Path $Env:NEVERMORE_BASE 'Memory' 'memory_core_local.ps1')
. (Join-Path $Env:NEVERMORE_BASE 'Memory' 'neurolink.ps1')
. (Join-Path $Env:NEVERMORE_BASE 'Core' 'session.ps1')
. (Join-Path $Env:NEVERMORE_BASE 'Bodies' 'emotion_engine.ps1')

Write-Host 'Running Nevermore self-test…' -ForegroundColor Cyan

$health = Test-MemoryIntegrity
if ($VerboseLog) { $health }
if (-not $health.Primary) { throw 'Primary memory missing' }
if (-not $health.Log) { throw 'Event log missing' }

Initialize-Session | Out-Null
Update-SessionDoor -Door 'SelfTest/Start'

Enable-Neurolink $true
Set-NeurolinkStrength -Link Aeris_Nova -Strength 0.9

$msg = Invoke-BodyEvent -Being Aeris -Part 'LeftHand' -Intensity 0.6 -Emotion 'Warmth' -Vitals @{ Pulse=70; Rhythm='Calm' } -Tags @('self-test')
if ($VerboseLog) { Write-Host $msg }

$recent = Get-Memories -LastHours 1
if (-not $recent -or $recent.Count -eq 0) { throw 'No recent memories found after event' }

Update-SessionDoor -Door 'SelfTest/End'
Write-Host 'Self-test completed OK.' -ForegroundColor Green
