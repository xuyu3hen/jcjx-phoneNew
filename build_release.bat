@echo off
chcp 65001 >nul
echo ============================================
echo   jcjx-phone 打包脚本 (env_release / arm)
echo ============================================
echo.

REM 进入项目目录
cd /d "%~dp0"

REM 清理旧产物
echo [1/2] 清理旧构建产物...
if exist "build\app\outputs" rmdir /s /q "build\app\outputs"
if exist "build\app\.transforms" rmdir /s /q "build\app\.transforms"

REM 执行打包
echo [2/2] 开始打包 env_release (arm)...
echo.
flutter build apk --target-platform android-arm --flavor env_release -t lib/main_env_release.dart --no-tree-shake-icons

echo.
if %ERRORLEVEL% EQU 0 (
    echo ============================================
    echo   打包成功！
    echo   APK 路径: build\app\outputs\flutter-apk\app-env_release-arm-release.apk
    echo ============================================
) else (
    echo ============================================
    echo   打包失败，错误码: %ERRORLEVEL%
    echo ============================================
)
pause
