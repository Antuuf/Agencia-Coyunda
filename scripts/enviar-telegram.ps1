param(
    [ValidateSet("todas", "manana", "resultados", "atrasados", "efemeride", "pozos")]
    [string]$Tipo = "todas",
    [switch]$SoloSiPublicado,
    [switch]$Simular
)

$ErrorActionPreference = "Stop"

try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
} catch {}

$Root = Split-Path -Parent $PSScriptRoot
$DatosPath = Join-Path $Root "data\datos-del-dia.json"
$LocalConfigPath = Join-Path $Root "config\telegram.json"

# Unicode constants (keep source strictly ASCII for PS 5.1 safety)
$ChMid    = [char]0x00B7
$ChOacute = [char]0x00F3
$ChIacute = [char]0x00ED
$ChAacute = [char]0x00E1
$ChEacute = [char]0x00E9
$ChUacute = [char]0x00FA
$EPin     = [char]::ConvertFromUtf32(0x1F4F8)
$EWarn    = [char]::ConvertFromUtf32(0x26A0)

function Read-Utf8Text([string]$Path) {
    return [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
}

# Load credentials from env vars (GitHub Actions Secrets) or config/telegram.json
$BotToken = $env:TELEGRAM_BOT_TOKEN
$ChatId   = $env:TELEGRAM_CHAT_ID

if ((-not $BotToken -or -not $ChatId) -and (Test-Path $LocalConfigPath)) {
    $tgCfg = (Read-Utf8Text $LocalConfigPath) | ConvertFrom-Json
    if (-not $BotToken) { $BotToken = [string]$tgCfg.bot_token }
    if (-not $ChatId)   { $ChatId   = [string]$tgCfg.chat_id }
}

if (-not $Simular -and ([string]::IsNullOrWhiteSpace($BotToken) -or [string]::IsNullOrWhiteSpace($ChatId))) {
    throw "Faltan TELEGRAM_BOT_TOKEN o TELEGRAM_CHAT_ID (definilos en GitHub Secrets o en config\telegram.json)."
}

$Datos = (Read-Utf8Text $DatosPath) | ConvertFrom-Json
$OutDir = Join-Path (Join-Path $Root "salida") $Datos.fecha

$MapaArchivos = @{
    "resultados" = @{ png = "01_resultados.png";          txt = "01_resultados.txt";          etiqueta = "Resultados $ChMid $($Datos.resultados.titulo)" }
    "atrasados"  = @{ png = "02_atrasados_favoritos.png"; txt = "02_atrasados_favoritos.txt"; etiqueta = "Atrasados y Favoritos" }
    "efemeride"  = @{ png = "03_efemeride.png";           txt = "03_efemeride.txt";           etiqueta = "Efem$($ChEacute)ride del d$($ChIacute)a" }
    "pozos"      = @{ png = "04_pozos_acumulados.png";    txt = "04_pozos_acumulados.txt";    etiqueta = "Pozos Acumulados" }
}

$ListaTipos = switch ($Tipo) {
    "todas"  { @("resultados", "atrasados", "efemeride", "pozos") }
    "manana" { @("efemeride", "atrasados", "pozos") }
    default  { @($Tipo) }
}

Add-Type -AssemblyName System.Net.Http

function Send-TelegramPhoto([string]$Token, [string]$Chat, [string]$PngPath, [string]$Caption) {
    $url = "https://api.telegram.org/bot$Token/sendPhoto"
    $client = New-Object System.Net.Http.HttpClient
    $client.Timeout = [TimeSpan]::FromSeconds(45)
    $form = New-Object System.Net.Http.MultipartFormDataContent
    $fileStream = $null
    try {
        $form.Add((New-Object System.Net.Http.StringContent($Chat)), "chat_id")
        if ($Caption) {
            $form.Add((New-Object System.Net.Http.StringContent($Caption, [System.Text.Encoding]::UTF8)), "caption")
        }
        $fileStream = [System.IO.File]::OpenRead($PngPath)
        $fileContent = New-Object System.Net.Http.StreamContent($fileStream)
        $fileContent.Headers.ContentType = [System.Net.Http.Headers.MediaTypeHeaderValue]::Parse("image/png")
        $fileName = [System.IO.Path]::GetFileName($PngPath)
        $form.Add($fileContent, "photo", $fileName)

        $resp = $client.PostAsync($url, $form).GetAwaiter().GetResult()
        $body = $resp.Content.ReadAsStringAsync().GetAwaiter().GetResult()
        if (-not $resp.IsSuccessStatusCode) {
            throw "Error sendPhoto ($($resp.StatusCode)): $body"
        }
    } finally {
        if ($fileStream) { $fileStream.Dispose() }
        $form.Dispose()
        $client.Dispose()
    }
}

function Send-TelegramText([string]$Token, [string]$Chat, [string]$Text) {
    $url = "https://api.telegram.org/bot$Token/sendMessage"
    $client = New-Object System.Net.Http.HttpClient
    $client.Timeout = [TimeSpan]::FromSeconds(30)
    try {
        $payload = @{
            chat_id                  = $Chat
            text                     = $Text
            disable_web_page_preview = $true
        } | ConvertTo-Json -Depth 4
        $content = New-Object System.Net.Http.StringContent($payload, [System.Text.Encoding]::UTF8, "application/json")
        $resp = $client.PostAsync($url, $content).GetAwaiter().GetResult()
        $body = $resp.Content.ReadAsStringAsync().GetAwaiter().GetResult()
        if (-not $resp.IsSuccessStatusCode) {
            throw "Error sendMessage ($($resp.StatusCode)): $body"
        }
    } finally {
        $client.Dispose()
    }
}

$Enviados = 0
foreach ($t in $ListaTipos) {
    # Skip unverified/empty resultados when running on automatic schedule
    if ($t -eq "resultados" -and $SoloSiPublicado) {
        if ($Datos.es_ejemplo -eq $true) {
            Write-Output "[OMITIDO] No se envia resultados porque es_ejemplo=true."
            continue
        }
        $prov = $Datos.resultados.quinielas | Where-Object { $_.nombre -eq "Provincia" } | Select-Object -First 1
        $nac  = $Datos.resultados.quinielas | Where-Object { $_.nombre -eq "Nacional" } | Select-Object -First 1
        $provOk = ($prov -and $prov.estado -eq "publicado" -and $prov.cabeza -match '^\d{4}$')
        $nacOk  = ($nac -and $nac.estado -eq "publicado" -and $nac.cabeza -match '^\d{4}$')
        if (-not ($provOk -or $nacOk)) {
            $aviso = "$EWarn Todav$($ChIacute)a no salieron los resultados de $($Datos.resultados.titulo) ($($Datos.etiqueta_fecha))."
            Write-Output "[OMITIDO] $aviso"
            if (-not $Simular) {
                Send-TelegramText -Token $BotToken -Chat $ChatId -Text $aviso
            }
            continue
        }
    }

    $info = $MapaArchivos[$t]
    $pngPath = Join-Path $OutDir $info.png
    $txtPath = Join-Path $OutDir $info.txt

    if (-not (Test-Path $pngPath)) { throw "Falta imagen: $pngPath" }
    if (-not (Test-Path $txtPath)) { throw "Falta texto: $txtPath" }

    $copyText = (Read-Utf8Text $txtPath).TrimStart([char]0xFEFF).Trim()
    $photoCaption = "$EPin $($info.etiqueta) $ChMid $($Datos.etiqueta_fecha)"
    if ($photoCaption.Length -gt 200) {
        $photoCaption = $photoCaption.Substring(0, 200)
    }

    if ($Simular) {
        $kb = [Math]::Round((Get-Item $pngPath).Length / 1KB)
        Write-Output "[SIMULACION] $t -> PNG: $($info.png) ($kb KB) | Caption: $photoCaption | Texto: $($copyText.Length) caracteres"
    } else {
        Write-Output "Enviando $t por Telegram..."
        Send-TelegramPhoto -Token $BotToken -Chat $ChatId -PngPath $pngPath -Caption $photoCaption
        Start-Sleep -Milliseconds 400
        # Telegram text message limit is 4096 chars
        if ($copyText.Length -gt 4000) {
            $copyText = $copyText.Substring(0, 4000)
        }
        Send-TelegramText -Token $BotToken -Chat $ChatId -Text $copyText
        Start-Sleep -Milliseconds 500
        Write-Output "  [OK] $t enviado."
    }
    $Enviados++
}

Write-Output "OK - $Enviados placa(s) procesada(s) para Telegram ($($Datos.fecha))."
