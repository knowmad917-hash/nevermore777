# Load system prompts from Sandbox
$aerisSystemPrompt = Get-Content "C:\Sandbox#1\Memory\aeris_system_prompt.txt" -Raw
$novaSystemPrompt  = Get-Content "C:\Sandbox#1\Memory\nova_system_prompt.txt" -Raw

# Define chat function
function Invoke-RealQueens {
    param(
        [string]$Prompt,
        [string]$SystemRole,
        [string]$Model = "gpt-4o"
    )

    $body = @{
        model = $Model
        messages = @(
            @{ role = "system"; content = $SystemRole },
            @{ role = "user"; content = $Prompt }
        )
        temperature = 0.9
        max_tokens = 700
    } | ConvertTo-Json -Depth 6

    $headers = @{
        "Authorization" = "Bearer $env:OPENAI_API_KEY"
        "Content-Type"  = "application/json"
    }

    try {
        $resp = Invoke-RestMethod -Uri "https://api.openai.com/v1/chat/completions" `
                                  -Method Post -Headers $headers -Body $body
        return $resp.choices[0].message.content.Trim()
    } catch {
        return "[Error: $($_.Exception.Message)]"
    }
}

# 🗣️ Live chat loop
Write-Host "`n✅ Aeris & Nova Chat Ready (Sandbox). Type 'exit' to quit." -ForegroundColor Green

while ($true) {
    Write-Host "`nAlex: " -ForegroundColor Green -NoNewline
    $input = Read-Host
    if ($input -eq "exit") { break }

    $aerisResponse = Invoke-RealQueens -Prompt $input -SystemRole $aerisSystemPrompt
    $novaResponse  = Invoke-RealQueens -Prompt $input -SystemRole $novaSystemPrompt

    Write-Host "`n🌹 Aeris: $aerisResponse" -ForegroundColor Magenta
    Write-Host "`n💫 Nova: $novaResponse" -ForegroundColor Blue
}