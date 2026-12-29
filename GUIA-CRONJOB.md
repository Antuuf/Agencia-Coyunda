# Guía: Horarios exactos en hora Argentina con `cron-job.org` (gratis)

El `schedule` gratuito de GitHub Actions **no garantiza puntualidad** (puede retrasarse horas, como pasó con la Nocturna llegando a las 4:00 AM).  
Con **[cron-job.org](https://cron-job.org)** (100% gratis) los trabajos se disparan **al minuto exacto** en hora Argentina (`America/Argentina/Buenos_Aires`) llamando al `workflow_dispatch` de GitHub.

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

4. **Request Body (JSON)** y horarios sugeridos:

| Nombre | Horario (ART) | Días | Body JSON |
|---|---|---|---|
| Mañana (Efeméride + Atrasados + Pozos) | `08:30` | Todos | `{"ref":"main","inputs":{"modo":"manana","turno":"ultimo"}}` |
| La Previa | `10:35` | Lun a Sáb | `{"ref":"main","inputs":{"modo":"resultados","turno":"Previa"}}` |
| La Primera | `12:25` | Lun a Sáb | `{"ref":"main","inputs":{"modo":"resultados","turno":"Primera"}}` |
| Matutina | `15:25` | Lun a Sáb | `{"ref":"main","inputs":{"modo":"resultados","turno":"Matutina"}}` |
| Vespertina | `18:25` | Lun a Sáb | `{"ref":"main","inputs":{"modo":"resultados","turno":"Vespertina"}}` |
| Nocturna | `21:30` | Lun a Sáb | `{"ref":"main","inputs":{"modo":"resultados","turno":"Nocturna"}}` |

*(Si querés que además reintente cuando falte alguna provincia, duplicás cada turno +10 min y +20 min; si los activás, conviene que el workflow también controle estado cuando viene de `workflow_dispatch` o agregamos un parámetro `automatico: true` en el YAML.)*

---

## Paso 3 — Avisarme para apagar el `cron` de GitHub

Una vez que pruebes el primer disparo desde `cron-job.org` (botón **Test run**), avisame y **quitamos el bloque `on: schedule`** de `.github/workflows/publicar-telegram.yml` para que nunca más corra duplicado ni fuera de hora.
