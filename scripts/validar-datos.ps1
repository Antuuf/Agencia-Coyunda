param(
    [ValidateSet("todas", "manana", "resultados", "atrasados", "efemeride", "pozos")]
    [string]$Tipo = "todas",
    [switch]$ModoAutomatico,
    [switch]$PermitirFechaDistinta,
    [string]$FechaEsperada = ""
)

$ErrorActionPreference = "Stop"

$Root = Split-Path -Parent $PSScriptRoot
$DatosPath = Join-Path $Root "data\datos-del-dia.json"
$SuenosPath = Join-Path $Root "data\suenos.json"

# Unicode constants (keep source strictly ASCII for PS 5.1 safety)
$ChAacute = [char]0x00E1
$ChEacute = [char]0x00E9
$ChIacute = [char]0x00ED
$ChOacute = [char]0x00F3

function Read-Utf8Text([string]$Path) {
    return [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
}

function Get-FechaEtiquetaEsperada([datetime]$Dt) {
    $dias = @("Domingo", "Lunes", "Martes", "Mi$($ChEacute)rcoles", "Jueves", "Viernes", "S$($ChAacute)bado")
    $meses = @("", "enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre")
    return "$($dias[[int]$Dt.DayOfWeek]) $($Dt.Day) de $($meses[$Dt.Month]) de $($Dt.Year)"
}

function Test-SuenoExiste([string]$Numero, $SuenosObj) {
    if ([string]::IsNullOrWhiteSpace($Numero)) { return $false }
    $clean = $Numero.Trim()
    $key = if ($clean.Length -ge 2) { $clean.Substring($clean.Length - 2) } else { $clean.PadLeft(2, '0') }
    return ($null -ne $SuenosObj.PSObject.Properties[$key])
}

$Errores = New-Object System.Collections.Generic.List[string]
$Avisos  = New-Object System.Collections.Generic.List[string]

if (-not (Test-Path $DatosPath)) {
    throw "No existe $DatosPath"
}

$Datos  = (Read-Utf8Text $DatosPath) | ConvertFrom-Json
$Suenos = (Read-Utf8Text $SuenosPath) | ConvertFrom-Json

# Determine Argentina local "today"
try {
    $TzArg = [System.TimeZoneInfo]::FindSystemTimeZoneById("Argentina Standard Time")
    $NowArg = [System.TimeZoneInfo]::ConvertTimeFromUtc([DateTime]::UtcNow, $TzArg)
} catch {
    $NowArg = Get-Date
}
$HoyIso = if ($FechaEsperada) { $FechaEsperada } else { $NowArg.ToString("yyyy-MM-dd") }

# 1) Date & label validation (always checked)
$DatosFechaDt = $null
try {
    $DatosFechaDt = [datetime]::ParseExact([string]$Datos.fecha, "yyyy-MM-dd", [System.Globalization.CultureInfo]::InvariantCulture)
} catch {
    $Errores.Add("Fecha invalida en datos-del-dia.json: '$($Datos.fecha)' (se espera yyyy-MM-dd).")
}

if ($DatosFechaDt) {
    $etiquetaEsperada = Get-FechaEtiquetaEsperada $DatosFechaDt
    if ([string]$Datos.etiqueta_fecha -ne $etiquetaEsperada) {
        $Errores.Add("etiqueta_fecha no coincide con fecha: '$($Datos.etiqueta_fecha)' vs esperada '$etiquetaEsperada'.")
    }
    if (-not $PermitirFechaDistinta -and [string]$Datos.fecha -ne $HoyIso) {
        $Errores.Add("Los datos son de otra fecha ($($Datos.fecha)), pero hoy en Argentina es $HoyIso.")
    }
}

if ($ModoAutomatico -and $Datos.es_ejemplo -eq $true) {
    $Errores.Add("es_ejemplo=true en corrida automatica: no se permite generar ni enviar datos de ejemplo.")
}

$ValidarTipos = switch ($Tipo) {
    "todas"  { @("resultados", "atrasados", "efemeride", "pozos") }
    "manana" { @("efemeride", "atrasados", "pozos") }
    default  { @($Tipo) }
}

# 2) Resultados validation
if ($ValidarTipos -contains "resultados") {
    $res = $Datos.resultados
    if (-not $res -or -not $res.quinielas -or $res.quinielas.Count -eq 0) {
        $Errores.Add("Falta la seccion resultados.quinielas.")
    } else {
        $tituloRes = [string]$res.titulo
        $vistos = @{}
        $esSabado = ($DatosFechaDt -and $DatosFechaDt.DayOfWeek -eq [DayOfWeek]::Saturday)
        $mvdDebeNoJugar = ($tituloRes -match '^(La Previa|La Primera|Vespertina)') -or ($tituloRes -match '^Matutina' -and $esSabado)

        foreach ($q in $res.quinielas) {
            $nom = [string]$q.nombre
            if ($vistos.ContainsKey($nom)) {
                $Errores.Add("Quiniela duplicada en resultados: $nom.")
            }
            $vistos[$nom] = $true

            $cab = [string]$q.cabeza
            $est = [string]$q.estado
            if ($est -eq "publicado") {
                if ($cab -notmatch '^\d{4}$') {
                    $Errores.Add("Cabeza invalida para $nom (estado=publicado): '$cab'.")
                } elseif (-not (Test-SuenoExiste -Numero $cab -SuenosObj $Suenos)) {
                    $Errores.Add("No se encontro sueno para la cabeza '$cab' de $nom.")
                }
            } elseif ($est -eq "pendiente") {
                if ($cab -ne "----") {
                    $Errores.Add("Cabeza inconsistente para $nom (estado=pendiente debe ser '----', vino '$cab').")
                }
            } else {
                $Errores.Add("Estado invalido para ${nom}: '$est'.")
            }

            if ($nom -eq "Montevideo" -and $mvdDebeNoJugar -and $est -eq "publicado") {
                $Errores.Add("Regla de negocio violada: Montevideo no juega en '$tituloRes' ($($Datos.fecha)).")
            }
        }
    }
}

# 3) Atrasados y Favoritos validation
if ($ValidarTipos -contains "atrasados") {
    $af = $Datos.atrasados_y_favoritos
    if (-not $af -or -not $af.atrasados -or $af.atrasados.Count -lt 4) {
        $Errores.Add("Faltan atrasados (se esperan 4 numeros).")
    } else {
        $atrVistos = @{}
        foreach ($a in $af.atrasados) {
            $num = [string]$a.numero
            if ($num -notmatch '^\d{2}$') {
                $Errores.Add("Numero atrasado invalido: '$num' (se esperan 2 digitos).")
            }
            if ($atrVistos.ContainsKey($num)) {
                $Errores.Add("Numero atrasado duplicado: '$num'.")
            }
            $atrVistos[$num] = $true
            if ([string]$a.dias -notmatch '^\d+\s+sorteos') {
                $Avisos.Add("Formato inusual en atraso de ${num}: '$($a.dias)'.")
            }
            if (-not (Test-SuenoExiste -Numero $num -SuenosObj $Suenos)) {
                $Errores.Add("Atrasado '$num' no existe en suenos.json.")
            }
        }
    }
    if (-not $af -or -not $af.favoritos -or $af.favoritos.Count -lt 1) {
        $Errores.Add("Faltan favoritos del barrio.")
    } else {
        foreach ($f in $af.favoritos) {
            if ([string]$f.numero -notmatch '^\d{2}$') {
                $Errores.Add("Favorito invalido: '$($f.numero)' (se esperan 2 digitos).")
            }
        }
    }
}

# 4) Efemeride validation
if ($ValidarTipos -contains "efemeride") {
    $ef = $Datos.efemeride
    if (-not $ef) {
        $Errores.Add("Falta la seccion efemeride.")
    } else {
        foreach ($campo in @("titulo", "descripcion", "numero", "motivo", "cta", "pregunta")) {
            if ([string]::IsNullOrWhiteSpace([string]$ef.$campo)) {
                $Errores.Add("Falta el campo efemeride.$campo.")
            }
        }
        if ([string]$ef.numero -notmatch '^\d{2}$') {
            $Errores.Add("efemeride.numero invalido: '$($ef.numero)' (se esperan 2 digitos).")
        }
        if (-not $ef.palpitos -or $ef.palpitos.Count -ne 3) {
            $Errores.Add("efemeride.palpitos debe tener exactamente 3 elementos.")
        } else {
            foreach ($p in $ef.palpitos) {
                if ([string]$p.numero -notmatch '^\d{2}$') {
                    $Errores.Add("Palpito invalido en efemeride: '$($p.numero)'.")
                }
            }
        }
        if (-not $ef.cifras_jugar -or $ef.cifras_jugar.Count -ne 4) {
            $Errores.Add("efemeride.cifras_jugar debe tener exactamente 4 elementos.")
        } else {
            foreach ($c in $ef.cifras_jugar) {
                if ([string]$c.numero -notmatch '^\d{3,4}$') {
                    $Errores.Add("Cifra invalida en efemeride: '$($c.numero)'.")
                }
            }
        }
        if (-not $ef.redoblonas -or $ef.redoblonas.Count -ne 3) {
            $Errores.Add("efemeride.redoblonas debe tener exactamente 3 elementos.")
        }
    }
}

# 5) Pozos validation (including check that upcoming draw dates aren't already in the past!)
if ($ValidarTipos -contains "pozos") {
    $pz = $Datos.pozos
    if (-not $pz -or -not $pz.items -or $pz.items.Count -ne 3) {
        $Errores.Add("La seccion pozos.items debe tener exactamente 3 juegos.")
    } else {
        $hoyBase = if ($DatosFechaDt) { $DatosFechaDt.Date } else { $NowArg.Date }
        foreach ($it in $pz.items) {
            $juego = [string]$it.juego
            $pozo  = [string]$it.pozo
            $prox  = [string]$it.proximo

            if ($pozo -ne "Consultar" -and $pozo -notmatch '^\$\s*[\d\.]+(?:\s+millones)?$') {
                $Errores.Add("Monto invalido en pozo de ${juego}: '$pozo'.")
            }
            if ($pozo -eq "Consultar") {
                $Avisos.Add("$juego figura como 'Consultar' (no se encontro monto vigente).")
            }

            # If 'proximo' contains a dd/MM/yyyy date, make sure it hasn't already passed!
            $mp = [regex]::Match($prox, '(\d{2}/\d{2}/\d{4})')
            if ($mp.Success) {
                try {
                    $dtProx = [datetime]::ParseExact($mp.Groups[1].Value, "dd/MM/yyyy", [System.Globalization.CultureInfo]::InvariantCulture).Date
                    if ($dtProx -lt $hoyBase) {
                        $Errores.Add("Fecha de proximo sorteo vencida para ${juego}: $($mp.Groups[1].Value) (hoy es $($hoyBase.ToString('dd/MM/yyyy'))).")
                    }
                } catch {}
            }

            # If 'subtexto' mentions 'Ultimo sorteo: N (dd/MM/yyyy)', ensure it's not in the future
            $mu = [regex]::Match([string]$it.subtexto, '(\d{2}/\d{2}/\d{4})')
            if ($mu.Success) {
                try {
                    $dtUlt = [datetime]::ParseExact($mu.Groups[1].Value, "dd/MM/yyyy", [System.Globalization.CultureInfo]::InvariantCulture).Date
                    if ($dtUlt -gt $hoyBase) {
                        $Errores.Add("Fecha de ultimo sorteo en el futuro para ${juego}: $($mu.Groups[1].Value).")
                    }
                } catch {}
            }
        }
    }
}

foreach ($av in $Avisos) {
    Write-Output "[AVISO] $av"
}

if ($Errores.Count -gt 0) {
    Write-Output "[ERROR] Validacion fallida ($($Errores.Count) problema(s)):"
    foreach ($er in $Errores) {
        Write-Output "  - $er"
    }
    exit 1
}

Write-Output "OK - Validacion superada para '$Tipo' (fecha=$($Datos.fecha), avisos=$($Avisos.Count))."
exit 0
