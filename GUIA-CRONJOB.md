# Guía: Horarios exactos en hora Argentina con `cron-job.org` (gratis)

El `schedule` gratuito de GitHub Actions **no garantiza puntualidad** (puede retrasarse horas, como pasó con la Nocturna llegando a las 4:00 AM).  
Con **[cron-job.org](https://cron-job.org)** (100% gratis) los trabajos se disparan **al minuto exacto** en hora Argentina (`America/Argentina/Buenos_Aires`) llamando al `workflow_dispatch` de GitHub con `"automatico": true` (activa las validaciones de fecha, ventana horaria, reintentos y anti-duplicado).

---

## Paso 1 — Crear un Token fino de GitHub (2 minutos)

1. Entrá a **GitHub → Settings → Developer settings → Personal access tokens → Fine-grained tokens**.
2. Tocá **Generate new token**:
   - **Token name:** `cron-job-agencia-polosky`
   - **Expiration:** elegí la duración máxima disponible (ej. 90 días o 1 año).
   - **Repository access:** **Only select repositories** → elegí **`Antuuf/Agencia-Coyunda`**.
   - **Permissions → Repository permissions → Actions:** **`Read and write`**.
3. Copiá el token generado (`github_pat_...`). **Guardalo bien, no se vuelve a mostrar.**

---

## Paso 2 — Crear los trabajos en `cron-job.org`

1. Creá una cuenta gratis en [cron-job.org](https://cron-job.org) y entrá a **Cronjobs → Create cronjob**.
2. En **todos** los trabajos usá la **misma URL**:
   ```
   https://api.github.com/repos/Antuuf/Agencia-Coyunda/actions/workflows/publicar-telegram.yml/dispatches
   ```
3. En **Advanced** de cada trabajo:
   - **Request method:** `POST`
   - **Headers:**
     - `Accept`: `application/vnd.github+json`
     - `Authorization`: `Bearer TU_TOKEN_GITHUB_PAT`
     - `X-GitHub-Api-Version`: `2022-11-28`
     - `Content-Type`: `application/json`
     - `User-Agent`: `cron-job-org`
   - **Timezone:** `America/Argentina/Buenos_Aires`

4. **Request Body (JSON)** y horarios exactos:

| Nombre | Horario (ART) | Días | Body JSON |
|---|---|---|---|
| Mañana (1 vez/día) | `06:00` | Todos | `{"ref":"main","inputs":{"modo":"manana","turno":"ultimo","automatico":true}}` |
| La Previa | `10:35` (opc. +10: `10:45`, `10:55`, `11:05`) | Lun a Sáb | `{"ref":"main","inputs":{"modo":"resultados","turno":"Previa","automatico":true}}` |
| La Primera | `12:25` (opc. +10: `12:35`, `12:45`, `12:55`) | Lun a Sáb | `{"ref":"main","inputs":{"modo":"resultados","turno":"Primera","automatico":true}}` |
| Matutina | `15:25` (opc. +10: `15:35`, `15:45`, `15:55`) | Lun a Sáb | `{"ref":"main","inputs":{"modo":"resultados","turno":"Matutina","automatico":true}}` |
| Vespertina | `18:25` (opc. +10: `18:35`, `18:45`, `18:55`) | Lun a Sáb | `{"ref":"main","inputs":{"modo":"resultados","turno":"Vespertina","automatico":true}}` |
| Nocturna | `21:30` (opc. +10: `21:40`, `21:50`, `22:00`) | Lun a Sáb | `{"ref":"main","inputs":{"modo":"resultados","turno":"Nocturna","automatico":true}}` |

> Como el JSON lleva `"automatico": true`, si agregás reintentos +10/+20/+30 min **no se duplica nada** y solo reenvía si apareció una quiniela nueva. Y la corrida de las `06:00` sigue bloqueada a **1 sola vez por día**.

---

## Paso 3 — Probar y apagar el `schedule` de GitHub

1. En `cron-job.org`, tocá **Test run** en uno de los trabajos (debe responder HTTP **`204`**).
2. Confirmá en GitHub Actions que disparó y te llegó a Telegram.
3. Avisame y **quitamos el bloque `on: schedule`** de `.github/workflows/publicar-telegram.yml` para que quede 100% manejado por `cron-job.org` con puntualidad exacta.
