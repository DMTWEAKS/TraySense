@echo off
rem Builds TraySense-Setup.exe (needs ..\TraySense.exe built first with build.bat)
cd /d "%~dp0"
if not exist ..\TraySense.exe (echo Build TraySense.exe first: ..\build.bat & exit /b 1)
windres setup.rc -O coff -o setup.res || exit /b 1
gcc -municode -Os -s -mwindows -Wall setup.c setup.res -o ..\TraySense-Setup.exe -lole32 -luuid -lshell32 -ladvapi32 || exit /b 1
del setup.res
echo Built ..\TraySense-Setup.exe
