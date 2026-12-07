# Proposed changes / Cambios propuestos

## English

### AI usage indicators

- Displays Claude and ChatGPT session and weekly usage, where the local tools report it, with icons, colors, reset information and individual menu controls.
- The embedded `AiUsage` helper uses the existing local Claude Code and Codex sessions. It can also read the local Claude status file; credentials are not included in the repository. Availability depends on installed tools and authenticated sessions.
- Adds `diagnostico-ia.cmd` for troubleshooting.

### Bluetooth peripheral batteries

- Shows up to four connected Bluetooth peripherals when Windows reports a numeric battery level. Individual devices can be shown or hidden, and the preference is retained by device identifier.
- Places the indicators after ChatGPT. A circular gauge surrounds each number and changes with the remaining charge; the number and gauge use red at 15% or lower, orange from 16% to 30%, and the normal foreground color above 30%.
- Proprietary 2.4 GHz receiver protocols and a GATT fallback are not implemented. Some peripherals may not appear, and Windows can report an older value. The detection and presentation references are linked in the README.

- The taskbar menu can enable or disable the circular gauge independently; when disabled, the percentage remains visible. The preference persists across restarts.

### Single executable and build

- Builds `TraySense++.exe` with both self-contained helpers embedded. At runtime, they are extracted to a temporary directory, run as separate processes and are removed on normal exit.
- Updates the Windows and Linux build scripts and GitHub Actions to build the helpers from source with the .NET 10 SDK. No compiled executables are committed. The pre-existing PawnIO modules remain unchanged.
- AI and battery helpers do not run while TraySense is elevated; direct CPU temperature through PawnIO can require administrator rights.

### Validation and limitations

- The previous single-file version was compiled and tested on Windows from an isolated directory; both helpers started and battery readings were received from MX Master 3 and MX Keys Mini. The circular gauge version was compiled and started, and both readings were received; its visual appearance has not yet been verified.
- GitHub Actions passed for the preceding revision. The current revision's checks should be reviewed in the pull request. Other peripherals and operating systems have not been tested.
- Existing CPU sensor limitations are unchanged. GitHub CI uses Node 24 to run actions that still target Node 20 and reports a deprecation warning.

## Español

### Indicadores de uso de IA

- Muestra el consumo de sesión y semanal de Claude y ChatGPT cuando las herramientas locales lo facilitan, con iconos, colores, información de reinicio y controles individuales en el menú.
- El componente integrado `AiUsage` utiliza las sesiones locales existentes de Claude Code y Codex. También puede leer el archivo local de estado de Claude; no se incluyen credenciales en el repositorio. La disponibilidad depende de las herramientas instaladas y sus sesiones.
- Añade `diagnostico-ia.cmd` para investigar incidencias.

### Baterías de periféricos Bluetooth

- Muestra hasta cuatro periféricos Bluetooth conectados cuando Windows facilita un porcentaje numérico. Cada dispositivo puede mostrarse u ocultarse por separado y la preferencia se conserva mediante un identificador.
- Coloca los indicadores después de ChatGPT. Un gráfico circular rodea cada número y cambia con la carga restante; el número y el anillo son rojos con 15 % o menos, naranjas del 16 % al 30 % y del color normal por encima del 30 %.
- No se incluyen protocolos propietarios de receptores de 2,4 GHz ni una alternativa GATT. Algunos periféricos pueden no aparecer y Windows puede proporcionar un valor anterior. Las referencias de detección y presentación se enlazan en el README.

- El menú de la barra permite activar o desactivar el anillo de forma independiente; al desactivarlo, el porcentaje sigue visible. La preferencia se conserva entre reinicios.

### Ejecutable único y compilación

- Compila `TraySense++.exe` con ambos componentes autónomos integrados. Al ejecutarse, se extraen a una carpeta temporal, funcionan como procesos separados y se eliminan durante el cierre normal.
- Actualiza los scripts de Windows y Linux y GitHub Actions para compilar los componentes desde su código con el SDK de .NET 10. No se incluyen ejecutables compilados en el repositorio. Los módulos PawnIO preexistentes no se modifican.
- Los componentes de IA y batería no funcionan cuando TraySense se ejecuta como administrador; la lectura directa de temperatura de CPU mediante PawnIO puede requerir elevación.

### Validación y limitaciones

- La versión anterior de archivo único se compiló y probó en Windows desde una carpeta aislada: arrancaron ambos componentes y se recibieron lecturas de MX Master 3 y MX Keys Mini. La versión con anillos se compiló y arrancó y recibió ambas lecturas; aún no se ha verificado su aspecto visual.
- GitHub Actions pasó para la revisión anterior. Deben revisarse las comprobaciones de la revisión actual en la pull request. No se han probado otros periféricos ni sistemas operativos.
- Se mantienen las limitaciones existentes de los sensores de CPU. GitHub CI ejecuta con Node 24 acciones que aún tienen como destino Node 20 y muestra una advertencia de obsolescencia.