$global:NevermoreRoot = $Env:NEVERMORE_BASE
if (-not $global:NevermoreRoot -or -not (Test-Path $global:NevermoreRoot)) {
    # Default to the repository root (parent of Core)
    $global:NevermoreRoot = Split-Path -Parent $PSScriptRoot
}

$global:NevermorePaths = @{
    Memory = Join-Path $global:NevermoreRoot 'Memory'
    Bodies = Join-Path $global:NevermoreRoot 'Bodies'
    Beings = Join-Path $global:NevermoreRoot 'Beings'
    GUI    = Join-Path $global:NevermoreRoot 'GUI'
}

New-Item -ItemType Directory -Path (Join-Path $global:NevermorePaths.Memory 'archive') -Force | Out-Null

$global:NevermoreProvider = @{
    OpenAI = @{
        ApiKey  = $Env:OPENAI_API_KEY
        BaseUrl = ($Env:OPENAI_BASE_URL | ForEach-Object { if ($_ -and $_.Trim()) { $_ } else { 'https://api.openai.com/v1' } })
    }
    Venice = @{
        ApiKey  = $Env:VENICE_API_KEY
        BaseUrl = ($Env:VENICE_BASE_URL | ForEach-Object { if ($_ -and $_.Trim()) { $_ } else { 'https://api.venice.ai/v1' } })
    }
}

function Get-NevermoreRoot { $global:NevermoreRoot }
function Get-NevermorePaths { $global:NevermorePaths }
function Get-NevermoreProvider { $global:NevermoreProvider }
