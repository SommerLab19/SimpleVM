@echo off
rem Startet die Simple-VM-Oberflaeche ohne Konsolenfenster (Doppelklick genuegt).
rem PSModulePath leeren, damit Windows PowerShell 5.1 immer seine eigenen Module findet.
set "PSModulePath="
start "" powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "%~dp0SimpleVM-Gui.ps1"
