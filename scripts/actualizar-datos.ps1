param(
    [ValidateSet("ultimo", "Previa", "Primera", "Matutina", "Vespertina", "Nocturna")]
    [string]$Turno = "ultimo"
)

$ErrorActionPreference = "Stop"

# Force TLS 1.2 for HTTPS requests in Windows PowerShell 5.1
try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
} catch {}

$Root = Split-Path -Parent $PSScriptRoot
$DatosPath = Join-Path $Root "data\datos-del-dia.json"
$EfemeridesPath = Join-Path $Root "data\efemerides.json"
$SorteosPath = Join-Path $Root "data\sorteos.json"
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

# Unicode constants (keep source strictly ASCII for PS 5.1 safety)
$ChMid      = [char]0x00B7
$ChOacute   = [char]0x00F3
$ChIacute   = [char]0x00ED
$ChAacute   = [char]0x00E1
$ChEacute   = [char]0x00E9
$ChUacute   = [char]0x00FA
$ChNtilde   = [char]0x00F1
$ChUacuteUp = [char]0x00DA
$ChOpenQ    = [char]0x00BF
$ChOpenE    = [char]0x00A1

function Fetch-Page([string]$Url) {
    $resp = Invoke-WebRequest -Uri $Url -UseBasicParsing -TimeoutSec 18 -UserAgent "Mozilla/5.0"
    if ($resp.RawContentStream) {
        $resp.RawContentStream.Position = 0
        $sr = New-Object System.IO.StreamReader($resp.RawContentStream, [System.Text.Encoding]::UTF8)
        return $sr.ReadToEnd()
    }
    return [string]$resp.Content
}

function Strip-Html([string]$Html) {
    if (-not $Html) { return "" }
    $h = [regex]::Replace($Html, '<script.*?</script>|<style.*?</style>', ' ', 'Singleline')
    $h = [regex]::Replace($h, '<[^>]+>', ' ')
    $h = [System.Net.WebUtility]::HtmlDecode($h)
    return ([regex]::Replace($h, '\s+', ' ')).Trim()
}

function Format-Millones([string]$RawDigits) {
    $digits = ($RawDigits -replace '[^\d]', '')
    if (-not $digits) { return "" }
    try {
        [int64]$val = [int64]$digits
        if ($val -ge 1000000) {
            [int64]$mill = [Math]::Round($val / 1000000.0)
            $fmt = $mill.ToString("N0", [System.Globalization.CultureInfo]::GetCultureInfo("es-AR"))
            return "`$ $fmt millones"
        }
        $fmtFull = $val.ToString("N0", [System.Globalization.CultureInfo]::GetCultureInfo("es-AR"))
        return "`$ $fmtFull"
    } catch {
        return "`$ $RawDigits"
    }
}

function Get-FechaEtiqueta([datetime]$Dt) {
    $dias = @("Domingo", "Lunes", "Martes", "Mi$($ChEacute)rcoles", "Jueves", "Viernes", "S$($ChAacute)bado")
    $meses = @("", "enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre")
    return "$($dias[[int]$Dt.DayOfWeek]) $($Dt.Day) de $($meses[$Dt.Month]) de $($Dt.Year)"
}

function Get-DiaKeyAscii([datetime]$Dt) {
    $diasAscii = @("Domingo", "Lunes", "Martes", "Miercoles", "Jueves", "Viernes", "Sabado")
    return $diasAscii[[int]$Dt.DayOfWeek]
}

function Test-PageDateMatches([string]$Html, [datetime]$ExpectedDt, [string[]]$MesesEs) {
    # Inspect the main page text before historical draw lists to verify the page isn't still showing yesterday's date.
    $txt = Strip-Html $Html
    $idx = $txt.IndexOf("Previa ")
    if ($idx -lt 0) { $idx = 0 }
    $start = [Math]::Max(0, $idx - 350)
    $len = [Math]::Min(900, $txt.Length - $start)
    $snippet = $txt.Substring($start, $len)

    $expSlash = $ExpectedDt.ToString("dd/MM/yyyy")
    $expLong  = "$($ExpectedDt.Day) de $($MesesEs[$ExpectedDt.Month]) de $($ExpectedDt.Year)"

    # If the page explicitly mentions today's date in the summary snippet, accept immediately.
    if ($snippet -match [regex]::Escape($expSlash) -or $snippet -match [regex]::Escape($expLong)) {
        return @{ ok = $true; motivo = "fecha confirmada ($expSlash)" }
    }

    # Check if the summary snippet explicitly mentions a different date (e.g. yesterday).
    $mSlash = [regex]::Match($snippet, '\b(\d{2}/\d{2}/\d{4})\b')
    if ($mSlash.Success -and $mSlash.Groups[1].Value -ne $expSlash) {
        return @{ ok = $false; motivo = "la pagina muestra fecha $($mSlash.Groups[1].Value) (se esperaba $expSlash)" }
    }
    $mLong = [regex]::Match($snippet, '\b(\d{1,2}\s+de\s+(?:enero|febrero|marzo|abril|mayo|junio|julio|agosto|septiembre|octubre|noviembre|diciembre)\s+de\s+\d{4})\b', 'IgnoreCase')
    if ($mLong.Success -and ($mLong.Groups[1].Value.ToLower() -ne $expLong.ToLower())) {
        return @{ ok = $false; motivo = "la pagina muestra fecha $($mLong.Groups[1].Value) (se esperaba $expLong)" }
    }

    # No explicit date found in snippet: allow without false rejection.
    return @{ ok = $true; motivo = "sin fecha explicita en encabezado" }
}

function Parse-QuinielaToday([string]$Html) {
    $txt = Strip-Html $Html
    $res = @{}
    # Today's summary strip looks like: "Previa 5014 Primera 9267 Matutina ---- Vespertina ---- Nocturna ----"
    foreach ($tn in @("Previa", "Primera", "Matutina", "Vespertina", "Nocturna")) {
        $m = [regex]::Match($txt, "(?:^|\s)$tn\s+(\d{4}|-{2,4})(?:\s|$)")
        if ($m.Success) {
            $v = $m.Groups[1].Value
            if ($v -match '^\d{4}$') {
                $res[$tn] = $v
            }
        }
    }
    return $res
}

function Get-PrevPozo($DatosObj, [string]$JuegoNombre) {
    if (-not $DatosObj -or -not $DatosObj.pozos -or -not $DatosObj.pozos.items) { return $null }
    return ($DatosObj.pozos.items | Where-Object { $_.juego -eq $JuegoNombre } | Select-Object -First 1)
}

function Get-PrevQuiniela($DatosObj, [string]$Nombre) {
    if (-not $DatosObj -or -not $DatosObj.resultados -or -not $DatosObj.resultados.quinielas) { return $null }
    return ($DatosObj.resultados.quinielas | Where-Object { $_.nombre -eq $Nombre } | Select-Object -First 1)
}

# Load existing datos-del-dia.json, sorteos.json, and efemerides.json
$Datos = [System.IO.File]::ReadAllText($DatosPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
$Sorteos = [System.IO.File]::ReadAllText($SorteosPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
$Efemerides = [System.IO.File]::ReadAllText($EfemeridesPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json

# Use Argentina local date/time (UTC-3, safe even on UTC cloud runners like GitHub Actions)
try {
    $TzArg = [System.TimeZoneInfo]::FindSystemTimeZoneById("Argentina Standard Time")
    $Now = [System.TimeZoneInfo]::ConvertTimeFromUtc([DateTime]::UtcNow, $TzArg)
} catch {
    $Now = Get-Date
}
$FechaIso = $Now.ToString("yyyy-MM-dd")
$MmDd = $Now.ToString("MM-dd")
$FechaEtiqueta = Get-FechaEtiqueta $Now
$DiaKey = Get-DiaKeyAscii $Now
$MismaFecha = ($Datos.fecha -eq $FechaIso)
$MesesEs = @("", "enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre")
$FechaTextoLargo = "$($Now.Day) de $($MesesEs[$Now.Month]) de $($Now.Year)"

# Read schedules from data/sorteos.json (single source of truth)
$MapTurnoId = @{
    "Previa"     = "la_previa"
    "Primera"    = "primera"
    "Matutina"   = "matutina"
    "Vespertina" = "vespertina"
    "Nocturna"   = "nocturna"
}
$HorariosTurno = @{}
$TitulosTurno  = @{}
foreach ($k in $MapTurnoId.Keys) {
    $rowT = $Sorteos.turnos | Where-Object { $_.id -eq $MapTurnoId[$k] } | Select-Object -First 1
    if ($rowT) {
        $HorariosTurno[$k] = [string]$rowT.horario
        $TitulosTurno[$k]  = [string]$rowT.nombre
    } else {
        $HorariosTurno[$k] = ""
        $TitulosTurno[$k]  = $k
    }
}

$PoceadoHorarios = @{}
foreach ($pc in $Sorteos.poceados) {
    $PoceadoHorarios[[string]$pc.id] = "$($pc.dias) $ChMid $($pc.horario)"
}

$Base = "https://numerosenvivo.com.ar"
$Jurisdicciones = @(
    @{ nombre = "Nacional";   detalle = "Ciudad";       slug = "ciudad" },
    @{ nombre = "Provincia";  detalle = "Buenos Aires"; slug = "buenos-aires" },
    @{ nombre = "C$($ChOacute)rdoba";    detalle = "Provincial";   slug = "cordoba" },
    @{ nombre = "Santa Fe";   detalle = "Provincial";   slug = "santa-fe" },
    @{ nombre = "Entre R$($ChIacute)os"; detalle = "IAFAS";        slug = "entre-rios" },
    @{ nombre = "Montevideo"; detalle = "Uruguay";      slug = "uruguaya" }
)

Write-Output "Consultando resultados en $Base ..."
$PorJuris = @{}
$JurisError = @{}
$AlgunResultado = $false

foreach ($j in $Jurisdicciones) {
    $url = "$Base/quiniela/$($j.slug)"
    try {
        $html = Fetch-Page $url
        $parsed = Parse-QuinielaToday $html
        # Reject stale summary strips for Argentine quinielas when page explicitly reports another date
        if ($j.slug -ne "uruguaya" -and $parsed.Count -gt 0) {
            $fechaEsperadaDt = if ($Turno -eq "Nocturna" -and $Now.Hour -lt 9) { $Now.AddDays(-1) } else { $Now }
            $chk = Test-PageDateMatches -Html $html -ExpectedDt $fechaEsperadaDt -MesesEs $MesesEs
            if (-not $chk.ok) {
                Write-Output "  [AVISO] $($j.nombre): descartado por fecha - $($chk.motivo)"
                $parsed = @{}
            }
        }
        # Uruguaya page reports the 15:00 draw sometimes as "Matutina" and sometimes as "Vespertina" (same draw).
        # In Argentine agencies (Agencia Polosky), Montevideo plays in Matutina (15:00, Mon-Fri) and Nocturna (21:00, Mon-Sat).
        if ($j.slug -eq "uruguaya") {
            $txtU = Strip-Html $html
            $parsed = @{}
            $FechaAyerLargo = "$($Now.AddDays(-1).Day) de $($MesesEs[$Now.AddDays(-1).Month]) de $($Now.AddDays(-1).Year)"
            $FechaAyerSlash = $Now.AddDays(-1).ToString("dd/MM/yyyy")
            $mDirect = [regex]::Match($txtU, "ultimo turno disponible es la\s+(Matutina|Vespertina|Nocturna)\s+del\s+([^y]+?)\s+y tiene como cabeza el\s+(\d{4})", "IgnoreCase")
            if (-not $mDirect.Success) {
                $mDirect = [regex]::Match($txtU, "turno disponible es la\s+(Matutina|Vespertina|Nocturna)\s+del\s+(\d{1,2}\s+de\s+[a-z]+\s+de\s+\d{4})\s+y tiene como cabeza el\s+(\d{4})", "IgnoreCase")
            }
            if ($mDirect.Success) {
                $tnRaw = $mDirect.Groups[1].Value.Trim()
                $fecU  = $mDirect.Groups[2].Value.Trim()
                $cabU  = $mDirect.Groups[3].Value.Trim()
                $esHoy = ($fecU -eq $FechaTextoLargo)
                $esAyerNoct = ($tnRaw -ieq "Nocturna" -and $Turno -eq "Nocturna" -and $Now.Hour -lt 9 -and $fecU -eq $FechaAyerLargo)
                if ($esHoy -or $esAyerNoct) {
                    $tnAr = if ($tnRaw -ieq "Nocturna") { "Nocturna" } else { "Matutina" }
                    $parsed[$tnAr] = $cabU
                }
            }
            # Fallback if page header shows today's date (or yesterday's when checking Nocturna after midnight)
            $fechaHeaderOk = ($txtU -match [regex]::Escape($Now.ToString("dd/MM/yyyy"))) -or ($Turno -eq "Nocturna" -and $Now.Hour -lt 9 -and $txtU -match [regex]::Escape($FechaAyerSlash))
            if ($fechaHeaderOk) {
                foreach ($tnU in @("Matutina", "Vespertina", "Nocturna")) {
                    $mu = [regex]::Match($txtU, "$tnU\s+$ChMid\s+Cabeza\s+(\d{4})")
                    if ($mu.Success) {
                        $tnMap = if ($tnU -ieq "Nocturna") { "Nocturna" } else { "Matutina" }
                        if (-not $parsed.ContainsKey($tnMap)) {
                            $parsed[$tnMap] = $mu.Groups[1].Value
                        }
                    }
                }
            }
            # Montevideo has no 15:00 draw on Saturdays
            if ($Now.DayOfWeek -eq [DayOfWeek]::Saturday -and $parsed.ContainsKey("Matutina")) {
                $parsed.Remove("Matutina")
            }
        }
        $PorJuris[$j.slug] = $parsed
        $JurisError[$j.slug] = $false
        if ($parsed.Count -gt 0) { $AlgunResultado = $true }
        Write-Output "  [OK] $($j.nombre): $($parsed.Count) turno(s) publicado(s)"
    } catch {
        Write-Output "  [AVISO] No se pudo leer $($j.nombre): $($_.Exception.Message)"
        $PorJuris[$j.slug] = @{}
        $JurisError[$j.slug] = $true
    }
}

# Pick target turno (protect against total network outage on same day)
$TurnoElegido = $Turno
$PreservarResultadosTotal = $false
$TodosFallaron = (@($JurisError.Values | Where-Object { $_ -eq $true }).Count -eq $Jurisdicciones.Count)

if ($TodosFallaron -and $Datos.resultados -and $Datos.resultados.quinielas) {
    Write-Output "  [AVISO] Sin conexion con la fuente. Se conservan los ultimos resultados guardados ($($Datos.fecha))."
    $PreservarResultadosTotal = $true
} elseif ($TurnoElegido -eq "ultimo") {
    $orden = @("Nocturna", "Vespertina", "Matutina", "Primera", "Previa")
    $TurnoElegido = "Primera"
    foreach ($cand in $orden) {
        $provHas = $PorJuris["buenos-aires"].ContainsKey($cand)
        $nacHas  = $PorJuris["ciudad"].ContainsKey($cand)
        if ($provHas -or $nacHas) {
            $TurnoElegido = $cand
            break
        }
    }
}

if ($PreservarResultadosTotal) {
    $TituloRes = $Datos.resultados.titulo
    $NuevasQuinielas = $Datos.resultados.quinielas
    $AlgunResultado = (-not $Datos.es_ejemplo)
} else {
    Write-Output "Turno seleccionado: $TurnoElegido ($($HorariosTurno[$TurnoElegido]))"
    $TituloRes = "$($TitulosTurno[$TurnoElegido]) $ChMid $($HorariosTurno[$TurnoElegido])"
    $MismoTurnoHoy = ($MismaFecha -and $Datos.resultados.titulo -eq $TituloRes)
    $NuevasQuinielas = @()
    foreach ($j in $Jurisdicciones) {
        $dict = $PorJuris[$j.slug]
        $val = if ($dict.ContainsKey($TurnoElegido)) { $dict[$TurnoElegido] } else { "" }
        if ($val) {
            $NuevasQuinielas += [ordered]@{
                nombre  = $j.nombre
                detalle = $j.detalle
                cabeza  = $val
                estado  = "publicado"
            }
        } elseif ($JurisError[$j.slug] -and $MismoTurnoHoy) {
            $prevQ = Get-PrevQuiniela -DatosObj $Datos -Nombre $j.nombre
            if ($prevQ) {
                Write-Output "    -> Conservando valor previo de $($j.nombre) ($($prevQ.cabeza))"
                $NuevasQuinielas += $prevQ
                continue
            }
            $NuevasQuinielas += [ordered]@{
                nombre  = $j.nombre
                detalle = $j.detalle
                cabeza  = "----"
                estado  = "pendiente"
            }
        } else {
            $mvdSinSorteo = (@("Previa", "Primera", "Vespertina") -contains $TurnoElegido) -or ($TurnoElegido -eq "Matutina" -and $Now.DayOfWeek -eq [DayOfWeek]::Saturday)
            $detPend = if ($j.slug -eq "uruguaya" -and $mvdSinSorteo) {
                "Sin sorteo este turno"
            } else {
                $j.detalle
            }
            $NuevasQuinielas += [ordered]@{
                nombre  = $j.nombre
                detalle = $detPend
                cabeza  = "----"
                estado  = "pendiente"
            }
        }
    }
}

# Fetch atrasados reales (Provincia)
$AtrasadosActuales = $Datos.atrasados_y_favoritos.atrasados
$AtrasadosOk = $false
try {
    $htmlAtr = Fetch-Page "$Base/quiniela/buenos-aires/atrasados"
    $rows = [regex]::Matches($htmlAtr, '<tr[^>]*>.*?</tr>', 'Singleline')
    $parsedAtr = @()
    foreach ($r in $rows) {
        $rowTxt = Strip-Html $r.Value
        $ma = [regex]::Match($rowTxt, '^(\d{2})\s+(\d+)\s+sorteos')
        if ($ma.Success) {
            $parsedAtr += [ordered]@{
                numero = $ma.Groups[1].Value
                dias   = "$($ma.Groups[2].Value) sorteos sin salir"
            }
            if ($parsedAtr.Count -ge 4) { break }
        }
    }
    if ($parsedAtr.Count -ge 4) {
        $AtrasadosActuales = $parsedAtr
        $AtrasadosOk = $true
        Write-Output "  [OK] Atrasados Provincia actualizados: $(($parsedAtr | ForEach-Object { $_.numero }) -join ', ')"
    }
} catch {
    Write-Output "  [AVISO] No se pudieron actualizar atrasados (se conservan previos): $($_.Exception.Message)"
}

# Fetch pozos reales (Quini 6, Loto Plus, Telekino)
# 1) Quini 6
$prevQ6 = Get-PrevPozo -DatosObj $Datos -JuegoNombre "Quini 6"
$QuiniPozo = "Consultar"
$QuiniSub  = "Verific$($ChAacute) el pozo actualizado en el local"
$QuiniProx = "Pr$($ChOacute)ximo sorteo: $($PoceadoHorarios['quini6'])"
try {
    $txtQ6 = Strip-Html (Fetch-Page "$Base/quini-6")
    $mq = [regex]::Match($txtQ6, 'Pr.{1,2}ximo pozo estimado\s*\$\s*([\d\.]+)', 'IgnoreCase')
    if ($mq.Success) {
        $QuiniPozo = Format-Millones $mq.Groups[1].Value
        $QuiniSub  = "Pozo estimado para el pr$($ChOacute)ximo sorteo"
    }
    $mf = [regex]::Match($txtQ6, 'Pr.{1,2}ximo sorteo de Quini 6\s*[^\d]*(\d+).*?Fecha\s*(\d{2}/\d{2}/\d{4}).*?(\d{2}:\d{2})\s*hs', 'IgnoreCase')
    if ($mf.Success) {
        $QuiniProx = "Sorteo $($mf.Groups[1].Value) $ChMid $($mf.Groups[2].Value) $ChMid $($mf.Groups[3].Value) hs"
    }
    Write-Output "  [OK] Quini 6: $QuiniPozo ($QuiniProx)"
} catch {
    Write-Output "  [AVISO] Quini 6: $($_.Exception.Message)"
    if ($MismaFecha -and $prevQ6) {
        $QuiniPozo = $prevQ6.pozo
        $QuiniSub  = $prevQ6.subtexto
        $QuiniProx = $prevQ6.proximo
        Write-Output "    -> Conservando dato previo de hoy para Quini 6"
    }
}

# 2) Loto Plus
$prevLt = Get-PrevPozo -DatosObj $Datos -JuegoNombre "Loto Plus"
$LotoPozo = "Consultar"
$LotoSub  = "Verific$($ChAacute) el pozo actualizado en el local"
$LotoProx = "Pr$($ChOacute)ximo sorteo: $($PoceadoHorarios['loto_plus'])"
try {
    $txtLt = Strip-Html (Fetch-Page "$Base/loto-plus")
    $ml = [regex]::Match($txtLt, 'Pr.{1,2}ximo pozo:?\s*\$\s*([\d\.]+)', 'IgnoreCase')
    if ($ml.Success) {
        $LotoPozo = Format-Millones $ml.Groups[1].Value
        $LotoSub  = "Pozo estimado para el pr$($ChOacute)ximo sorteo"
    }
    $mlS = [regex]::Match($txtLt, 'Loto Plus\s*[^\d]*Sorteo\s+(\d+)\s+(\d{2}/\d{2}/\d{4})', 'IgnoreCase')
    if ($mlS.Success) {
        $LotoSub = "$($ChUacuteUp)ltimo sorteo: $($mlS.Groups[1].Value) ($($mlS.Groups[2].Value)) $ChMid Pozo acumulado"
    }
    Write-Output "  [OK] Loto Plus: $LotoPozo ($LotoSub)"
} catch {
    Write-Output "  [AVISO] Loto Plus: $($_.Exception.Message)"
    if ($MismaFecha -and $prevLt) {
        $LotoPozo = $prevLt.pozo
        $LotoSub  = $prevLt.subtexto
        $LotoProx = $prevLt.proximo
        Write-Output "    -> Conservando dato previo de hoy para Loto Plus"
    }
}

# 3) Telekino (primary: jugandoonline.com.ar for estimated jackpot + next draw, fallback: numerosenvivo.com.ar)
$prevTk = Get-PrevPozo -DatosObj $Datos -JuegoNombre "Telekino"
$TkPozo = "Consultar"
$TkSub  = "Consult$($ChAacute) el pozo estimado vigente en el local"
$TkProx = "Pr$($ChOacute)ximo sorteo: $($PoceadoHorarios['telekino'])"
$TkOk = $false

try {
    $txtTkJo = Strip-Html (Fetch-Page "https://www.jugandoonline.com.ar/TeleKino/")
    $mtkPozo = [regex]::Match($txtTkJo, 'Pozo estimado 15 Aciertos para el Pr.{1,2}ximo Sorteo\s*\$\s*([\d\.]+)', 'IgnoreCase')
    if ($mtkPozo.Success) {
        $TkPozo = Format-Millones $mtkPozo.Groups[1].Value
        $TkSub  = "Pozo estimado 15 aciertos"
        $TkOk = $true
    }
    $mtkTot = [regex]::Match($txtTkJo, 'Monto estimado a Premios para el Pr.{1,2}ximo Sorteo\s*\$\s*([\d\.]+)', 'IgnoreCase')
    if ($mtkTot.Success) {
        $TkSub = "Premios totales est.: $(Format-Millones $mtkTot.Groups[1].Value)"
    }
    $mtkProx = [regex]::Match($txtTkJo, 'Pr.{1,2}ximo Sorteo.*?(\d{4})\s+(\d{2})-(\d{2})-(\d{4})\s+([A-Z]+)', 'IgnoreCase')
    if ($mtkProx.Success) {
        $carton = $mtkProx.Groups[5].Value
        $cartonFmt = $carton.Substring(0, 1).ToUpper() + $carton.Substring(1).ToLower()
        $TkProx = "Sorteo $($mtkProx.Groups[1].Value) $ChMid $($mtkProx.Groups[2].Value)/$($mtkProx.Groups[3].Value)/$($mtkProx.Groups[4].Value) $ChMid Cart$($ChOacute)n $cartonFmt"
    }
    if ($TkOk) {
        Write-Output "  [OK] Telekino (jugandoonline): $TkPozo ($TkProx)"
    }
} catch {
    Write-Output "  [AVISO] Telekino (jugandoonline): $($_.Exception.Message)"
}

if (-not $TkOk) {
    try {
        $txtTk = Strip-Html (Fetch-Page "$Base/telekino")
        $mtkEst = [regex]::Match($txtTk, 'Pr.{1,2}ximo pozo(?: estimado)?:?\s*\$\s*([\d\.]+)', 'IgnoreCase')
        if ($mtkEst.Success) {
            $TkPozo = Format-Millones $mtkEst.Groups[1].Value
            $TkSub  = "Pozo estimado oficial"
            $TkOk = $true
        } else {
            $mtkPrev = [regex]::Match($txtTk, '15 aciertos\s*\.?\s*\$\s*([\d\.]+)', 'IgnoreCase')
            if ($mtkPrev.Success) {
                $TkSub = "$($ChUacuteUp)ltimo 15 aciertos: $(Format-Millones $mtkPrev.Groups[1].Value)"
            }
        }
        Write-Output "  [OK] Telekino (respaldo): $TkPozo ($TkSub)"
    } catch {
        Write-Output "  [AVISO] Telekino (respaldo): $($_.Exception.Message)"
        if ($MismaFecha -and $prevTk) {
            $TkPozo = $prevTk.pozo
            $TkSub  = $prevTk.subtexto
            $TkProx = $prevTk.proximo
            Write-Output "    -> Conservando dato previo de hoy para Telekino"
        }
    }
}

# Select efemeride automatically from data/efemerides.json (respect manual override on same date)
$EfemerideHoy = $null
if ($MismaFecha -and $Datos.efemeride -and ($Datos.efemeride.manual -eq $true)) {
    $EfemerideHoy = $Datos.efemeride
    Write-Output "  [OK] Efemeride manual conservada para $FechaIso"
} else {
    $propFecha = $Efemerides.por_fecha.PSObject.Properties[$MmDd]
    if ($propFecha) {
        $EfemerideHoy = $propFecha.Value
        Write-Output "  [OK] Efemeride especial ($MmDd): $($EfemerideHoy.titulo)"
    } else {
        $propDia = $Efemerides.por_dia_semana.PSObject.Properties[$DiaKey]
        if ($propDia) {
            # Deep clone via JSON roundtrip so we don't mutate template data
            $EfemerideHoy = ($propDia.Value | ConvertTo-Json -Depth 6) | ConvertFrom-Json
            # Refresh 3rd palpito with top real atrasado when available and distinct
            if ($AtrasadosActuales -and $AtrasadosActuales.Count -gt 0 -and $EfemerideHoy.palpitos -and $EfemerideHoy.palpitos.Count -ge 3) {
                $topAtr = [string]$AtrasadosActuales[0].numero
                $usados = @([string]$EfemerideHoy.numero, [string]$EfemerideHoy.palpitos[0].numero, [string]$EfemerideHoy.palpitos[1].numero)
                if ($topAtr -and ($usados -notcontains $topAtr)) {
                    $EfemerideHoy.palpitos[2].numero = $topAtr
                    $EfemerideHoy.palpitos[2].tag = "Atrasado"
                }
            }
            Write-Output "  [OK] Efemeride del dia ($DiaKey): $($EfemerideHoy.titulo)"
        } elseif ($Datos.efemeride) {
            $EfemerideHoy = $Datos.efemeride
        }
    }
}

# Build updated JSON object
# Before 10:15 AM no quiniela has drawn yet, so real atrasados/pozos count as live data (not "ejemplo")
$AlgunPozoOk = ($QuiniPozo -ne "Consultar") -or ($LotoPozo -ne "Consultar") -or ($TkPozo -ne "Consultar")
$HayDatosReales = $AlgunResultado -or $AtrasadosOk -or $AlgunPozoOk

$Actualizado = [ordered]@{
    _nota           = "Actualizado automaticamente desde numerosenvivo.com.ar y jugandoonline.com.ar ($($Now.ToString('yyyy-MM-dd HH:mm:ss')) ART). Favoritos editables a mano; agrega `"manual`": true dentro de efemeride para fijarla."
    es_ejemplo      = (-not $HayDatosReales)
    fecha           = $FechaIso
    actualizado_art = $Now.ToString("yyyy-MM-dd HH:mm:ss")
    etiqueta_fecha  = $FechaEtiqueta
    fuente          = "numerosenvivo.com.ar"
    resultados      = [ordered]@{
        titulo    = $TituloRes
        subtitulo = "Resultados a la cabeza $ChMid Todas las quinielas"
        quinielas = $NuevasQuinielas
        nota_pie  = "$($ChOpenE)Revis$($ChAacute) tu boleta y consult$($ChAacute) las 20 posiciones en el local!"
    }
    atrasados_y_favoritos = [ordered]@{
        titulo    = "Atrasados y Favoritos"
        subtitulo = "Estad$($ChIacute)stica real Provincia $ChMid Referencia del d$($ChIacute)a"
        atrasados = $AtrasadosActuales
        favoritos = $Datos.atrasados_y_favoritos.favoritos
        nota_pie  = "Referencia estad$($ChIacute)stica. $($ChOpenE)Pas$($ChAacute) a probar tu suerte por Agencia Polosky!"
    }
    efemeride = $EfemerideHoy
    pozos     = [ordered]@{
        titulo    = "$($ChOpenE)Pozos Millonarios!"
        subtitulo = "No te quedes afuera $ChMid Jug$($ChAacute) tu boleta antes del cierre"
        items     = @(
            [ordered]@{
                juego    = "Quini 6"
                pozo     = $QuiniPozo
                subtexto = $QuiniSub
                proximo  = $QuiniProx
                color    = "#70B552"
            },
            [ordered]@{
                juego    = "Loto Plus"
                pozo     = $LotoPozo
                subtexto = $LotoSub
                proximo  = $LotoProx
                color    = "#2F50A0"
            },
            [ordered]@{
                juego    = "Telekino"
                pozo     = $TkPozo
                subtexto = $TkSub
                proximo  = $TkProx
                color    = "#D93838"
            }
        )
        nota_pie  = "Verific$($ChAacute) el monto oficial actualizado en Agencia Polosky."
    }
}

$JsonOut = $Actualizado | ConvertTo-Json -Depth 10
[System.IO.File]::WriteAllText($DatosPath, $JsonOut, $Utf8NoBom)
Write-Output "OK - datos-del-dia.json actualizado para $FechaIso ($TituloRes)."
