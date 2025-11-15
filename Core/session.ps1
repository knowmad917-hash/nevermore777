function Initialize-Session {
    $session = @{
        id = [Guid]::NewGuid().ToString()
        startedAt = (Get-Date -Format 'yyyy-MM-ddTHH:mm:ss.fff')
        user = [Environment]::UserName
        machine = $env:COMPUTERNAME
        pid = $PID
        cwd = (Get-Location).Path
        psVersion = $PSVersionTable.PSVersion.ToString()
        modules = (Get-Module | Select-Object -ExpandProperty Name)
    }
    $paths = Get-NevermorePaths
    $file = Join-Path $paths.Memory 'current_session.json'
    $session | ConvertTo-Json | Set-Content -Path $file
    try {
        Add-MemoryExtended -Content 'SessionStarted' -Author 'System' -Type 'Session' -Context $session | Out-Null
    } catch {}
    return $session
}

function Update-SessionDoor {
    param([string]$Door,[hashtable]$Context)
    if (-not $Door) { return }
    $evt = @{ Door=$Door; When=(Get-Date -Format 'yyyy-MM-ddTHH:mm:ss.fff') }
    if ($Context) { $evt.Context = $Context }
    Add-MemoryExtended -Content ("Door:" + $Door) -Author 'System' -Type 'Door' -Context $evt | Out-Null
}
