@echo off
chcp 65001 >nul
set "TURNO=%~1"
if "%TURNO%"=="" set "TURNO=ultimo"
echo ====================================================
echo   Agencia Polosky - Actualizar Datos y Generar Placas
echo ====================================================
echo   Turno: %TURNO%
echo.
echo [1/3] Descargando resultados, atrasados y pozos reales...
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\actualizar-datos.ps1" -Turno "%TURNO%"
if errorlevel 1 (
  echo.
  echo [AVISO] Hubo un problema actualizando los datos. Se valida el ultimo estado guardado.
)
echo.
echo [2/3] Validando fechas y consistencia de datos...
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\validar-datos.ps1" -Tipo todas
if errorlevel 1 (
  echo.
  echo [ERROR] La validacion detecto datos inconsistentes o desactualizados. No se generaron placas.
  pause
  exit /b 1
)
echo.
echo [3/3] Generando placas PNG y textos para Facebook...
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\generar-placas.ps1" -Tipo todas
echo.
for /f "usebackq delims=" %%F in (`powershell -NoProfile -Command "(Get-Content -Raw '%~dp0data\datos-del-dia.json' | ConvertFrom-Json).fecha"`) do set "OUTDIR=%~dp0salida\%%F"
echo Listo! Placas guardadas en: %OUTDIR%
if exist "%OUTDIR%" start "" "%OUTDIR%"
pause
