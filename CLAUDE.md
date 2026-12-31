# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Qué es

TraySense: monitor del sistema (CPU, RAM, GPU, VRAM, temperaturas…) que se dibuja sobre la barra de tareas de Windows junto a la bandeja. Es un fork personalizado ("TraySense++") del proyecto original de DMTWEAKS, con licencia AGPL-3.0. Hay además un port a Linux (KDE/GNOME/XFCE) en `linux/`.

## Compilar

No hay tests ni linter. La verificación es compilar y ejecutar el `.exe`.

- Original, solo C (MinGW-w64; desde Linux/CI): `./build.sh` → `TraySense.exe`. Es lo que ejecuta GitHub Actions (`.github/workflows/build.yml`).
- Versión personalizada completa en Windows: `build.bat` (gcc) o `build.bat msvc` (desde un prompt con el entorno de Visual Studio) → `TraySense++.exe`. Requiere SDK de .NET 10, Windows SDK y herramientas C++. Primero publica los dos auxiliares .NET y luego compila `traysense.c`.
- Linux: `make -C linux release` (→ `linux/build/TraySense`), `sh linux/install.sh` para instalar el widget.
- Si cambia `#define VERSION` en `traysense.c`, el workflow exige que coincida con el tag `v*`.

## Arquitectura

**Todo el programa de Windows es un único `traysense.c`** (~3800 líneas, Win32 puro, sin CRT pesado; las DLL de sistema se cargan dinámicamente con `sysdll()` y se enlazan pocas librerías). Bloques grandes, en orden aproximado: lectores de sensores (`read_cpu/ram/battery`, PDH para GPU/VRAM, ADL para AMD, NVML para NVIDIA, D3DKMT, disco), temperatura de CPU vía driver PawnIO (`pio_*`), actualizador/speed test (WinHTTP), dibujado (`shape`, `make_icon`, fuentes, DPI), creación de las barras sobre la taskbar vía UI Automation (`bar_create`, `barproc`), menú contextual y persistencia en registro (`REGKEY`, HKCU).

Recursos incrustados (`traysense.rc`, se referencian por id con `FindResourceW`):
- 101/102: módulos PawnIO (`pawnio/IntelMSR.bin`, `AMDFamily17.bin`) para leer la temperatura de CPU. Instalar PawnIO requiere admin, por lo que TraySense se copia a Program Files y arranca como admin.
- 103: `AiUsage.exe`; 104: `PeripheralBattery.exe`. Son los auxiliares .NET (proyectos `ai-usage/` y `peripheral-battery/`, self-contained, single-file) que `helper_extract()` vuelca a una carpeta temporal por proceso al necesitarlos. Los `.exe` de `build-single/` los genera `build.bat`; el `.rc` no compila sin ellos.

Auxiliares .NET (extras de este fork, no están en el original):
- `ai-usage/` (`Program.cs`, `Usage.cs`): consulta el consumo de Claude Code y Codex y escribe un TSV (`ai-usage.tsv`) que `traysense.c` lee periódicamente (`g_ai`). Recibe por argumentos el PID del padre y la ruta del TSV, y termina cuando el padre muere. No escribe credenciales.
- `peripheral-battery/`: lee baterías de periféricos Bluetooth (hasta 4) y las muestra como indicadores/anillos.
- Ambos se desactivan cuando TraySense corre elevado (por seguridad); el consumo de IA debe leerse con el mismo usuario que inicia sesión en Claude/Codex.

Protocolo con los auxiliares: proceso hijo + fichero compartido, sin sockets. Si se cambia el formato del TSV hay que tocar a la vez `Program.cs`/`Usage.cs` y el parser en `traysense.c` (~línea 1960).

Linux: `linux/src/bin/*.c` (programa de sensores, un `.c` por sensor, cabeceras en `linux/include/`) más un widget por escritorio en `linux/src/{kde,gnome,xfce}`; los iconos SVG se generan/seleccionan por estado (heat-0..4, etc.).

## Notas

- `.gitignore` ignora `*.exe`, `*.obj`, `*.res` y `build-single/`: los binarios no se versionan.
- Los textos de interfaz y mensajes de las funciones añadidas por este fork están en español; el resto del código y README original, en inglés.
- `SECURITY.md` explica cómo verificar los binarios oficiales; `THIRD_PARTY.md` recoge las licencias (módulos PawnIO LGPL-2.1).
