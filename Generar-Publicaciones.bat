@echo off
chcp 65001 >nul
set "TURNO=%~1"
if "%TURNO%"=="" set "TURNO=ultimo"
echo ====================================================
echo   Agencia Polosky - Actualizar Datos y Generar Placas
echo ====================================================
echo   Turno: %TURNO%
echo.
echo [1/2] Descargando resultados, atrasados y pozos reales...
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\actualizar-datos.ps1" -Turno "%TURNO%"
if errorlevel 1 (
  echo.
  echo [AVISO] Hubo un problema actualizando los datos. Se intenta generar igual con el ultimo estado.
)
echo.
echo [2/2] Generando placas PNG y textos para Facebook...
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\generar-placas.ps1" -Tipo todas
echo.
for /f "usebackq delims=" %%F in (`powershell -NoProfile -Command "(Get-Content -Raw '%~dp0data\datos-del-dia.json' | ConvertFrom-Json).fecha"`) do set "OUTDIR=%~dp0salida\%%F"
echo Listo! Placas guardadas en: %OUTDIR%
if exist "%OUTDIR%" start "" "%OUTDIR%"
pause
