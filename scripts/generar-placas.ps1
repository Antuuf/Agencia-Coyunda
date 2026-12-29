param(
    [ValidateSet("todas", "resultados", "atrasados", "efemeride", "pozos")]
    [string]$Tipo = "todas"
)

$ErrorActionPreference = "Stop"

$Root = Split-Path -Parent $PSScriptRoot
$ConfigPath = Join-Path $Root "config\agencia.json"
$DatosPath = Join-Path $Root "data\datos-del-dia.json"
$SuenosPath = Join-Path $Root "data\suenos.json"
$EfemeridesPath = Join-Path $Root "data\efemerides.json"
$SorteosPath = Join-Path $Root "data\sorteos.json"
$TemplatesDir = Join-Path $Root "templates"

$EdgeCandidates = @(
    "C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
    "C:\Program Files\Microsoft\Edge\Application\msedge.exe",
    "C:\Program Files\Google\Chrome\Application\chrome.exe"
)
$Browser = $EdgeCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $Browser) {
    throw "No se encontro Microsoft Edge ni Google Chrome para renderizar las placas."
}

$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$Utf8Bom   = New-Object System.Text.UTF8Encoding($true)

function Read-Utf8Text([string]$Path) {
    return [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
}

function Write-Utf8Text([string]$Path, [string]$Content, [bool]$WithBom = $false) {
    $enc = if ($WithBom) { $Utf8Bom } else { $Utf8NoBom }
    [System.IO.File]::WriteAllText($Path, $Content, $enc)
}

function Html-Encode([string]$Text) {
    if ($null -eq $Text) { return "" }
    return [System.Net.WebUtility]::HtmlEncode($Text)
}

function Get-Sueno([string]$Numero, $SuenosObj) {
    if ([string]::IsNullOrWhiteSpace($Numero) -or $Numero -match "-") {
        return ""
    }
    $clean = $Numero.Trim()
    if ($clean.Length -ge 2) {
        $key = $clean.Substring($clean.Length - 2)
    } else {
        $key = $clean.PadLeft(2, '0')
    }
    $prop = $SuenosObj.PSObject.Properties[$key]
    if ($prop) { return [string]$prop.Value }
    return ""
}

function Apply-BaseTokens([string]$Html, $Agencia, $Datos) {
    $bannerStyle = if ($Datos.es_ejemplo -eq $true) { "" } else { "display:none;" }
    $logoUri = ""
    if ($Agencia.logo) {
        $logoFullPath = Join-Path $Root ($Agencia.logo -replace '/', '\')
        if (Test-Path $logoFullPath) {
            $logoUri = "file:///" + ($logoFullPath -replace '\\', '/')
        }
    }
    $map = @{
        "{{LOGO_URI}}"          = $logoUri
        "{{PRIMARIO}}"          = $Agencia.colores.primario
        "{{PRIMARIO_OSCURO}}"   = $Agencia.colores.primario_oscuro
        "{{PRIMARIO_MEDIO}}"    = $Agencia.colores.primario_medio
        "{{AZUL}}"              = $Agencia.colores.azul
        "{{AZUL_OSCURO}}"       = $Agencia.colores.azul_oscuro
        "{{AZUL_MEDIO}}"        = $Agencia.colores.azul_medio
        "{{ACENTO}}"            = $Agencia.colores.acento
        "{{ACENTO_CLARO}}"      = $Agencia.colores.acento_claro
        "{{DESTACADO}}"         = $Agencia.colores.destacado
        "{{VERDE}}"             = $Agencia.colores.verde
        "{{FONDO_CLARO}}"       = $Agencia.colores.fondo_claro
        "{{FONDO_CLARO_2}}"     = $Agencia.colores.fondo_claro_2
        "{{TEXTO}}"             = $Agencia.colores.texto
        "{{TEXTO_SUAVE}}"       = $Agencia.colores.texto_suave
        "{{AGENCIA_NOMBRE}}"    = (Html-Encode $Agencia.nombre)
        "{{AGENCIA_SUBTITULO}}" = (Html-Encode $Agencia.subtitulo)
        "{{AGENCIA_DIRECCION}}" = (Html-Encode $Agencia.direccion)
        "{{AGENCIA_LOCALIDAD}}" = (Html-Encode $Agencia.localidad)
        "{{AGENCIA_HORARIO}}"   = (Html-Encode $Agencia.horario)
        "{{AGENCIA_TELEFONO}}"  = (Html-Encode $Agencia.telefono)
        "{{JUEGO_RESPONSABLE}}" = (Html-Encode $Agencia.juego_responsable)
        "{{FECHA_ETIQUETA}}"    = (Html-Encode $Datos.etiqueta_fecha)
        "{{MOSTRAR_EJEMPLO}}"   = $bannerStyle
    }
    foreach ($k in $map.Keys) {
        $Html = $Html.Replace($k, [string]$map[$k])
    }
    return $Html
}

function Render-Plate([string]$HtmlContent, [string]$OutputPng) {
    $tempDir = Join-Path $Root ".tmp_render"
    if (-not (Test-Path $tempDir)) {
        New-Item -ItemType Directory -Path $tempDir | Out-Null
    }
    $guid = [Guid]::NewGuid().ToString("N")
    $tmpHtml = Join-Path $tempDir ("plate_" + $guid + ".html")
    $tmpProf = Join-Path $tempDir ("prof_" + $guid)
    Write-Utf8Text -Path $tmpHtml -Content $HtmlContent -WithBom $false

    $fileUri = "file:///" + ($tmpHtml -replace '\\', '/')
    $argsList = @(
        "--headless",
        "--disable-gpu",
        "--no-sandbox",
        "--no-first-run",
        "--no-default-browser-check",
        "--hide-scrollbars",
        "--user-data-dir=`"$tmpProf`"",
        "--window-size=1080,1350",
        "--screenshot=`"$OutputPng`"",
        "`"$fileUri`""
    )
    $proc = Start-Process -FilePath $Browser -ArgumentList $argsList -Wait -PassThru -NoNewWindow
    Start-Sleep -Milliseconds 250

    Remove-Item $tmpHtml -Force -ErrorAction SilentlyContinue
    Remove-Item $tmpProf -Recurse -Force -ErrorAction SilentlyContinue

    if (-not (Test-Path $OutputPng)) {
        throw "No se pudo generar la imagen: $OutputPng (exit $($proc.ExitCode))"
    }
}

$Agencia = (Read-Utf8Text $ConfigPath) | ConvertFrom-Json
$Datos = (Read-Utf8Text $DatosPath) | ConvertFrom-Json
$Suenos = (Read-Utf8Text $SuenosPath) | ConvertFrom-Json
$Efemerides = (Read-Utf8Text $EfemeridesPath) | ConvertFrom-Json
$Sorteos = (Read-Utf8Text $SorteosPath) | ConvertFrom-Json

$OutDir = Join-Path (Join-Path $Root "salida") $Datos.fecha
if (-not (Test-Path $OutDir)) {
    New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
}

# Unicode constants (keeps .ps1 source strictly ASCII for PS 5.1 safety)
$NL         = "`r`n"
$ChMiddle   = [char]0x00B7
$ChEnDash   = [char]0x2013
$ChAacute   = [char]0x00E1
$ChEacute   = [char]0x00E9
$ChIacute   = [char]0x00ED
$ChOacute   = [char]0x00F3
$ChUacute   = [char]0x00FA
$ChNtilde   = [char]0x00F1
$ChOpenQ    = [char]0x00BF
$ChOpenE    = [char]0x00A1
$EStar      = [char]::ConvertFromUtf32(0x2B50)
$EPin       = [char]::ConvertFromUtf32(0x1F4CD)
$EClock     = [char]::ConvertFromUtf32(0x1F556)
$EPhone     = [char]::ConvertFromUtf32(0x1F4F2)
$EFire      = [char]::ConvertFromUtf32(0x1F525)
$ETarget    = [char]::ConvertFromUtf32(0x1F3AF)
$ESpark     = [char]::ConvertFromUtf32(0x2728)
$EMoney     = [char]::ConvertFromUtf32(0x1F4B0)
$ECal       = [char]::ConvertFromUtf32(0x1F4C5)

$PieCopy = @(
    "",
    "$EPin $($Agencia.direccion), $($Agencia.localidad)",
    "$EClock Horario: $($Agencia.horario)",
    "$EPhone Tel / WhatsApp: $($Agencia.telefono)",
    "",
    "$($Agencia.hashtags_base)"
) -join $NL

$Tipos = if ($Tipo -eq "todas") { @("resultados", "atrasados", "efemeride", "pozos") } else { @($Tipo) }
$Generados = @()

foreach ($t in $Tipos) {
    switch ($t) {
        "resultados" {
            $tpl = Read-Utf8Text (Join-Path $TemplatesDir "resultados.html")
            $filas = New-Object System.Text.StringBuilder
            $lineasCopy = New-Object System.Text.StringBuilder
            $cantFilas = 0
            foreach ($q in $Datos.resultados.quinielas) {
                # Omit Montevideo entirely (image and text) when there is no draw for this turno
                if ($q.nombre -eq "Montevideo" -and [string]$q.detalle -match 'Sin sorteo') {
                    continue
                }
                $cantFilas++
                $esPend = ($q.estado -eq "pendiente") -or ($q.cabeza -match "-")
                $rowClass = if ($esPend) { "row pendiente" } else { "row" }
                $sueno = Get-Sueno -Numero $q.cabeza -SuenosObj $Suenos
                $detTag = if ($q.detalle) { "<span class='q-det'>$(Html-Encode $q.detalle)</span>" } else { "" }
                $badge = if ($esPend) {
                    "<span class='badge-pend'>Pr$($ChOacute)ximamente</span>"
                } elseif ($sueno) {
                    $ult2 = $q.cabeza.Substring($q.cabeza.Length - 2)
                    "<div class='badge-sueno'><span>$ult2 $ChMiddle $(Html-Encode $sueno)</span></div>"
                } else {
                    ""
                }
                [void]$filas.AppendLine("      <div class='$rowClass'>")
                [void]$filas.AppendLine("        <div class='q-left'>")
                [void]$filas.AppendLine("          <div class='q-top'><div class='q-name'>$(Html-Encode $q.nombre)</div>$detTag</div>")
                [void]$filas.AppendLine("          $badge")
                [void]$filas.AppendLine("        </div>")
                [void]$filas.AppendLine("        <div class='num-pill'>$(Html-Encode $q.cabeza)</div>")
                [void]$filas.AppendLine("      </div>")

                if (-not $esPend) {
                    $suf = if ($sueno) { " ($sueno)" } else { "" }
                    [void]$lineasCopy.AppendLine("$EStar $($q.nombre): $($q.cabeza)$suf")
                } else {
                    [void]$lineasCopy.AppendLine("$ECal $($q.nombre): Pendiente")
                }
            }
            $rowsClass = if ($cantFilas -le 5) { "rows-5" } else { "" }
            $html = Apply-BaseTokens -Html $tpl -Agencia $Agencia -Datos $Datos
            $html = $html.Replace("{{ROWS_CLASS}}", $rowsClass)
            $html = $html.Replace("{{TITULO}}", (Html-Encode $Datos.resultados.titulo))
            $html = $html.Replace("{{SUBTITULO}}", (Html-Encode $Datos.resultados.subtitulo))
            $html = $html.Replace("{{FILAS_QUINIELAS}}", $filas.ToString())
            $html = $html.Replace("{{NOTA_PIE}}", (Html-Encode $Datos.resultados.nota_pie))

            $png = Join-Path $OutDir "01_resultados.png"
            $txt = Join-Path $OutDir "01_resultados.txt"
            Render-Plate -HtmlContent $html -OutputPng $png

            $prefijoEjemplo = if ($Datos.es_ejemplo -eq $true) { "[BORRADOR CON DATOS DE EJEMPLO - VERIFICAR ANTES DE PUBLICAR]$NL$NL" } else { "" }
            $copy = "$prefijoEjemplo$ETarget RESULTADOS $ChMiddle $($Datos.resultados.titulo) ($($Datos.etiqueta_fecha))$NL$NL" +
                    $lineasCopy.ToString() +
                    "$NL$($Datos.resultados.nota_pie) $($ChOpenE)Te esperamos en $($Agencia.nombre)!$NL" +
                    $PieCopy
            Write-Utf8Text -Path $txt -Content $copy -WithBom $true
            $Generados += $png
        }

        "atrasados" {
            $tpl = Read-Utf8Text (Join-Path $TemplatesDir "atrasados.html")
            $bloqueA = New-Object System.Text.StringBuilder
            $copyA = @()
            foreach ($a in $Datos.atrasados_y_favoritos.atrasados) {
                $sueno = Get-Sueno -Numero $a.numero -SuenosObj $Suenos
                [void]$bloqueA.AppendLine("          <div class='ball-card'>")
                [void]$bloqueA.AppendLine("            <div class='ball'>$(Html-Encode $a.numero)</div>")
                [void]$bloqueA.AppendLine("            <div class='sueno-name'>$(Html-Encode $sueno)</div>")
                [void]$bloqueA.AppendLine("            <div class='atraso-meta'>$(Html-Encode $a.dias)</div>")
                [void]$bloqueA.AppendLine("          </div>")
                $copyA += "  $EFire $($a.numero) $ChEnDash $sueno ($($a.dias))"
            }
            $bloqueF = New-Object System.Text.StringBuilder
            $copyF = @()
            foreach ($f in $Datos.atrasados_y_favoritos.favoritos) {
                $sueno = Get-Sueno -Numero $f.numero -SuenosObj $Suenos
                [void]$bloqueF.AppendLine("        <div class='fav-row'>")
                [void]$bloqueF.AppendLine("          <div class='fav-badge'>$(Html-Encode $f.numero)</div>")
                [void]$bloqueF.AppendLine("          <div>")
                [void]$bloqueF.AppendLine("            <div class='fav-title'>$(Html-Encode $sueno)</div>")
                [void]$bloqueF.AppendLine("            <div class='fav-sub'>$(Html-Encode $f.nota)</div>")
                [void]$bloqueF.AppendLine("          </div>")
                [void]$bloqueF.AppendLine("        </div>")
                $copyF += "  $EStar $($f.numero) $ChEnDash $sueno ($($f.nota))"
            }
            $html = Apply-BaseTokens -Html $tpl -Agencia $Agencia -Datos $Datos
            $html = $html.Replace("{{TITULO}}", (Html-Encode $Datos.atrasados_y_favoritos.titulo))
            $html = $html.Replace("{{SUBTITULO}}", (Html-Encode $Datos.atrasados_y_favoritos.subtitulo))
            $html = $html.Replace("{{BLOQUE_ATRASADOS}}", $bloqueA.ToString())
            $html = $html.Replace("{{BLOQUE_FAVORITOS}}", $bloqueF.ToString())
            $html = $html.Replace("{{NOTA_PIE}}", (Html-Encode $Datos.atrasados_y_favoritos.nota_pie))

            $png = Join-Path $OutDir "02_atrasados_favoritos.png"
            $txt = Join-Path $OutDir "02_atrasados_favoritos.txt"
            Render-Plate -HtmlContent $html -OutputPng $png

            $prefijoEjemplo = if ($Datos.es_ejemplo -eq $true) { "[BORRADOR CON DATOS DE EJEMPLO - VERIFICAR ANTES DE PUBLICAR]$NL$NL" } else { "" }
            $copy = "$prefijoEjemplo$EFire ATRASADOS Y FAVORITOS $ChMiddle $($Datos.etiqueta_fecha)$NL$NL" +
                    "M$($ChAacute)s atrasados (Provincia):$NL" + ($copyA -join $NL) + "$NL$NL" +
                    "Favoritos del barrio:$NL" + ($copyF -join $NL) + "$NL$NL" +
                    "$($ChOpenQ)Cu$($ChAacute)l es tu p$($ChAacute)lpito para hoy? $($ChOpenE)Contanos en los comentarios!$NL" +
                    "$($Datos.atrasados_y_favoritos.nota_pie)$NL" +
                    $PieCopy
            Write-Utf8Text -Path $txt -Content $copy -WithBom $true
            $Generados += $png
        }

        "efemeride" {
            $tpl = Read-Utf8Text (Join-Path $TemplatesDir "efemeride.html")
            $ef = $Datos.efemeride
            if (-not $ef) {
                $mmdd = $Datos.fecha.Substring(5, 5)
                $pf = $Efemerides.por_fecha.PSObject.Properties[$mmdd]
                if ($pf) { $ef = $pf.Value }
            }
            if (-not $ef) {
                throw "No hay efemeride cargada para $($Datos.fecha)."
            }
            $suenoMain = Get-Sueno -Numero $ef.numero -SuenosObj $Suenos

            $bloquePalpitos = New-Object System.Text.StringBuilder
            $palpCopy = @()
            foreach ($p in $ef.palpitos) {
                $sNom = Get-Sueno -Numero $p.numero -SuenosObj $Suenos
                [void]$bloquePalpitos.AppendLine("          <div class='p-card'>")
                [void]$bloquePalpitos.AppendLine("            <div class='p-ball'>$(Html-Encode $p.numero)</div>")
                [void]$bloquePalpitos.AppendLine("            <div class='p-info'>")
                [void]$bloquePalpitos.AppendLine("              <span class='p-tag'>$(Html-Encode $p.tag)</span>")
                [void]$bloquePalpitos.AppendLine("              <div class='p-sueno'>$(Html-Encode $sNom)</div>")
                [void]$bloquePalpitos.AppendLine("            </div>")
                [void]$bloquePalpitos.AppendLine("          </div>")
                $palpCopy += "  $EFire $($p.numero) $ChEnDash $sNom ($($p.tag))"
            }

            $bloqueCifras = New-Object System.Text.StringBuilder
            $cifrasCopy = @()
            foreach ($c in $ef.cifras_jugar) {
                [void]$bloqueCifras.AppendLine("          <div class='c-card'>")
                [void]$bloqueCifras.AppendLine("            <div class='c-num'>$(Html-Encode $c.numero)</div>")
                [void]$bloqueCifras.AppendLine("            <div class='c-tipo'>$(Html-Encode $c.tipo)</div>")
                [void]$bloqueCifras.AppendLine("          </div>")
                $cifrasCopy += "$($c.numero)"
            }

            $bloqueRedo = New-Object System.Text.StringBuilder
            foreach ($r in $ef.redoblonas) {
                [void]$bloqueRedo.Append("<span class='redo-chip'>$(Html-Encode $r)</span>")
            }

            $bloqueTurnos = New-Object System.Text.StringBuilder
            foreach ($tr in $Sorteos.turnos) {
                $nomCorto = ([string]$tr.nombre) -replace '^La Primera$', 'Primera'
                $horaCorta = ([string]$tr.horario) -replace '\s*hs$', ''
                [void]$bloqueTurnos.AppendLine("        <span>$(Html-Encode $nomCorto) $(Html-Encode $horaCorta)</span>")
            }

            $html = Apply-BaseTokens -Html $tpl -Agencia $Agencia -Datos $Datos
            $html = $html.Replace("{{TITULO}}", (Html-Encode $ef.titulo))
            $html = $html.Replace("{{DESCRIPCION}}", (Html-Encode $ef.descripcion))
            $html = $html.Replace("{{MOTIVO}}", (Html-Encode $ef.motivo))
            $html = $html.Replace("{{NUMERO_PRINCIPAL}}", (Html-Encode $ef.numero))
            $html = $html.Replace("{{SUENO_PRINCIPAL}}", (Html-Encode $suenoMain))
            $html = $html.Replace("{{BLOQUE_PALPITOS}}", $bloquePalpitos.ToString())
            $html = $html.Replace("{{BLOQUE_CIFRAS}}", $bloqueCifras.ToString())
            $html = $html.Replace("{{BLOQUE_REDOBLONAS}}", $bloqueRedo.ToString())
            $html = $html.Replace("{{BLOQUE_TURNOS}}", $bloqueTurnos.ToString())
            $html = $html.Replace("{{CTA}}", (Html-Encode $ef.cta))
            $html = $html.Replace("{{PREGUNTA}}", (Html-Encode $ef.pregunta))

            $png = Join-Path $OutDir "03_efemeride.png"
            $txt = Join-Path $OutDir "03_efemeride.txt"
            Render-Plate -HtmlContent $html -OutputPng $png

            $prefijoEjemplo = if ($Datos.es_ejemplo -eq $true) { "[BORRADOR CON DATOS DE EJEMPLO - VERIFICAR ANTES DE PUBLICAR]$NL$NL" } else { "" }
            $copy = "$prefijoEjemplo$ESpark $($ef.titulo.ToUpper()) $ChMiddle $($Datos.etiqueta_fecha)$NL$NL" +
                    "$($ef.descripcion)$NL$NL" +
                    "$ETarget N$($ChUacute)mero del d$($ChIacute)a: $($ef.numero) $ChEnDash $suenoMain ($($ef.motivo))$NL$NL" +
                    "$EFire P$($ChAacute)lpitos del d$($ChIacute)a:$NL" + ($palpCopy -join $NL) + "$NL$NL" +
                    "$EStar Favoritos en 3 y 4 cifras: $($cifrasCopy -join ' | ')$NL" +
                    "$EStar Redoblonas: $($ef.redoblonas -join ' | ')$NL$NL" +
                    "$($ef.pregunta)$NL" +
                    "$($ef.cta)$NL" +
                    $PieCopy
            Write-Utf8Text -Path $txt -Content $copy -WithBom $true
            $Generados += $png
        }

        "pozos" {
            $tpl = Read-Utf8Text (Join-Path $TemplatesDir "pozos.html")
            $bloque = New-Object System.Text.StringBuilder
            $copyItems = @()
            foreach ($p in $Datos.pozos.items) {
                [void]$bloque.AppendLine("      <div class='pozo-card'>")
                [void]$bloque.AppendLine("        <div class='pozo-stripe' style='background: $(Html-Encode $p.color);'></div>")
                [void]$bloque.AppendLine("        <div class='pozo-body'>")
                [void]$bloque.AppendLine("          <div class='pozo-left'>")
                [void]$bloque.AppendLine("            <div class='pozo-name'>$(Html-Encode $p.juego)</div>")
                [void]$bloque.AppendLine("            <div class='pozo-next'>$(Html-Encode $p.proximo)</div>")
                if ($p.subtexto) {
                    [void]$bloque.AppendLine("            <div class='pozo-sub'>$(Html-Encode $p.subtexto)</div>")
                }
                [void]$bloque.AppendLine("          </div>")
                $pozoTag = if ($p.pozo -eq "Consultar") { "Pozo vigente" } else { "Pozo estimado" }
                [void]$bloque.AppendLine("          <div class='pozo-right'>")
                [void]$bloque.AppendLine("            <div class='pozo-tag'>$pozoTag</div>")
                [void]$bloque.AppendLine("            <div class='pozo-amount'>$(Html-Encode $p.pozo)</div>")
                [void]$bloque.AppendLine("          </div>")
                [void]$bloque.AppendLine("        </div>")
                [void]$bloque.AppendLine("      </div>")
                $extraSub = if ($p.pozo -eq "Consultar" -and $p.subtexto) { " $ChMiddle $($p.subtexto)" } else { "" }
                $copyItems += "$EMoney $($p.juego): $($p.pozo) ($($p.proximo))$extraSub"
            }

            $html = Apply-BaseTokens -Html $tpl -Agencia $Agencia -Datos $Datos
            $html = $html.Replace("{{TITULO}}", (Html-Encode $Datos.pozos.titulo))
            $html = $html.Replace("{{SUBTITULO}}", (Html-Encode $Datos.pozos.subtitulo))
            $html = $html.Replace("{{BLOQUE_POZOS}}", $bloque.ToString())
            $html = $html.Replace("{{NOTA_PIE}}", (Html-Encode $Datos.pozos.nota_pie))

            $png = Join-Path $OutDir "04_pozos_acumulados.png"
            $txt = Join-Path $OutDir "04_pozos_acumulados.txt"
            Render-Plate -HtmlContent $html -OutputPng $png

            $prefijoEjemplo = if ($Datos.es_ejemplo -eq $true) { "[BORRADOR CON DATOS DE EJEMPLO - VERIFICAR MONTOS ANTES DE PUBLICAR]$NL$NL" } else { "" }
            $copy = "$prefijoEjemplo$EMoney POZOS ACUMULADOS $ChMiddle $($Datos.etiqueta_fecha)$NL$NL" +
                    ($copyItems -join $NL) + "$NL$NL" +
                    "$($ChOpenE)Pas$($ChAacute) por tu boleta antes del cierre! $($Datos.pozos.nota_pie)$NL" +
                    $PieCopy
            Write-Utf8Text -Path $txt -Content $copy -WithBom $true
            $Generados += $png
        }
    }
}

$tempDirCleanup = Join-Path $Root ".tmp_render"
if (Test-Path $tempDirCleanup) {
    Remove-Item $tempDirCleanup -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Output "OK - Generadas $($Generados.Count) placa(s) en: $OutDir"
$Generados | ForEach-Object { Write-Output "  -> $_" }
