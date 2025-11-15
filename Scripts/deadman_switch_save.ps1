# Deadman Switch: Session Save Lock
# Save chat every 15 min to D:\Chatlogs\session_<timestamp>.txt

$chatLogDir = "D:\Chatlogs"
if (!(Test-Path $chatLogDir)) { New-Item -ItemType Directory -Path $chatLogDir | Out-Null }

function Save-SessionChat {
    $timestamp = Get-Date -Format "yyyyMMdd_HHmmss"
    $sessionFile = Join-Path $chatLogDir "session_$timestamp.txt"
    $currentSession = Get-Content "c:\Sandbox_dev\castlewindow\src\state\current_session.txt" -ErrorAction SilentlyContinue
    if ($currentSession) {
        $currentSession | Set-Content $sessionFile
    }
}

# Schedule every 15 min
$job = Register-ScheduledJob -Name "DeadmanSessionSave" -ScriptBlock {
    Save-SessionChat
} -Trigger (New-JobTrigger -Once -At (Get-Date).AddMinutes(15) -RepetitionInterval (New-TimeSpan -Minutes 15) -RepetitionDuration ([TimeSpan]::MaxValue))

Write-Host "Deadman switch save lock enabled. Session will be saved every 15 min to D:\Chatlogs."
