@echo off
chcp 65001 >nul
setlocal

cd /d "%~dp0"

echo.
echo ========================================
echo   APK 一键构建与部署
echo ========================================
echo.

powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0build_and_deploy.ps1" %*

if errorlevel 1 (
    echo.
    echo 构建或部署失败，请查看上方错误信息。
    pause
    exit /b 1
)

echo.
pause
