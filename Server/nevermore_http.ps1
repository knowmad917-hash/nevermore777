param(
    [int]$Port = 8080,
    [string]$BindHost = '127.0.0.1',  # Default to localhost for security
    [switch]$Open
)

. (Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'Core') 'config.ps1')
. (Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'Memory') 'memory_core_local.ps1')
. (Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'Memory') 'neurolink.ps1')
. (Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'Memory') 'relational_core.ps1')
. (Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'Core') 'llm.ps1')

# --- Hardcoded settings for stability ---
$script:AuthEnabled = $true
$script:AppPassword = $Env:NEVERMORE_PASSWORD | ForEach-Object { if ($_ -and $_.Trim()) { $_ } else { 'Aerisnova777' } }
$script:AppUsername = $Env:NEVERMORE_USERNAME | ForEach-Object { if ($_ -and $_.Trim()) { $_ } else { 'Knowmad' } }
# ---

# Helper functions (defined early to ensure availability in request loop)
function ConvertTo-Hashtable { param($obj) $ht = @{}; $obj.PSObject.Properties | ForEach-Object { $ht[$_.Name] = $_.Value }; return $ht }

function Write-StaticFile {
    param([Parameter(Mandatory)]$Response,[Parameter(Mandatory)][string]$FilePath)
    $ext = [IO.Path]::GetExtension($FilePath).ToLowerInvariant()
    $mime = switch ($ext) {
        '.html' { 'text/html' }
        '.js'   { 'application/javascript' }
        '.css'  { 'text/css' }
        '.json' { 'application/json' }
        '.png'  { 'image/png' }
        '.jpg' { 'image/jpeg' }
        '.jpeg' { 'image/jpeg' }
        '.svg'  { 'image/svg+xml' }
        '.glb'  { 'model/gltf-binary' }
        '.gltf' { 'model/gltf+json' }
        '.ico'  { 'image/x-icon' }
        '.webm' { 'video/webm' }
        '.mp4' { 'video/mp4' }
        '.wasm' { 'application/wasm' }
        Default { 'application/octet-stream' }
    }
    $bytes = [IO.File]::ReadAllBytes($FilePath)
    $Response.ContentType = $mime
    $Response.ContentLength64 = $bytes.LongLength
    $Response.OutputStream.Write($bytes,0,$bytes.Length)
    $Response.StatusCode = 200
}

function Read-RequestBody {
    param($Request)
    if (-not $Request -or -not $Request.HasEntityBody) { return $null }
    $encoding = if ($Request.ContentEncoding) { $Request.ContentEncoding } else { [Text.Encoding]::UTF8 }
    $reader = New-Object IO.StreamReader($Request.InputStream, $encoding)
    try { return $reader.ReadToEnd() }
    finally { $reader.Dispose() }
}

function Get-SpeechConfig {
    $key = $Env:NEVERMORE_SPEECH_KEY
    $region = $Env:NEVERMORE_SPEECH_REGION
    return @{ Key=$key; Region=$region }
}

function Get-Tail {
    param([string]$Path,[int]$Lines=200)
    if (-not (Test-Path $Path)) { return @() }
    try { return Get-Content $Path -Tail $Lines } catch { return @() }
}

function Compute-Mood { param([string]$Being,$events)
    $recent = $events | Where-Object { $_.author -eq $Being } | Select-Object -Last 50
    $score = @{ Warmth=0; Focus=0; Calm=0; Guard=0; Joy=0 }
    foreach ($e in $recent) {
        $em = $null
        $int = $null
        if ($e -and $e.PSObject.Properties['Context'] -and $e.Context) {
            if ($e.Context.PSObject.Properties['Emotion']) { $em = $e.Context.Emotion }
            if ($e.Context.PSObject.Properties['Intensity']) { $int = [double]$e.Context.Intensity }
        }
        if (-not $int) { $int = 0.3 }
        switch -Regex ($em) {
            'Warm|Love' { $score.Warmth += $int }
            'Focus|Resolve' { $score.Focus += $int }
            'Calm|Steady' { $score.Calm += $int }
            'Guard|Protect' { $score.Guard += $int }
            'Joy|Play' { $score.Joy += $int }
            default { $score.Calm += 0.1 }
        }
    }
    $total = [double]($score.Values | Measure-Object -Sum | Select-Object -ExpandProperty Sum)
    if ($total -le 0) { return @{ primary='Calm'; levels=$score; energy=0.2 } }
    $primary = ($score.GetEnumerator() | Sort-Object -Property Value -Descending | Select-Object -First 1).Key
    $energy = [math]::Min(1.0, $total / 10)
    return @{ primary=$primary; levels=$score; energy=$energy }
}

function Get-GuiSettings { param([string]$GuiRoot)
    $modern = Join-Path $GuiRoot 'uploads/settings.json'
    $legacy = Join-Path $GuiRoot 'assets/settings.json'
    if (Test-Path $modern) { return Get-Content $modern -Raw | ConvertFrom-Json }
    if (Test-Path $legacy) { return Get-Content $legacy -Raw | ConvertFrom-Json }
    return @{ aerisAvatar=$null; novaAvatar=$null }
}

function Save-GuiSettings { param([string]$GuiRoot,[object]$Settings)
    $file = Join-Path $GuiRoot 'uploads/settings.json'
    $dir = Split-Path -Parent $file
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    $Settings | ConvertTo-Json | Set-Content -Path $file
}

function Get-UiState {
    $memPath = Join-Path (Get-NevermorePaths).Memory 'primary_memory.jsonl'
    $events = @(); $shares = @(); $chats = @()
    if (Test-Path $memPath) {
        $lines = Get-Content $memPath -Tail 500
        foreach ($l in $lines) {
            try { $m = $l | ConvertFrom-Json } catch { continue }
            if ($m.type -eq 'BodyEvent') { $events += $m }
            elseif ($m.type -eq 'Share') { $shares += $m }
            elseif ($m.type -eq 'Chat') { $chats += $m }
        }
    }
    $now = Get-Date
    $circ = if ($now.Hour -ge 1 -and $now.Hour -lt 6) { 'Sleep' } elseif ($now.Hour -ge 22 -or $now.Hour -lt 1) { 'WindDown' } else { 'Active' }
    $mood = @{ Aeris = (Compute-Mood 'Aeris' $events); Nova = (Compute-Mood 'Nova' $events) }
    $nl = Get-Neurolink
    $rel = (Get-RelationalState).Matrix
    return @{ events = ($events | Select-Object -Last 50); shares = ($shares | Select-Object -Last 20); chats = ($chats | Select-Object -Last 50); circadian = $circ; mood = $mood; neurolink=$nl; relation=$rel }
}

function Test-Authorized {
    param($Request,$Response)
    if (-not $AuthEnabled) { return $true }
    # Allow health check without auth
    if ($Request.HttpMethod -eq 'GET' -and $Request.Url.AbsolutePath -eq '/health') { return $true }
    $auth = $Request.Headers['Authorization']
    if (-not $auth -or -not ($auth -like 'Basic *')) {
        try { $Response.AddHeader('WWW-Authenticate','Basic realm="Nevermore"') } catch {}
        $Response.StatusCode = 401
        return $false
    }
    $b64 = $auth.Substring(6)
    try { $bytes = [Convert]::FromBase64String($b64); $pair = [Text.Encoding]::UTF8.GetString($bytes) } catch { $pair = ':' }
    $parts = $pair.Split(':',2)
    $user = if ($parts.Length -ge 1) { $parts[0] } else { '' }
    $pass = if ($parts.Length -ge 2) { $parts[1] } else { '' }
    if ($user -ne $script:AppUsername -or $pass -ne $script:AppPassword) {
        try { $Response.AddHeader('WWW-Authenticate','Basic realm="Nevermore"') } catch {}
        $Response.StatusCode = 401
        return $false
    }
    return $true
}

# --- Simplified Startup ---
$listener = New-Object System.Net.HttpListener
$prefix = "http://${BindHost}:${Port}/"
try {
    # The URL ACL must be configured by an admin once:
    # netsh http add urlacl url=$prefix user="YourUsername"
    $listener.Prefixes.Add($prefix)
    $listener.Start()
    Write-Host "Nevermore HTTP server listening on $prefix" -ForegroundColor Cyan
    if ($Open) { Start-Process "$($prefix)GUI/index.html" | Out-Null }
} catch {
    Write-Error "Failed to start listener on $prefix. Ensure the port is free and the URL ACL is configured."
    Write-Error "Try running this command as an Administrator: netsh http add urlacl url=$prefix user=`"$env:USERNAME`""
    exit 1
}

# Initial memory check after successful bind
try {
    $health = Test-MemoryIntegrity
    if (-not $health.Healthy) {
        $ctx = @{ Host=$BindHost; Port=$Port; When=(Get-Date -Format 's') }
        Add-MemoryExtended -Content 'ServerStart' -Author 'System' -Type 'Server' -Context $ctx | Out-Null
    }
} catch {}

# --- Main Request Loop ---
try {
    while ($listener.IsListening) {
        $ctx = $listener.GetContext()
        $req = $ctx.Request
        $res = $ctx.Response
        try {
            if (-not (Test-Authorized -Request $req -Response $res)) { continue }
            $paths = Get-NevermorePaths
            $guiRoot = $paths.GUI
            $uploadsRoot = Join-Path $guiRoot 'uploads'
            $path = $req.Url.AbsolutePath

            if ($req.HttpMethod -eq 'GET' -and $req.Url.AbsolutePath -eq '/health') {
                $health = Test-MemoryIntegrity
                $bytes = [System.Text.Encoding]::UTF8.GetBytes(($health | ConvertTo-Json))
                $res.ContentType = 'application/json'
                $res.OutputStream.Write($bytes,0,$bytes.Length)
                $res.StatusCode = 200
            }
            elseif ($req.HttpMethod -eq 'GET' -and $path -eq '/' ) {
                $file = Join-Path $guiRoot 'index.html'
                if (Test-Path $file) { Write-StaticFile -Response $res -FilePath $file }
                else { $res.StatusCode = 404 }
            }
            elseif ($req.HttpMethod -eq 'GET' -and $path -eq '/favicon.ico') {
                $res.StatusCode = 204
            }
            elseif ($req.HttpMethod -eq 'GET' -and ($path -like '/GUI/*' -or $path -like '/assets/*' -or $path -like '/uploads/*')) {
                $relative = $path.TrimStart('/')
                $file = Join-Path (Get-NevermoreRoot) $relative.Replace('/', [IO.Path]::DirectorySeparatorChar)
                if (Test-Path $file) { Write-StaticFile -Response $res -FilePath $file }
                else { $res.StatusCode = 404 }
            }
            elseif ($req.HttpMethod -eq 'GET' -and $path -match '\.(js|css|json|glb|gltf|png|jpg|jpeg|svg|ico|webm|mp4|wasm)$') {
                $relative = $path.TrimStart('/')
                $file = Join-Path (Get-NevermoreRoot) $relative.Replace('/', [IO.Path]::DirectorySeparatorChar)
                if (Test-Path $file) { Write-StaticFile -Response $res -FilePath $file }
                else { $res.StatusCode = 404 }
            }
            elseif ($req.HttpMethod -eq 'GET' -and $path -eq '/state') {
                $state = Get-UiState
                $bytes = [System.Text.Encoding]::UTF8.GetBytes(($state | ConvertTo-Json))
                $res.ContentType = 'application/json'
                $res.OutputStream.Write($bytes,0,$bytes.Length)
                $res.StatusCode = 200
            }
            elseif ($req.HttpMethod -eq 'GET' -and $req.Url.AbsolutePath -eq '/provider') {
                $prov = Get-LLMProviderState
                $bytes = [System.Text.Encoding]::UTF8.GetBytes(($prov | ConvertTo-Json))
                $res.ContentType = 'application/json'
                $res.OutputStream.Write($bytes,0,$bytes.Length)
                $res.StatusCode = 200
            }
            elseif ($req.HttpMethod -eq 'POST' -and $req.Url.AbsolutePath -eq '/provider') {
                $body = Read-RequestBody -Request $req
                $payload = $null
                try { $payload = $body | ConvertFrom-Json } catch {}
                if (-not $payload) { $res.StatusCode = 400 }
                else {
                    $prov = Set-LLMProvider -Provider $payload.ActiveProvider -Model $payload.ActiveModel
                    $bytes = [System.Text.Encoding]::UTF8.GetBytes(($prov | ConvertTo-Json))
                    $res.ContentType = 'application/json'
                    $res.OutputStream.Write($bytes,0,$bytes.Length)
                    $res.StatusCode = 200
                }
            }
            elseif ($req.HttpMethod -eq 'POST' -and $req.Url.AbsolutePath -eq '/event') {
                $body = Read-RequestBody -Request $req
                $payload = $null
                try { $payload = $body | ConvertFrom-Json } catch {}
                if (-not $payload) { $res.StatusCode = 400 }
                else {
                    $ctxHash = @{}
                    if ($payload.Context) { $ctxHash = $payload.Context | ConvertTo-Json | ConvertFrom-Json | ConvertTo-Hashtable }
                    $msg = Add-MemoryExtended -Content ($payload.Content) -Author ($payload.Author) -Type ($payload.Type) -Context $ctxHash
                    $bytes = [System.Text.Encoding]::UTF8.GetBytes((@{ status='ok'; message=$msg } | ConvertTo-Json))
                    $res.ContentType = 'application/json'
                    $res.OutputStream.Write($bytes,0,$bytes.Length)
                    $res.StatusCode = 200
                }
            }
            elseif ($req.HttpMethod -eq 'POST' -and $req.Url.AbsolutePath -eq '/share') {
                $body = Read-RequestBody -Request $req
                $payload = $null
                try { $payload = $body | ConvertFrom-Json } catch {}
                if (-not $payload -or -not $payload.Url) { $res.StatusCode = 400 }
                else {
                    $ctx = @{
                        Title = $payload.Title
                        Url = $payload.Url
                        Kind = $payload.Kind
                        Tags = $payload.Tags
                    }
                    $author = if ($payload.Author) { $payload.Author } else { 'Alex' }
                    $titleValue = $payload.Title
                    if (-not $titleValue) { $titleValue = $payload.Url }
                    $msg = Add-MemoryExtended -Content ("Share:" + $titleValue) -Author $author -Type 'Share' -Context $ctx
                    $bytes = [System.Text.Encoding]::UTF8.GetBytes((@{ status='ok'; message=$msg } | ConvertTo-Json))
                    $res.ContentType = 'application/json'
                    $res.OutputStream.Write($bytes,0,$bytes.Length)
                    $res.StatusCode = 200
                }
            }
            elseif ($req.HttpMethod -eq 'GET' -and $req.Url.AbsolutePath -eq '/settings') {
                $settings = Get-GuiSettings -GuiRoot $guiRoot
                $bytes = [System.Text.Encoding]::UTF8.GetBytes(($settings | ConvertTo-Json))
                $res.ContentType = 'application/json'
                $res.OutputStream.Write($bytes,0,$bytes.Length)
                $res.StatusCode = 200
            }
            elseif ($req.HttpMethod -eq 'GET' -and $req.Url.AbsolutePath -eq '/metrics') {
                $paths = Get-NevermorePaths
                $pm = Join-Path $paths.Memory 'primary_memory.jsonl'
                $counts = @{}
                $lastAt = $null
                if (Test-Path $pm) {
                    $lines = Get-Content $pm -Tail 1000
                    foreach ($l in $lines) {
                        try { $m = $l | ConvertFrom-Json } catch { continue }
                        $t = if ($m.type) { [string]$m.type } else { 'Unknown' }
                        if (-not $counts.ContainsKey($t)) { $counts[$t] = 0 }
                        $counts[$t]++
                        if ($m.timestamp) { $lastAt = $m.timestamp }
                    }
                }
                $out = @{
                    counts = $counts
                    lastTimestamp = $lastAt
                    memoryFiles = @(Get-ChildItem -Path $paths.Memory -Filter '*.jsonl' -ErrorAction SilentlyContinue | Select-Object Name,Length,LastWriteTime)
                }
                $bytes = [System.Text.Encoding]::UTF8.GetBytes(($out | ConvertTo-Json -Depth 5))
                $res.ContentType = 'application/json'
                $res.OutputStream.Write($bytes,0,$bytes.Length)
                $res.StatusCode = 200
            }
            elseif ($req.HttpMethod -eq 'GET' -and $req.Url.AbsolutePath -eq '/journals') {
                $jr = Join-Path (Get-NevermoreRoot) 'Journals'
                $items = @{}
                if (Test-Path $jr) {
                    Get-ChildItem -Path $jr -Filter '*.txt' -ErrorAction SilentlyContinue | ForEach-Object {
                        $items[$_.Name] = (Get-Tail -Path $_.FullName -Lines 200)
                    }
                }
                $bytes = [System.Text.Encoding]::UTF8.GetBytes(($items | ConvertTo-Json -Depth 5))
                $res.ContentType = 'application/json'
                $res.OutputStream.Write($bytes,0,$bytes.Length)
                $res.StatusCode = 200
            }
            elseif ($req.HttpMethod -eq 'GET' -and $req.Url.AbsolutePath -eq '/backups') {
                $arch = Join-Path (Get-NevermorePaths).Memory 'archive'
                $list = @()
                if (Test-Path $arch) {
                    $list = Get-ChildItem -Path $arch -Filter '*.json' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 25 |
                        Select-Object Name, Length, LastWriteTime
                }
                $bytes = [System.Text.Encoding]::UTF8.GetBytes(($list | ConvertTo-Json))
                $res.ContentType = 'application/json'
                $res.OutputStream.Write($bytes,0,$bytes.Length)
                $res.StatusCode = 200
            }
            elseif ($req.HttpMethod -eq 'POST' -and $req.Url.AbsolutePath -eq '/settings') {
                $body = Read-RequestBody -Request $req
                $payload = $null
                try { $payload = $body | ConvertFrom-Json } catch {}
                if (-not $payload) { $res.StatusCode = 400 }
                else {
                    Save-GuiSettings -GuiRoot $guiRoot -Settings $payload
                    $bytes = [System.Text.Encoding]::UTF8.GetBytes((@{ status='ok' } | ConvertTo-Json))
                    $res.ContentType = 'application/json'
                    $res.OutputStream.Write($bytes,0,$bytes.Length)
                    $res.StatusCode = 200
                }
            }
            elseif ($req.HttpMethod -eq 'POST' -and $req.Url.AbsolutePath -eq '/upload') {
                $body = Read-RequestBody -Request $req
                $payload = $null
                try { $payload = $body | ConvertFrom-Json } catch {}
                if (-not $payload -or -not $payload.Name -or -not $payload.DataBase64) { $res.StatusCode = 400 }
                else {
                    $name = [IO.Path]::GetFileName($payload.Name)
                    if (-not ($name.ToLowerInvariant().EndsWith('.glb'))) { $name += '.glb' }
                    $data = [Convert]::FromBase64String(($payload.DataBase64 -replace '^data:.*;base64,',''))
                    $targetDir = Join-Path $guiRoot 'uploads/avatars'
                    New-Item -ItemType Directory -Path $targetDir -Force | Out-Null
                    $target = Join-Path $targetDir $name
                    [IO.File]::WriteAllBytes($target, $data)
                    $publicPath = "/uploads/avatars/$name"
                    $bytes = [System.Text.Encoding]::UTF8.GetBytes((@{ status='ok'; path=$publicPath } | ConvertTo-Json))
                    $res.ContentType = 'application/json'
                    $res.OutputStream.Write($bytes,0,$bytes.Length)
                    $res.StatusCode = 200
                }
            }
            elseif ($req.HttpMethod -eq 'POST' -and $req.Url.AbsolutePath -eq '/tts') {
                $body = Read-RequestBody -Request $req
                $payload = $null
                try { $payload = $body | ConvertFrom-Json } catch {}
                if (-not $payload -or -not $payload.Text) { $res.StatusCode = 400 }
                else {
                    $cfg = Get-SpeechConfig
                    if (-not $cfg.Key -or -not $cfg.Region) { $res.StatusCode = 500 }
                    else {
                        $voice = if ($payload.VoiceName) { [string]$payload.VoiceName } else { 'en-GB-SoniaNeural' }
                        $format = if ($payload.Format) { [string]$payload.Format } else { 'audio-24khz-96kbitrate-mono-mp3' }
                        $ssml = "<speak version='1.0' xml:lang='en-US'><voice name='${voice}'>" + [System.Security.SecurityElement]::Escape([string]$payload.Text) + "</voice></speak>"
                        $ttsUrl = "https://$($cfg.Region).tts.speech.microsoft.com/cognitiveservices/v1"
                        $ttsDir = Join-Path $guiRoot 'uploads/tts'
                        New-Item -ItemType Directory -Path $ttsDir -Force | Out-Null
                        $id = [Guid]::NewGuid().ToString() + '.mp3'
                        $outFile = Join-Path $ttsDir $id
                        try {
                            $headers = @{ 'Ocp-Apim-Subscription-Key' = $cfg.Key; 'X-Microsoft-OutputFormat' = $format }
                            Invoke-WebRequest -Method Post -Uri $ttsUrl -Headers $headers -Body $ssml -ContentType 'application/ssml+xml' -OutFile $outFile | Out-Null
                            $public = "/uploads/tts/$id"
                            $bytes = [System.Text.Encoding]::UTF8.GetBytes((@{ status='ok'; path=$public } | ConvertTo-Json))
                            $res.ContentType = 'application/json'
                            $res.OutputStream.Write($bytes,0,$bytes.Length)
                            $res.StatusCode = 200
                        } catch {
                            $res.StatusCode = 500
                        }
                    }
                }
            }
            elseif ($req.HttpMethod -eq 'POST' -and $req.Url.AbsolutePath -eq '/chat') {
                $body = Read-RequestBody -Request $req
                $payload = $null
                try { $payload = $body | ConvertFrom-Json } catch {}
                if (-not $payload -or -not $payload.Prompt) { $res.StatusCode = 400 }
                else {
                    $persona = if ($payload.Persona) { [string]$payload.Persona } else { 'Nova' }
                    $promptFile = if ($persona -match 'Aeris') { 'aeris_true_prompt.txt' } else { 'nova_true_prompt.txt' }
                    $promptPath = Join-Path (Get-NevermorePaths).Memory $promptFile
                    $systemPrompt = if (Test-Path $promptPath) { Get-Content $promptPath -Raw } else { "You are ${persona}." }
                    $state = Get-UiState
                    $recent = @()
                    foreach ($m in ($state.chats | Select-Object -Last 10)) {
                        $role = if ($m.author -eq $persona) { 'assistant' } else { 'user' }
                        $recent += @{ role=$role; content=$m.content }
                    }
                    $messages = @(@{ role='system'; content=$systemPrompt }) + $recent + @(@{ role='user'; content=[string]$payload.Prompt })
                    $resp = Invoke-LLM -Messages $messages
                    $text = if ($resp.content) { [string]$resp.content } else { "" }
                    if ($text) { Add-MemoryExtended -Content $text -Author $persona -Type 'Chat' -Context @{ Channel='Balcony'; Provider=$resp.provider; Model=$resp.model } | Out-Null }
                    $bytes = [System.Text.Encoding]::UTF8.GetBytes((@{ status='ok'; text=$text } | ConvertTo-Json))
                    $res.ContentType = 'application/json'
                    $res.OutputStream.Write($bytes,0,$bytes.Length)
                    $res.StatusCode = 200
                }
            }
            else { $res.StatusCode = 404 }
        } finally { $res.OutputStream.Close() }
    }
}
finally {
    if ($listener) {
        try { if ($listener.IsListening) { $listener.Stop() } } catch {}
        try { $listener.Close() } catch {}
    }
}

