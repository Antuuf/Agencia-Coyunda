# Guía rápida: Recibir las placas automáticamente en tu celular (Telegram + GitHub Actions)

Con esta configuración **no necesitás tener la PC prendida**: GitHub Actions genera las placas en la nube en los horarios de Argentina y te manda **la imagen PNG + el texto listo para copiar** directo a tu Telegram. Desde el celu, guardás la imagen, tocás copiar en el mensaje y lo pegás en tu perfil de Facebook en 10 segundos (sin riesgo de bloqueo).

---

## Paso 1 — Crear tu bot de Telegram (2 minutos)

1. Abrí Telegram y buscá **`@BotFather`** (verificado con tilde azul).
2. Enviá el comando `/newbot`.
3. Elegí un nombre (ej. `Agencia Polosky Bot`) y un usuario terminado en `bot` (ej. `agencia_polosky_bot`).
4. Copiá el **token** que te entrega (tiene forma `1234567890:AAH...`). Ese es tu **`TELEGRAM_BOT_TOKEN`**.
5. Abrí el chat de tu nuevo bot y tocá **Iniciar** (o mandale `/start` o `hola`). *Sin este paso, el bot no puede escribirte.*

## Paso 2 — Obtener tu Chat ID (1 minuto)

1. Abrí en tu navegador (reemplazando `TU_TOKEN`):
   ```
   https://api.telegram.org/botTU_TOKEN/getUpdates
   ```
2. Buscá `"chat":{"id":123456789,...}` y copiá ese número. Ese es tu **`TELEGRAM_CHAT_ID`**.

*(Alternativa: mandale un mensaje a `@userinfobot` en Telegram y copiá tu `Id`.)*

---

## Paso 3 — Subir el proyecto a un repositorio privado en GitHub

1. Creá una cuenta gratis en [github.com](https://github.com) (si todavía no tenés).
2. Tocá **New repository**:
   - Nombre: `agencia-polosky` (o el que prefieras).
   - Visibilidad: **Private** (privado).
3. Subí toda la carpeta `C:\Anto\Proyectos\coyunda` (incluyendo la carpeta oculta `.github\workflows\publicar-telegram.yml`!).
   - La forma más fácil en Windows sin usar consola es **GitHub Desktop**, o desde la web tocando **Upload files**.
   - Verificá que **no** se suban `salida/` ni `config/telegram.json` (el archivo `.gitignore` ya los excluye).

> **Tip importante si subís por la web de GitHub:** asegurate de que exista exactamente el archivo `.github/workflows/publicar-telegram.yml` en el repositorio.

---

## Paso 4 — Cargar los 2 Secrets en GitHub

1. En tu repositorio, entrá a **Settings → Secrets and variables → Actions**.
2. Tocá **New repository secret** y creá estos dos:
   - Nombre: `TELEGRAM_BOT_TOKEN` → Valor: tu token de `@BotFather`.
   - Nombre: `TELEGRAM_CHAT_ID` → Valor: tu número de Chat ID.

---

## Paso 5 — Probarlo por primera vez

1. Entrá a la pestaña **Actions** de tu repositorio.
2. Seleccioná **Enviar placas a Telegram**.
3. Tocá **Run workflow** → elegí `modo: todas` y `turno: ultimo` → **Run workflow**.
4. En ~1 minuto te llegan a Telegram las **4 imágenes + los 4 textos** listos para copiar y pegar en Facebook.

---

## Horarios automáticos (hora Argentina)

| Horario (ART) | Días | Qué te llega |
|---|---|---|
| **08:30 hs** | Todos los días | Efeméride + Atrasados/Favoritos + Pozos |
| **10:35 hs** (+ reintentos 10:45, 10:55, 11:05) | Lun a Sáb | Resultados **La Previa** |
| **12:25 hs** (+ reintentos 12:35, 12:45, 12:55) | Lun a Sáb | Resultados **La Primera** |
| **15:25 hs** (+ reintentos 15:35, 15:45, 15:55) | Lun a Sáb | Resultados **Matutina** |
| **18:25 hs** (+ reintentos 18:35, 18:45, 18:55) | Lun a Sáb | Resultados **Vespertina** |
| **21:30 hs** (+ reintentos 21:40, 21:50, 22:00) | Lun a Sáb | Resultados **Nocturna** |

> Si al horario inicial faltan algunas quinielas, te envía los resultados que ya están y **vuelve a revisar cada 10 minutos** (hasta 3 reintentos). Solo reenvía la placa cuando aparece algún número nuevo, y si ya estaban todos publicados los reintentos se cortan solos en segundos para no gastar minutos ni repetir mensajes.

## Probar el envío desde tu PC (opcional)

1. Copiá `config/telegram.example.json` como `config/telegram.json` y completá tus datos.
2. Probá sin enviar nada:
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File scripts\enviar-telegram.ps1 -Tipo todas -Simular
   ```
3. Para enviar de verdad:
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File scripts\enviar-telegram.ps1 -Tipo todas
   ```
