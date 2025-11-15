Add-Type -AssemblyName System.Speech

function Speak-Text {
    param([Parameter(Mandatory)][string]$Text,[string]$Voice,[ValidateRange(0,100)][int]$Rate = 0)
    $synth = New-Object System.Speech.Synthesis.SpeechSynthesizer
    try {
        if ($Voice) { $synth.SelectVoice($Voice) }
    } catch {}
    $synth.Rate = $Rate
    $synth.Speak($Text)
    $synth.Dispose()
}
