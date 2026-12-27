@echo off
setlocal
if "%~1"=="" (
  echo Drag a file onto this shortcut or right-click a file and pick Send to ^> Peel.
  echo.
  "%~dp0peel.exe" --help
  pause
  exit /b 0
)

echo Peel - Convert File
echo ===================
echo File: %~nx1
echo.
set "FMT="
set /p "FMT=Target format (e.g. jpg, png, webp, mp4, h265, mp3, wav, zip): "
if "%FMT%"=="" (
  echo No format entered. Cancelled.
  pause
  exit /b 0
)

echo.
"%~dp0peel.exe" convert %* --to "%FMT%"
echo.
pause
