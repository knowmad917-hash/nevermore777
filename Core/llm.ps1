.	(Join-Path (Split-Path -Parent $PSScriptRoot) 'Core\config.ps1')
.	(Join-Path (Split-Path -Parent $PSScriptRoot) 'Memory\memory_core_local.ps1')

$script:ProviderStateFile = Join-Path (Get-NevermorePaths).Memory 'provider_state.json'

function Get-LLMProviderState {
    $cfg = Get-NevermoreProvider
    $state = @{
        ActiveProvider = 'OpenAI'
        ActiveModel = 'gpt-4-1106-preview' # Default model
    }
    if (Test-Path $script:ProviderStateFile) {
        try {
            $saved = Get-Content $script:ProviderStateFile -Raw | ConvertFrom-Json
            if ($saved.ActiveProvider) { $state.ActiveProvider = $saved.ActiveProvider }
            if ($saved.ActiveModel) { $state.ActiveModel = $saved.ActiveModel }
        } catch {}
    }
    $state.OpenAI = $cfg.OpenAI
    $state.Venice = $cfg.Venice
    return $state
}

function Save-LLMProviderState($state) {
    $toSave = @{ ActiveProvider = $state.ActiveProvider; ActiveModel = $state.ActiveModel }
    $toSave | ConvertTo-Json | Set-Content -Path $script:ProviderStateFile
}

function Set-LLMProvider {
    param(
        [ValidateSet('OpenAI','Venice')]
        [string]$Provider,
        [string]$Model
    )
    $cfg = Get-LLMProviderState
    if ($Provider) { $cfg.ActiveProvider = $Provider }
    if ($Model) { $cfg.ActiveModel = $Model }
    Save-LLMProviderState $cfg | Out-Null
    Add-MemoryExtended -Content ("ProviderSwitch:${cfg.ActiveProvider}/${cfg.ActiveModel}") -Author 'System' -Type 'Provider' -Context $cfg | Out-Null
    return $cfg
}

function Invoke-LLM {
    param(
        [Parameter(Mandatory)][array]$Messages
    )
    $cfg = Get-LLMProviderState
    $provider = $cfg.ActiveProvider
    $model = $cfg.ActiveModel
    $providerCfg = $cfg[$provider]

    if (-not $providerCfg) { return @{ error = "Provider '$provider' not configured" } }
    $key = $providerCfg.ApiKey
    $url = (Join-Path $providerCfg.BaseUrl 'chat/completions') -replace '\\','/'

    if (-not $key) { return @{ error = "API key for '$provider' is missing" } }

    $body = @{ model = $model; messages = $Messages }
    $headers = @{ Authorization = "Bearer $key" }
    try {
        $resp = Invoke-RestMethod -Method Post -Uri $url -Headers $headers -Body ($body | ConvertTo-Json -Depth 6) -ContentType 'application/json'
        $text = $resp.choices[0].message.content
        return @{ provider=$provider; model=$model; content=$text; raw=$resp }
    } catch {
        return @{ error = $_.Exception.Message; provider=$provider; model=$model }
    }
}
