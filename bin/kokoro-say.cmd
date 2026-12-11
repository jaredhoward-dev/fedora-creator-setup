@echo off
rem kokoro-say: runs kokoro_say.py with the Kokoro venv that setup.ps1 made.
if defined KOKORO_HOME (set "KHOME=%KOKORO_HOME%") else (set "KHOME=%LOCALAPPDATA%\creator-setup\kokoro")
"%KHOME%\venv\Scripts\python.exe" -I "%~dp0kokoro_say.py" %*
