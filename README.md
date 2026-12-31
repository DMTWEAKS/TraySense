# TraySense

[![Downloads](https://img.shields.io/github/downloads/DMTWEAKS/traysense/total?label=downloads)](https://github.com/DMTWEAKS/traysense/releases) [![Latest release](https://img.shields.io/github/v/release/DMTWEAKS/traysense)](https://github.com/DMTWEAKS/traysense/releases/latest) [![Follow on X](https://img.shields.io/badge/follow-%40DMQ8__2-black?logo=x)](https://x.com/DMQ8_2)

Small system monitor that sits on the Windows taskbar next to the tray. Shows CPU, RAM, GPU, VRAM and temps.

```
[cpu] 12% 54°   [ram] 61%   [gpu] 4% 44° VRAM 6%   [ssd] 38°
```

The main taskbar application uses Win32; optional AI usage and peripheral battery readings are provided by embedded .NET helpers. The self-contained executable is substantially larger than the original and extracts those helpers to a temporary folder while running. The taskbar redraws when a value changes and pauses polling when the screen is off.

Works on Windows 10 and 11. There's also a Linux version for KDE, GNOME and XFCE, see [linux/](linux/).

Made by [@DMQ8_2](https://x.com/DMQ8_2), follow for updates and new features.

PawnIO gets installed automatically when you turn on CPU temp (needed to read the CPU sensor). Since the driver needs admin, TraySense then copies itself to Program Files and starts from there as admin on login.

Temps are white when normal, orange when elevated and red when extremely high. For CPU and GPU that's 80°C and 90°C, for the SSD 65°C and 75°C.

## Extras

All off by default, turn them on from right click > More readings:

- CPU and GPU power draw (GPU shows watts on NVIDIA and AMD, TDP % on others)
- GPU core clock and VRAM clock
- GPU fan speed (rpm, or % if the card only reports that)
- Laptop battery % and how many watts it's charging or draining
- Storage utilization (how busy your Windows drive is)
- VRAM usage

Other stuff:

- Hover over any group to see a graph of the last few minutes
- Position: next to the tray, after your apps or on the left side, one or two rows
- Works on every monitor (right click > Show on) and on vertical taskbars
- One click internet speed test (right click > Run speed test), the result shows right on the taskbar
- Tells you when there's a new version, you download it yourself
- If a reading ever crashes it, TraySense turns that reading off on the next start instead of crashing again

## Usage

Download the exe from [releases](https://github.com/DMTWEAKS/traysense/releases) and run it. Only get it from there, see SECURITY.md for how to check it's the real one. Right click for settings, left click opens Task Manager.

## Consumo de Claude y ChatGPT

La compilación personalizada con `build.bat msvc` incorpora `AiUsage.exe` y el auxiliar de baterías Bluetooth dentro del ejecutable. TraySense los extrae a una carpeta temporal y los inicia automáticamente cuando son necesarios; no hace falta copiarlos junto al programa. Si el auxiliar de IA no puede ejecutarse, los indicadores muestran `--`.

Requisitos para cada usuario de Windows:

- Windows de 64 bits (x64). No hace falta instalar .NET porque va incluido. El aviso de TraySense que menciona .NET 10 está desactualizado.
- Para Claude, Claude Code: la versión de consola o la extensión de VS Code. La aplicación de escritorio de Claude no sirve.
- Para ChatGPT, Codex: la versión de consola, la extensión de VS Code o la copia que la aplicación de escritorio deje en `%LOCALAPPDATA%\OpenAI\Codex\bin`. Si se instaló con npm, necesita Node.js.
- Haber iniciado sesión en cada uno con el mismo usuario que ejecuta TraySense.
- TraySense **sin** permisos de administrador. Como administrador, la lectura de consumo se desactiva por seguridad, también con el arranque automático como administrador.

Si sigue sin funcionar, ejecuta `diagnostico-ia.cmd` desde la carpeta de TraySense, sin permisos de administrador. Genera `diagnostico-ia-<equipo>.txt`. El informe incluye el nombre de usuario y del equipo, rutas, el `PATH` y los porcentajes de consumo: revísalo antes de compartirlo.

Para generar el ejecutable personalizado completo se necesita el SDK de .NET 10, Windows SDK y las herramientas de C++ de Visual Studio. Ejecuta `build.bat msvc` desde un símbolo del sistema con el entorno de compilación de Visual Studio configurado.

## Uninstall

Untick "Start with Windows" (this also removes the copy in Program Files), exit, delete the exe. If you don't need PawnIO anymore, remove it from Settings > Apps.

## Building

`./build.sh` with MinGW-w64, or `build.bat` on Windows (`build.bat msvc` for Visual Studio).

## License

Copyright (C) 2026 DMTWEAKS

TraySense is licensed under the GNU AGPL-3.0, see LICENSE. You can use it, study it and modify it, but if you share a modified version (including running it as a service), you have to release your full source code under the same license and keep the copyright notice.

Want to use TraySense code in a closed source or commercial app? That needs my written permission and a separate license, contact me first.

The TraySense name and logo aren't covered by the license. If you fork it, give your fork a different name.

Contributions are accepted under the same license. By sending a contribution you also allow DMTWEAKS to license it under other terms, so the project can keep offering separate licenses.

The PawnIO modules in `pawnio/` are LGPL-2.1, see THIRD_PARTY.md.

### Peripheral battery

TraySense can display up to four connected Bluetooth peripherals when Windows exposes a numeric battery percentage. The battery and AI helpers are embedded in the single executable and extracted to a temporary folder while the application runs. The helper refreshes every 30 seconds after a completed scan; slow scans can take longer. Right-click the bar to enable or disable the indicators and inspect device names. The feature does not run while TraySense is elevated. Proprietary 2.4 GHz receiver protocols and Bluetooth GATT fallback are not implemented, so some devices will not appear. Windows may expose an older device-reported value; it does not provide a reliable measurement timestamp in this path.

Discovery and display concepts were informed by [BT-Device-Battery-Info](https://github.com/borferkic/BT-Device-Battery-Info) and [taskbar-battery-widget](https://github.com/Gabrielfch/taskbar-battery-widget), both MIT-licensed. No source code from those projects is bundled.

Build `TraySense++.exe` with `build.bat msvc` using the .NET 10 SDK, Windows SDK, and Visual Studio C++ Build Tools. The build publishes both embedded helpers before compiling the main application.
