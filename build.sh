#!/bin/sh
set -eu
CC=${CC:-x86_64-w64-mingw32-gcc}
WINDRES=${WINDRES:-x86_64-w64-mingw32-windres}
command -v "$CC" >/dev/null 2>&1 || { CC=gcc; WINDRES=windres; }
command -v dotnet >/dev/null 2>&1 || { echo "The .NET 10 SDK is required" >&2; exit 1; }
mkdir -p build-single
dotnet publish ai-usage/AiUsage.csproj -c Release -r win-x64 --self-contained true -p:EnableWindowsTargeting=true -o build-single/ai
dotnet publish peripheral-battery/PeripheralBattery.csproj -c Release -r win-x64 --self-contained true -p:EnableWindowsTargeting=true -o build-single/battery
cp build-single/ai/AiUsage.exe build-single/AiUsage.exe
cp build-single/battery/PeripheralBattery.exe build-single/PeripheralBattery.exe
"$WINDRES" traysense.rc -O coff -o build-single/traysense.res
"$CC" -Os -s -mwindows -Wall -ffunction-sections -Wl,--gc-sections \
    traysense.c build-single/traysense.res -o TraySense++.exe -lole32 -loleaut32
ls -l TraySense++.exe
