param(
    [ValidateSet("todas", "manana", "resultados", "atrasados", "efemeride", "pozos")]
    [string]$Tipo = "todas",
    [switch]$SoloSiPublicado,
    [switch]$Simular,
    [string]$EstadoPath = "",
    [switch]$EsReintento,
    [switch]$EsUltimoIntento,
    [switch]$SoloEvaluar
)

$ErrorActionPreference = "Stop"

try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
} catch {}

$Root = Split-Path -Parent $PSScriptRoot
$DatosPath = Join-Path $Root "data\datos-del-dia.json"
$LocalConfigPath = Join-Path $Root "config\telegram.json"
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

# Unicode constants (keep source strictly ASCII for PS 5.1 safety)
$ChMid    = [char]0x00B7
$ChOacute = [char]0x00F3
$ChIacute = [char]0x00ED
$ChAacute = [char]0x00E1
$ChEacute = [char]0x00E9
$ChUacute = [char]0x00FA
$EPin     = [char]::ConvertFromUtf32(0x1F4F8)
$EWarn    = [char]::ConvertFromUtf32(0x26A0)
$EHour    = [char]::ConvertFromUtf32(0x23F3)
$ECheck   = [char]::ConvertFromUtf32(0x2705)
$EInfo    = [char]::ConvertFromUtf32(0x2139)

function Read-Utf8Text([string]$Path) {
    return [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
}

function Write-Utf8Text([string]$Path, [string]$Content) {
    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    [System.IO.File]::WriteAllText($Path, $Content, $Utf8NoBom)
}

function Get-ResultadosEstado($DatosObj) {
    $titulo = [string]$DatosObj.resultados.titulo
    $esSabado = $false
    try {
        $dt = [datetime]::ParseExact([string]$DatosObj.fecha, "yyyy-MM-dd", [System.Globalization.CultureInfo]::InvariantCulture)
        $esSabado = ($dt.DayOfWeek -eq [DayOfWeek]::Saturday)
    } catch {}

    # Montevideo plays in Matutina (15:00, Mon-Fri) and Nocturna (21:00, Mon-Sat)
    $esperaMontevideo = ($titulo -match '^Nocturna') -or (($titulo -match '^Matutina') -and (-not $esSabado))
    $esperadas = @("Nacional", "Provincia", "C$($ChOacute)rdoba", "Santa Fe", "Entre R$($ChIacute)os")
    if ($esperaMontevideo) {
        $esperadas += "Montevideo"
    }

    $publicadas = @()
    $faltantes  = @()
    foreach ($nom in $esperadas) {
        $row = $DatosObj.resultados.quinielas | Where-Object { $_.nombre -eq $nom } | Select-Object -First 1
        if ($row -and $row.estado -eq "publicado" -and $row.cabeza -match '^\d{4}$') {
            $publicadas += "$nom=$($row.cabeza)"
        } else {
            $faltantes += $nom
        }
    }

    return [ordered]@{
        fecha      = [string]$DatosObj.fecha
        titulo     = $titulo
        firma      = ($publicadas -join "|")
        publicadas = $publicadas
        faltantes  = $faltantes
        completo   = ($faltantes.Count -eq 0)
    }
}

function Read-PrevEstado([string]$Path) {
    if (-not $Path -or -not (Test-Path $Path)) { return $null }
    try {
        return (Read-Utf8Text $Path) | ConvertFrom-Json
    } catch {
        return $null
    }
}

function Save-Estado([string]$Path, $Est) {
    if (-not $Path) { return }
    $obj = [ordered]@{
        fecha     = $Est.fecha
        titulo    = $Est.titulo
        firma     = $Est.firma
        completo  = $Est.completo
        faltantes = $Est.faltantes
    }
    Write-Utf8Text -Path $Path -Content ($obj | ConvertTo-Json -Depth 5)
}

$Datos = (Read-Utf8Text $DatosPath) | ConvertFrom-Json

# Evaluation mode: decide quickly if we have new data worth rendering (avoids running Edge unnecessarily)
if ($SoloEvaluar -and $Tipo -eq "resultados") {
    $est = Get-ResultadosEstado -DatosObj $Datos
    $prev = Read-PrevEstado -Path $EstadoPath
    $mismoTurno = ($prev -and $prev.fecha -eq $est.fecha -and $prev.titulo -eq $est.titulo)
    $hayDatos = ($est.publicadas.Count -gt 0) -and ($Datos.es_ejemplo -ne $true)
    $cambio = (-not $mismoTurno) -or ([string]$prev.firma -ne [string]$est.firma)
    $yaCompleto = ($mismoTurno -and ($prev.completo -eq $true))

    if ($yaCompleto) {
        Write-Output "DECISION=ya_completo"
    } elseif ($hayDatos -and $cambio) {
        Write-Output "DECISION=enviar"
    } elseif (-not $hayDatos) {
        Write-Output "DECISION=sin_datos"
    } else {
        Write-Output "DECISION=sin_cambios"
    }
    Write-Output "FALTANTES=$($est.faltantes -join ', ')"
    Write-Output "COMPLETO=$($est.completo)"
    exit 0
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

function Deliver-Notice([string]$Text) {
    if ($Simular) {
        Write-Output "[SIMULACION AVISO] $Text"
    } else {
        Send-TelegramText -Token $BotToken -Chat $ChatId -Text $Text
    }
}

$Enviados = 0
foreach ($t in $ListaTipos) {
    $estRes = $null
    $notaSeguimiento = ""

    # Smart partial-results & retry handling for resultados
    if ($t -eq "resultados" -and ($SoloSiPublicado -or $EstadoPath)) {
        $estRes = Get-ResultadosEstado -DatosObj $Datos
        $prev = Read-PrevEstado -Path $EstadoPath
        $mismoTurno = ($prev -and $prev.fecha -eq $estRes.fecha -and $prev.titulo -eq $estRes.titulo)

        if ($Datos.es_ejemplo -eq $true) {
            Write-Output "[OMITIDO] No se envia resultados porque es_ejemplo=true."
            continue
        }

        if ($mismoTurno -and ($prev.completo -eq $true)) {
            Write-Output "[OMITIDO] $($estRes.titulo) ya fue enviado completo."
            continue
        }

        # Zero published results yet
        if ($estRes.publicadas.Count -eq 0) {
            if (-not $EsReintento) {
                Deliver-Notice "$EHour Todav$($ChIacute)a no salieron resultados de $($estRes.titulo) ($($Datos.etiqueta_fecha)). Vuelvo a revisar en 10 min."
            } elseif ($EsUltimoIntento) {
                Deliver-Notice "$EInfo Finaliz$($ChOacute) el seguimiento de $($estRes.titulo): no se publicaron resultados hoy."
            } else {
                Write-Output "[OMITIDO] Sigue sin resultados de $($estRes.titulo). Se volvera a revisar en 10 min."
            }
            Save-Estado -Path $EstadoPath -Est $estRes
            continue
        }

        # No new quiniela since last sent message
        if ($mismoTurno -and ([string]$prev.firma -eq [string]$estRes.firma)) {
            if ($EsUltimoIntento -and $estRes.faltantes.Count -gt 0) {
                Deliver-Notice "$EInfo Finaliz$($ChOacute) el seguimiento de $($estRes.titulo). Quedaron sin publicar: $($estRes.faltantes -join ', ')."
            } else {
                Write-Output "[OMITIDO] Sin novedades en $($estRes.titulo) desde el ultimo envio. Faltan: $($estRes.faltantes -join ', ')."
            }
            continue
        }

        # Prepare follow-up status note
        if ($estRes.faltantes.Count -gt 0) {
            $listaFalt = $estRes.faltantes -join ", "
            if ($EsUltimoIntento) {
                $notaSeguimiento = "$EInfo Finaliz$($ChOacute) el seguimiento de $($estRes.titulo). Quedaron sin publicar: $listaFalt."
            } else {
                $notaSeguimiento = "$EHour Resultados parciales enviados. Faltan: $listaFalt. Vuelvo a revisar en 10 min."
            }
        } elseif ($EsReintento -or $mismoTurno) {
            $notaSeguimiento = "$ECheck $([char]0x00A1)Listo! Ya se publicaron todos los resultados de $($estRes.titulo)."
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
        if ($copyText.Length -gt 4000) {
            $copyText = $copyText.Substring(0, 4000)
        }
        Send-TelegramText -Token $BotToken -Chat $ChatId -Text $copyText
        Start-Sleep -Milliseconds 500
        Write-Output "  [OK] $t enviado."
    }

    if ($notaSeguimiento) {
        Deliver-Notice $notaSeguimiento
    }

    if ($estRes -and $EstadoPath) {
        Save-Estado -Path $EstadoPath -Est $estRes
    }
    $Enviados++
}

Write-Output "OK - $Enviados placa(s) procesada(s) para Telegram ($($Datos.fecha))."
