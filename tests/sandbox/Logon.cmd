@echo off
rem LogonCommand of the .wsb files: prepares .NET and starts Invoke-InSandbox.ps1. %1 = App or Presets.
rem
rem The Sandbox image keeps the file list of its own .NET 4.8 but uses the files of the PC. With
rem .NET 4.8.1 on the PC the 64-bit clr.dll also needs vcruntime140_1_clr0400.dll, which the image
rem does not have, and powershell.exe ends at once with code -65536. Start-AkariSandbox.ps1 leaves
rem the runtime DLLs of the PC in TestResults\dotnet; the ones missing here are copied first.
rem Everything goes to logon.log, in the results folder or, without it, on the desktop.
setlocal
if /i not "%USERNAME%"=="WDAGUtilityAccount" goto refuse
if not exist "C:\Akari\repo\tests\sandbox\Invoke-InSandbox.ps1" goto refuse

set "SYS=%SystemRoot%\System32"
set "OUT=C:\Akari\resultados"
if not exist "%OUT%\" set "OUT=%USERPROFILE%\Desktop"
set "LOG=%OUT%\logon.log"

echo [%date% %time%] Modo %1 > "%LOG%"
for %%f in (C:\Akari\repo\TestResults\dotnet\*_clr0400.dll) do if not exist "%SYS%\%%~nxf" (
    echo .NET: faltava %%~nxf >> "%LOG%"
    copy /y "%%f" "%SYS%\" >> "%LOG%" 2>&1
)
"%SYS%\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File C:\Akari\repo\tests\sandbox\Invoke-InSandbox.ps1 -Modo %1 >> "%LOG%" 2>&1
set "CODE=%errorlevel%"
echo [%time%] PowerShell saiu com o codigo %CODE% >> "%LOG%"
exit /b %CODE%

:refuse
echo This script only runs inside Windows Sandbox. Use tests\sandbox\Start-AkariSandbox.ps1.
exit /b 1
