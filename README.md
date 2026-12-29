# Agencia Polosky — Pipeline Automatizado de Datos y Generación de Reportes Visuales

![PowerShell](https://img.shields.io/badge/PowerShell-5.1-5391FE?logo=powershell&logoColor=white)
![GitHub Actions](https://img.shields.io/badge/GitHub%20Actions-CI%2FCD-2088FF?logo=githubactions&logoColor=white)
![Telegram Bot API](https://img.shields.io/badge/Telegram-Bot%20API-26A5E4?logo=telegram&logoColor=white)
![Headless Edge](https://img.shields.io/badge/Render-Headless%20Edge-0078D7?logo=microsoftedge&logoColor=white)
![Zero Dependencies](https://img.shields.io/badge/Dependencias-0%20externas-2ea44f)

Sistema **end-to-end** construido para un comercio real (**Agencia Polosky**, Ituzaingó, PBA) que ingesta datos reales desde la web, los valida y transforma según reglas de negocio, genera **4 placas gráficas determinísticas (`1080×1350`)** con sus textos listos para publicar y las entrega automáticamente en Telegram mediante **GitHub Actions** — **sin servidores pagos, sin PC encendida y sin dependencias externas** (ni Node.js ni Python).

---

## Problema y solución

| Antes (manual) | Después (automatizado) |
|---|---|
| Consultar 6 quinielas, atrasados y 3 poceados varias veces al día | Ingesta automática multi-fuente con respaldo ante fallos de red |
| Diseñar placas y redactar textos con hashtags y aviso legal a mano | Renderizado HTML→PNG determinístico (`1080×1350`) + copy `.txt` |
| Estar frente a la PC en cada horario de sorteo | Orquestación en la nube (GitHub Actions) con entrega móvil vía Telegram |
| Riesgo de publicar datos viejos o incompletos | Validación de publicación, estado persistido (`actions/cache`) y reintentos cada 10 min |

---

## Arquitectura del pipeline

```mermaid
flowchart LR
    A["Fuentes web<br/>numerosenvivo.com.ar<br/>jugandoonline.com.ar"] --> B["Extracción y limpieza<br/>scripts/actualizar-datos.ps1"]
    C["Datos de referencia<br/>sorteos.json · suenos.json<br/>efemerides.json · agencia.json"] --> B
    B --> D["Estado estructurado<br/>data/datos-del-dia.json"]
    D --> E["Generación de reportes<br/>scripts/generar-placas.ps1<br/>HTML/CSS + Headless Edge"]
    E --> F["Artefactos diarios<br/>4 PNG (1080x1350) + 4 TXT"]
    F --> G["Entrega idempotente<br/>scripts/enviar-telegram.ps1"]
    G --> H["Telegram móvil<br/>(listo para publicar)"]
    I["GitHub Actions<br/>cron UTC→ART + actions/cache"] -. orquesta .-> B
    I -. controla reintentos .-> G
```

---

## Ejemplos de salida generados

> Muestra real correspondiente a la corrida del **28/12/2026** (Vespertina · 18:00 hs).

<table>
  <tr>
    <td align="center"><b>01 · Resultados por turno</b></td>
    <td align="center"><b>02 · Atrasados reales y favoritos</b></td>
  </tr>
  <tr>
    <td><img src="docs/examples/01_resultados.png" alt="Placa de resultados Vespertina" width="420"></td>
    <td><img src="docs/examples/02_atrasados_favoritos.png" alt="Placa de atrasados y favoritos" width="420"></td>
  </tr>
  <tr>
    <td align="center"><b>03 · Efeméride y pálpitos</b></td>
    <td align="center"><b>04 · Pozos acumulados</b></td>
  </tr>
  <tr>
    <td><img src="docs/examples/03_efemeride.png" alt="Placa de efeméride del día" width="420"></td>
    <td><img src="docs/examples/04_pozos_acumulados.png" alt="Placa de pozos acumulados" width="420"></td>
  </tr>
</table>

---

## Decisiones técnicas destacadas

1. **Idempotencia y reintentos eficientes sin `sleep`:**
   En vez de mantener el runner bloqueado esperando 10–30 minutos (lo que desperdicia cuota de cómputo en GitHub Actions), el workflow usa **crons escalonados cada 10 minutos** combinados con `actions/cache`. Se guarda la firma (`Nombre=Cabeza`) de lo ya enviado; si no hubo novedades no vuelve a renderizar con Edge ni reenvía imágenes duplicadas, y si el turno ya está completo se corta en segundos.
2. **Normalización horaria explícita (`UTC → America/Argentina`):**
   Los runners en la nube operan en UTC. El pipeline convierte explícitamente usando `Argentina Standard Time` (`UTC-3`) para que el sorteo **Nocturno (21:30 ART = 00:30 UTC del día siguiente)** no quede etiquetado con la fecha ni la efeméride equivocada.
3. **Estrategia multi-fuente y degradación elegante (*graceful degradation*):**
   - **Telekino** consulta primero `jugandoonline.com.ar` (pozo estimado, premios totales y próximo cartón) y cae en respaldo sobre `numerosenvivo.com.ar`.
   - Ante caídas de red o respuestas parciales, el scraper preserva los últimos datos válidos del mismo día en lugar de sobrescribir con valores vacíos.
   - Si un dato no puede verificarse (por ejemplo un monto ausente), se marca explícitamente como `"Consultar"` en vez de inventar cifras.
4. **Mapeo correcto de reglas de dominio:**
   - **Montevideo** juega en **Matutina (15:00 hs, lun–vie)** y **Nocturna (21:00 hs, lun–sáb)** — nunca en *Previa*, *Primera* ni *Vespertina*. El scraper reconcilia automáticamente la etiqueta `"Vespertina"` que usa la fuente web para el sorteo uruguayo de las 15:00 hs y la mapea al turno argentino **Matutina**.
   - Cruce automático de las últimas dos cifras contra la tabla tradicional de los sueños (`00–99`).
   - Selección automática de efeméride por fecha especial (`por_fecha`) con respaldo por día de la semana (`por_dia_semana`) enriquecido con el número más atrasado real.
5. **UX móvil y manejo seguro de credenciales:**
   Cada placa se envía por Telegram como `sendPhoto` + `sendMessage` separado (evita el límite de 1.024 caracteres de captions y permite copiar el texto en un toque). Las credenciales (`TELEGRAM_BOT_TOKEN`, `TELEGRAM_CHAT_ID`) viven exclusivamente en **GitHub Secrets**.
6. **Cero dependencias externas y código ASCII-safe:**
   Scripts nativos en PowerShell 5.1 + Microsoft Edge headless (preinstalado en Windows y en runners `windows-latest`), evitando problemas de encoding en entornos legacy mediante constantes Unicode.

---

## Programación automática (hora Argentina, UTC-3)

| Horario (ART) | Días | Reintentos (+10 min) | Salida |
|---|---|---|---|
| **06:00 hs** | Todos los días | — | Efeméride + Atrasados/Favoritos + Pozos |
| **10:35 hs** | Lun a Sáb | 10:45 · 10:55 · 11:05 | Resultados **La Previa** (5 quinielas) |
| **12:25 hs** | Lun a Sáb | 12:35 · 12:45 · 12:55 | Resultados **La Primera** (5 quinielas) |
| **15:25 hs** | Lun a Sáb | 15:35 · 15:45 · 15:55 | Resultados **Matutina** (6 quinielas; 5 los sáb) |
| **18:25 hs** | Lun a Sáb | 18:35 · 18:45 · 18:55 | Resultados **Vespertina** (5 quinielas) |
| **21:30 hs** | Lun a Sáb | 21:40 · 21:50 · 22:00 | Resultados **Nocturna** (6 quinielas) |

> Los turnos también pueden dispararse manualmente desde **Actions → Run workflow** eligiendo `modo` y `turno`.

---

## Estructura del repositorio

```text
.
├── .github/workflows/
│   └── publicar-telegram.yml   # Orquestación cron, concurrencia y estado con cache
├── assets/
│   └── logo.png                # Logo oficial renderizado en las 4 placas
├── config/
│   ├── agencia.json            # Identidad visual, horarios, contacto y hashtags
│   └── telegram.example.json   # Plantilla de configuración local (sin secretos)
├── data/
│   ├── datos-del-dia.json      # Snapshot del último estado extraído
│   ├── efemerides.json         # Fechas especiales y plantillas por día de semana
│   ├── sorteos.json            # Fuente única de verdad de turnos y poceados
│   └── suenos.json             # Diccionario tradicional 00–99
├── docs/examples/              # Placas de muestra para documentación
├── scripts/
│   ├── actualizar-datos.ps1    # Ingesta, validación y transformación (ETL)
│   ├── generar-placas.ps1      # Motor de plantillas HTML→PNG + generación de copy
│   └── enviar-telegram.ps1     # Envío idempotente y seguimiento de parciales
├── templates/                  # Plantillas HTML/CSS 1080×1350
│   ├── resultados.html
│   ├── atrasados.html
│   ├── efemeride.html
│   └── pozos.html
├── Generar-Publicaciones.bat   # Ejecución local en 1 clic
├── GUIA-TELEGRAM-GITHUB.md     # Guía paso a paso de despliegue
└── README.md
```

---

## Uso rápido

### Opción 1 — Local (Windows, 1 clic)
Hacé doble clic en `Generar-Publicaciones.bat`. Descarga datos reales, genera los 4 `.png` y 4 `.txt` en `salida/YYYY-MM-DD/` y abre la carpeta automáticamente.

Para un turno puntual:
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\actualizar-datos.ps1 -Turno Matutina
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\generar-placas.ps1 -Tipo todas
```

### Opción 2 — Automatizado en la nube (GitHub Actions + Telegram)
Seguí la guía paso a paso en [GUIA-TELEGRAM-GITHUB.md](GUIA-TELEGRAM-GITHUB.md) para crear el bot en `@BotFather`, cargar los dos Secrets (`TELEGRAM_BOT_TOKEN` y `TELEGRAM_CHAT_ID`) y activar la ejecución programada.

### Prueba local sin enviar mensajes
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\enviar-telegram.ps1 -Tipo todas -Simular
```

---

## Próximos pasos (roadmap de Data Science)

Ideas planificadas para evolucionar el proyecto hacia análisis histórico y modelado estadístico:
- **Almacenamiento histórico (CSV / Parquet / SQLite):** persistir cada sorteo con timestamp para construir series de tiempo propias por jurisdicción y turno.
- **Pruebas estadísticas de aleatoriedad:** tests χ² de bondad de ajuste y distribución de frecuencias por decena/terminación para auditar si los "números atrasados" responden a varianza aleatoria (falacia del apostador).
- **Dashboard y alertas:** monitoreo de latencia de publicación por jurisdicción y tasa de fallos de scraping.
- **Tests automatizados de parsers:** fixtures HTML congelados para detectar cambios en la estructura de las fuentes externas.

---

> **Aviso de uso responsable:** este proyecto fue desarrollado con fines informativos y de automatización comercial para una agencia oficial. Incluye en todas las piezas la leyenda obligatoria de juego responsable (`+18 · 0800-444-4000`).
