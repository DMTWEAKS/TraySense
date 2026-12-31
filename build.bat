@echo off
setlocal
cd /d "%~dp0"
if not exist build-single mkdir build-single
if errorlevel 1 exit /b 1

dotnet publish ai-usage\AiUsage.csproj -c Release -r win-x64 --self-contained true -o build-single\ai || exit /b 1
dotnet publish peripheral-battery\PeripheralBattery.csproj -c Release -r win-x64 --self-contained true -o build-single\battery || exit /b 1
copy /y build-single\ai\AiUsage.exe build-single\AiUsage.exe >nul || exit /b 1
copy /y build-single\battery\PeripheralBattery.exe build-single\PeripheralBattery.exe >nul || exit /b 1

if /I "%1"=="msvc" goto msvc
windres traysense.rc -O coff -o build-single\traysense.res || exit /b 1
gcc -Os -s -mwindows -Wall -ffunction-sections -Wl,--gc-sections traysense.c build-single\traysense.res -o TraySense++.exe -lole32 -loleaut32 || exit /b 1
goto done
:msvc
rc /nologo /fo build-single\traysense.res traysense.rc || exit /b 1
cl /nologo /O1 /W3 traysense.c build-single\traysense.res /Fo:build-single\traysense.obj /Fe:TraySense++.exe /link /SUBSYSTEM:WINDOWS user32.lib gdi32.lib shell32.lib advapi32.lib ole32.lib oleaut32.lib || exit /b 1
:done
echo Built TraySense++.exe with both helpers embedded.
