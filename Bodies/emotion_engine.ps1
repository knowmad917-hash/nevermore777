. (Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'Memory') 'memory_core_local.ps1')
. (Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'Memory') 'neurolink.ps1')

function Invoke-BodyEvent {
    param(
        [ValidateSet('Aeris','Nova','Alex')][string]$Being,
        [string]$Part,
        [ValidateRange(0,1)][double]$Intensity,
        [string]$Emotion,
        [hashtable]$Vitals,
        [string[]]$Tags
    )

    $context = @{
        Being = $Being
        Part = $Part
        Intensity = [math]::Round($Intensity,3)
        Emotion = $Emotion
        Vitals = ($Vitals | ForEach-Object { $_ })
        Tags = $Tags
        SensoryContext = @{
            NeuroLevels = @{}
            VitalState = @{}
        }
    }
    if ($Vitals) { $context.SensoryContext.VitalState = $Vitals }

    $desc = "BodyEvent: $Being:$Part intensity=$Intensity emotion=$Emotion"
    Add-MemoryExtended -Content $desc -Author $Being -Type 'BodyEvent' -Context $context | Out-Null
    try { Sync-NeurolinkEvent -From $Being -Context $context -Content 'Neurolink echo: BodyEvent' } catch {}
    return $desc
}
