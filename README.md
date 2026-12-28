# Agencia Polosky — Generador Automático de Publicaciones para Facebook

Sistema local para **Agencia Polosky** (La Coyunda 2607, Ituzaingó, PBA) que descarga **resultados reales, números atrasados y pozos acumulados**, y genera **4 placas listas para publicar (`1080×1350`)** + sus **textos (`.txt`)** con el logo y los colores exactos de la agencia (`#2F50A0` y `#70B552`).

Funciona de forma **100% nativa en Windows** (PowerShell + Microsoft Edge, sin instalar Node.js ni Python).

---

## Uso diario en 1 clic

Hacé doble clic en **`Generar-Publicaciones.bat`**:
1. Descarga datos reales de `https://numerosenvivo.com.ar/` (`scripts/actualizar-datos.ps1`):
   - **6 quinielas:** Nacional, Provincia, Córdoba, Santa Fe, Entre Ríos y Montevideo (nota: Montevideo sortea Vespertina y Nocturna).
   - **Atrasados reales de Provincia** (últimos 120 sorteos observados).
   - **Pozos acumulados:** Quini 6, Loto Plus y Telekino (si un monto no aparece en texto, queda como `"Consultar"` para no inventar números).
2. Genera las 4 placas `.png` y los 4 textos `.txt` en `salida/YYYY-MM-DD/`.

> Si querés elegir un turno puntual (por ejemplo `Previa`, `Primera`, `Matutina`, `Vespertina` o `Nocturna`):
> ```powershell
> powershell -NoProfile -ExecutionPolicy Bypass -File scripts\actualizar-datos.ps1 -Turno Matutina
> powershell -NoProfile -ExecutionPolicy Bypass -File scripts\generar-placas.ps1 -Tipo todas
> ```

---

## Qué podés editar a mano

- `config/agencia.json` — Teléfono, horario, dirección, colores, logo y hashtags.
- `data/datos-del-dia.json` — Favoritos del barrio y ajustes manuales (agregá `"manual": true` dentro de `efemeride` si querés fijar una fecha puntual).
- `data/suenos.json` — Tabla de los sueños (`00` al `99`).
- `data/efemerides.json` — Efemérides especiales (`por_fecha`) y respaldo automático por día de la semana (`por_dia_semana`).
- `data/sorteos.json` — Horarios oficiales de turnos y poceados (fuente única).
- `assets/logo.png` — Logo oficial usado en las 4 placas.

---

## Automatización en la nube sin dejar la PC prendida (Telegram + GitHub Actions)

Para recibir las placas y los textos listos en tu celular a cada horario (y publicarlas en segundos en tu perfil personal de Facebook), seguí [GUIA-TELEGRAM-GITHUB.md](GUIA-TELEGRAM-GITHUB.md).

---

## Archivos de salida

Cada ejecución guarda en `C:\Anto\Proyectos\coyunda\salida\YYYY-MM-DD\`:
- `01_resultados.png` + `.txt`
- `02_atrasados_favoritos.png` + `.txt`
- `03_efemeride.png` + `.txt`
- `04_pozos_acumulados.png` + `.txt`

> **Recomendación:** antes de publicar en Facebook, dale un vistazo rápido a `01_resultados.png` y `04_pozos_acumulados.png` (especialmente en los primeros días) para confirmar que todo esté al día y coincida con tu tablero oficial.
