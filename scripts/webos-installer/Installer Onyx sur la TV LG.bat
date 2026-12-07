@echo off
rem Lance l'installateur Onyx pour TV LG (installer.ps1, dans le meme dossier).
rem Launches the Onyx installer for LG TVs (installer.ps1, in the same folder).
start "" powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "%~dp0installer.ps1"
