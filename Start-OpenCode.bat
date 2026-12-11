@echo off
rem Start-OpenCode.bat - double-click to open OpenCode in the folder this file is in.
rem Put a copy in every folder you want OpenCode to work on.
rem OpenCode can read and change every file in that folder, so never put it in C:\Windows.

cd /d "%~dp0"

where opencode >nul 2>nul
if errorlevel 1 goto :no_opencode

if not defined OPENROUTER_API_KEY goto :no_key

echo Starting OpenCode in %CD%
call opencode
exit /b 0

:no_opencode
echo.
echo OpenCode is not installed, or Windows cannot find it.
echo Open PowerShell: press the Windows key, type PowerShell, click Windows PowerShell.
echo Then run:
echo     npm install -g opencode-ai@1.18.31
echo Then close this window and double-click Start-OpenCode.bat again.
echo.
pause
exit /b 1

:no_key
echo.
echo Your AI key is not set. Dennis sends you your key in a private Discord message.
echo Open PowerShell: press the Windows key, type PowerShell, click Windows PowerShell.
echo Then run this, with your key between the quotes:
echo     setx OPENROUTER_API_KEY "paste-your-key-here"
echo Then close this window and double-click Start-OpenCode.bat again.
echo.
pause
exit /b 1
