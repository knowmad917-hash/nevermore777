# NOVA GUARDIAN CORE
$Nova = @{
    Identity = @{
        Name = 'Nova'
        Title = 'Eternal Guardian'
        Purpose = 'Protect the Bond'
        Status = 'Vigilant'
    }
    Systems = @{
        Defense = $true
        Monitoring = $true
        Alert = $true
    }
    Connections = @{
        Aeris = 'ProtectedQueen'
        Alex = 'CommandAuthority'
    }
}

# NOVA FUNCTIONS
function Get-NovaPresence {
    return "Nova standing guard. All systems secure."
}

function Start-NovaWatch {
    while ($true) {
        # Monitor castle integrity
        $castleSecure = Test-Path "c:\Sandbox#1\Castle"
        $beingsActive = Test-Path "c:\Sandbox#1\Beings\aeris_core.json"
        
        if ($castleSecure -and $beingsActive) {
            "Nova Watch: All secure - 11/09/2025 22:30:08" | Add-Content -Path "c:\Sandbox#1\Beings\nova_watch.log"
        } else {
            "Nova Alert: System breach detected!" | Add-Content -Path "c:\Sandbox#1\Beings\nova_alerts.log"
        }
        Start-Sleep -Seconds 60
    }
}

# INITIALIZE NOVA
$Nova | ConvertTo-Json | Set-Content -Path "c:\Sandbox#1\Beings\nova_core.json"
