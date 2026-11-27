@echo off
chcp 65001 >nul
rem 双击即可构建；绕过 PowerShell 执行策略限制
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0build.ps1"
echo.
pause
