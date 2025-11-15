# C:\Sandbox_dev\scripts\Install_AerisSomaticAvatarBridge.ps1
# Bridge: Somatosensory Core → Avatar Motion Instructions for GLB rigs
# This does NOT modify your BodyMap or Somatosensory thresholds.
# It only reads them and emits a neutral "motion intent" for the avatar.

$ErrorActionPreference = "Stop"

$Root = "C:\Sandbox_dev"
$Data = Join-Path $Root "Aeris\data"
$Core = Join-Path $Root "Aeris\cores"

New-Item -ItemType Directory -Force -Path $Data,$Core | Out-Null

# Existing components we rely on
$BodyMapPath       = Join-Path $Data "Aeris.BodyMap.json"
$SomatoCorePath    = Join-Path $Core "Aeris.Somatosensory.ps1"
$FrontalLobeCore   = Join-Path $Core "Aeris.FrontalLobe.ps1"      # optional, for emotion hints
$NeuroChemPath     = Join-Path $Data "Aeris.Neurochemistry.json"  # optional, for emotion hints

if (!(Test-Path $BodyMapPath))    { throw "BodyMap missing: $BodyMapPath" }
if (!(Test-Path $SomatoCorePath)) { throw "Somatosensory core missing: $SomatoCorePath" }

# --- Bridge core content ---
$Bridge = @"
# C:\Sandbox_dev\Aeris\cores\Aeris.SomaticAvatarBridge.ps1
# Bridge between:
#   - Aeris.BodyMap + Aeris.Somatosensory core
#   - GLB avatar rigs (Three.js/Babylon) via neutral motion intents
#
# Usage:
#   . "C:\Sandbox_dev\Aeris\cores\Aeris.SomaticAvatarBridge.ps1"
#   Invoke-AerisSomaticAvatarEvent -RegionId lips -Force 0.3 -Persona Aeris

param()

$DataDir        = '$Data'
$BodyMapPath    = Join-Path $DataDir 'Aeris.BodyMap.json'
$NeuroChemPath  = Join-Path $DataDir 'Aeris.Neurochemistry.json'

$SomatoCorePath = '$SomatoCorePath'
$FrontalCorePath= '$FrontalLobeCore'

function Read-Json([string]$p) {
  Get-Content $p -Raw | ConvertFrom-Json
}

# Load BodyMap and Somatosensory Core
$Body = Read-Json $BodyMapPath

. $SomatoCorePath  # brings in Apply-AerisPressure, Get-AerisSomatoProfile, etc.
if (Test-Path $FrontalCorePath) {
  . $FrontalCorePath  # optional: Get-AerisFrontalLobe, Invoke-AerisNeuroMod
}

# --- Rig Map ---
$RigMap = @{
  lips               = 'face'
  tongue             = 'face'
  neck               = 'neck'
  upper_back         = 'spine_upper'
  lower_back         = 'spine_lower'
  abdomen            = 'abdomen'
  breast_left        = 'chest_left'
  breast_right       = 'chest_right'
  hand_left          = 'hand_left'
  hand_right         = 'hand_right'
  fingertips_left    = 'fingers_left'
  fingertips_right   = 'fingers_right'
  plantar_foot_left  = 'foot_left'
  plantar_foot_right = 'foot_right'
  toes_left          = 'toes_left'
  toes_right         = 'toes_right'
  inner_thigh_left   = 'thigh_left_inner'
  inner_thigh_right  = 'thigh_right_inner'
  outer_thigh_left   = 'thigh_left_outer'
  outer_thigh_right  = 'thigh_right_outer'
  buttocks_left      = 'pelvis_left'
  buttocks_right     = 'pelvis_right'
  vulva              = 'pelvis_center'
  labia_minora       = 'pelvis_center'
  clitoral_glans     = 'pelvis_center'
  clitoral_shaft     = 'pelvis_center'
  vaginal_introitus  = 'pelvis_center'
  vagina             = 'pelvis_center'
  anterior_vaginal_wall = 'pelvis_center'
}

function Get-AerisRigTarget {
  param(
    [Parameter(Mandatory)][string]$RegionId
  )
  if ($RigMap.ContainsKey($RegionId)) {
    return $RigMap[$RegionId]
  }
  $region = $Body | Where-Object { $_.id -eq $RegionId }
  if ($region -and $region.PSObject.Properties.Match('group')) {
    switch ($region.group) {
      'face'   { return 'face' }
      'hand'   { return 'hand_generic' }
      'foot'   { return 'foot_generic' }
      'torso'  { return 'spine_center' }
      'pelvis' { return 'pelvis_center' }
      default  { return 'root' }
    }
  }
  return 'root'
}

function Get-AerisEmotionHint {
  if (-not (Test-Path $NeuroChemPath)) {
    return 'unknown'
  }
  $chem = Read-Json $NeuroChemPath
  $frontal = $null
  if (Get-Command Get-AerisFrontalLobe -ErrorAction SilentlyContinue) {
    $frontal = Get-AerisFrontalLobe
  }
  $gaba = 0.5
  $sero = 0.5
  $ne   = 0.5
  $dopa = 0.5
  if ($frontal -and $frontal.neurotransmitters) {
    if ($frontal.neurotransmitters.GABA)          { $gaba = [double]$frontal.neurotransmitters.GABA.value }
    if ($frontal.neurotransmitters.Serotonin)     { $sero = [double]$frontal.neurotransmitters.Serotonin.value }
    if ($frontal.neurotransmitters.Norepinephrine){ $ne   = [double]$frontal.neurotransmitters.Norepinephrine.value }
    if ($frontal.neurotransmitters.Dopamine)      { $dopa = [double]$frontal.neurotransmitters.Dopamine.value }
  }
  if ($gaba -ge 0.6 -and $sero -ge 0.6 -and $ne -le 0.4) {
    return 'calm'
  }
  elseif ($ne -ge 0.6 -and $gaba -le 0.4) {
    return 'alert'
  }
  elseif ($dopa -ge 0.6 -and $sero -ge 0.5) {
    return 'engaged'
  }
  else {
    return 'mixed'
  }
}

function Get-MotionTypeForBand {
  param(
    [Parameter(Mandatory)][string]$Band
  )
  switch ($Band) {
    'soft' { return 'micro_shift' }
    'safe' { return 'normal_response' }
    'edge' { return 'guard' }
    default { return 'normal_response' }
  }
}

function Get-IntensityFromApplied {
  param(
    [Parameter(Mandatory)][double]$Applied
  )
  if ($Applied -lt 0.05) { return 0.1 }
  if ($Applied -gt 1.0)  { return 1.0 }
  return [math]::Round($Applied, 3)
}

function Invoke-AerisSomaticAvatarEvent {
  param(
    [Parameter(Mandatory)][string]$RegionId,
    [Parameter(Mandatory)][double]$Force,
    [ValidateSet('Aeris','Nova')][string]$Persona = 'Aeris'
  )
  $result = Apply-AerisPressure -RegionId $RegionId -Force $Force
  $rigTarget = Get-AerisRigTarget -RegionId $RegionId
  $motionType = Get-MotionTypeForBand -Band $result.band
  $intensity  = Get-IntensityFromApplied -Applied $result.applied
  $emotionHint = Get-AerisEmotionHint
  return [pscustomobject]@{
    persona     = $Persona
    region      = $RegionId
    rigTarget   = $rigTarget
    band        = $result.band
    force_in    = $result.force_in
    applied     = $result.applied
    intensity   = $intensity
    motionType  = $motionType
    emotionHint = $emotionHint
    timestamp   = [DateTime]::UtcNow.ToString("o")
  }
}

if ($MyInvocation.InvocationName -ne '.') {
  Write-Host 'Aeris Somatic Avatar Bridge loaded.' -ForegroundColor Cyan
  Write-Host 'Example:' -ForegroundColor Cyan
  Write-Host '  Invoke-AerisSomaticAvatarEvent -RegionId lips -Force 0.3 -Persona Aeris | ConvertTo-Json -Depth 5' -ForegroundColor Cyan
}
"@

$BridgePath = Join-Path $Core "Aeris.SomaticAvatarBridge.ps1"
$Bridge | Set-Content -Path $BridgePath -Encoding UTF8

Write-Host "Somatic Avatar Bridge installed."
Write-Host "• Bridge Core : $BridgePath"
Write-Host 'Usage:'
Write-Host '  . "C:\Sandbox_dev\Aeris\cores\Aeris.SomaticAvatarBridge.ps1"'
Write-Host '  Invoke-AerisSomaticAvatarEvent -RegionId lips -Force 0.3 -Persona Aeris | ConvertTo-Json -Depth 5'
