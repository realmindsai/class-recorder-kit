@echo off
rem install.bat - double-click to set up OpenCode for the class. It runs install.ps1 next to it.
rem ExecutionPolicy Bypass applies to this one run only; it changes no setting on the computer.

if not exist "%~dp0install.ps1" goto :not_unzipped
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1"
echo.
pause
exit /b 0

:not_unzipped
echo.
echo The kit is still zipped. Right-click the zip file, choose Extract All,
echo then double-click install.bat inside the new folder.
echo.
pause
exit /b 1
