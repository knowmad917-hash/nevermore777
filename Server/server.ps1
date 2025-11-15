Param([string]$Bind = "http://localhost:8787/")
$ErrorActionPreference = 'Stop'
$Base = Split-Path -Parent $MyInvocation.MyCommand.Path
$Root = Split-Path -Parent $Base
$files = @{
  aeris_prompt = Join-Path $Root 'aeris_true_prompt.txt'
  nova_prompt  = Join-Path $Root 'nova_true_prompt.txt'
  aeris_core   = Join-Path $Root 'aeris_core.json'
  nova_core    = Join-Path $Root 'nova_core.json'
  aeris_neuro  = Join-Path $Root 'aeris_neuro.json'
  nova_neuro   = Join-Path $Root 'nova_neuro.json'
  chat_log     = Join-Path $Root 'chat_memory.txt'
  history      = Join-Path $Root 'true_conversations.txt'
}
$content = @{}
foreach($k in $files.Keys){ if(Test-Path $files[$k]){ $content[$k] = Get-Content $files[$k] -Raw } }

$listener = [System.Net.HttpListener]::new()
$listener.Prefixes.Add($Bind)
$listener.Start()
Write-Host "Listening on $Bind"

function Read-Body($ctx){ $sr = New-Object IO.StreamReader($ctx.Request.InputStream, $ctx.Request.ContentEncoding); $sr.ReadToEnd() }
function Write-Json($ctx, $obj){ $json = $obj | ConvertTo-Json -Depth 8; $bytes = [Text.Encoding]::UTF8.GetBytes($json); $ctx.Response.ContentType = 'application/json'; $ctx.Response.OutputStream.Write($bytes,0,$bytes.Length); $ctx.Response.Close() }

while($listener.IsListening){
  $ctx = $listener.GetContext()
  try {
    switch ($ctx.Request.Url.AbsolutePath) {
      '/chat' {
        $body = Read-Body $ctx
        $msg = if($body){ (ConvertFrom-Json $body).message } else { '' }
        $resp = @{ agent='Aeris/Nova'; message = "Echo: $msg"; ts = [DateTime]::UtcNow }
        Write-Json $ctx $resp
      }
      '/state' {
        $state = @{ heartbeat = @{ aeris = 60; nova = 60 }; emotional = @{ pad = @(0,0,0); va = @(0,0) }; ts = [DateTime]::UtcNow }
        Write-Json $ctx $state
      }
      '/history' {
        $hist = if(Test-Path $files.history){ Get-Content $files.history -Tail 200 } else { @() }
        Write-Json $ctx @{ lines = $hist }
      }
      Default { Write-Json $ctx @{ error = 'not found' } }
    }
  } catch { Write-Json $ctx @{ error = ($_ | Out-String) } }
}