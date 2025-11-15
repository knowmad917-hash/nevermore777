param(
  [int]$Port = 5500,
  [string]$BindHost = '127.0.0.1',
  [string]$Username = 'Knowmad',
  [string]$Password = 'Aerisnova777'
)

try { $null = $Env:NEVERMORE_BASE } catch {}
if (-not $Env:NEVERMORE_BASE) {
  $Env:NEVERMORE_BASE = Split-Path -Parent $PSScriptRoot
}

function Test-Admin {
  $id = [Security.Principal.WindowsIdentity]::GetCurrent()
  $p = New-Object Security.Principal.WindowsPrincipal($id)
  return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

Write-Host ("Nevermore one-click start on http://{0}:{1}" -f $BindHost,$Port) -ForegroundColor Cyan
$isAdmin = Test-Admin
if ($isAdmin) {
  try {
    & netsh http delete urlacl url=("http://{0}:{1}/" -f $BindHost,$Port) | Out-Null
    & netsh http add urlacl url=("http://{0}:{1}/" -f $BindHost,$Port) user="%USERNAME%" | Out-Null
  } catch {}
  try { New-NetFirewallRule -DisplayName "Nevermore $Port" -Direction Inbound -Protocol TCP -LocalPort $Port -Action Allow -ErrorAction SilentlyContinue | Out-Null } catch {}
} else {
  Write-Host "Not admin: skipping URL ACL and firewall steps (okay for many setups)." -ForegroundColor Yellow
}

$server = Join-Path (Split-Path -Parent $PSScriptRoot) 'Server\nevermore_http.ps1'
if (-not (Test-Path $server)) { Write-Error "Server script not found at $server"; exit 1 }

$distIndex = Join-Path (Split-Path -Parent $PSScriptRoot) 'GUI\dist\index.html'
if (-not (Test-Path $distIndex)) {
  Write-Warning "GUI/dist is missing - run 'npm run build' inside GUI after installing dependencies."
}

Write-Host "Starting server..." -ForegroundColor Green
& $server -BindHost $BindHost -Port $Port -AutoPort:$false -Open -Username $Username -Password $Password
