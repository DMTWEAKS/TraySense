<# :
@echo off
rem Diagnostico del consumo de Claude y ChatGPT en TraySense.
rem Copiar junto a TraySense+.exe y ejecutar con doble clic (SIN "ejecutar como administrador").
setlocal
set "DIAG_SELF=%~f0"
powershell -NoProfile -ExecutionPolicy Bypass -Command "Invoke-Expression ([IO.File]::ReadAllText($env:DIAG_SELF))"
echo.
pause
exit /b
#>

$ErrorActionPreference = 'Continue'
$dir = Split-Path $env:DIAG_SELF
$script:lines = New-Object System.Collections.Generic.List[string]

# Quita correos e identificadores antes de guardar nada.
function Add-Line($text) {
    foreach ($l in ("$text" -split "`r?`n")) {
        $l = $l -replace '[\w.+-]+@[\w-]+(\.[\w-]+)+', '<correo>'
        $l = $l -replace '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}', '<id>'
        $l = $l -replace 'sk-[\w-]{10,}', '<clave>'
        $script:lines.Add($l)
        Write-Host $l
    }
}
function Add-Title($t) { Add-Line ''; Add-Line "=== $t ===" }

# Ejecuta un programa con limite de tiempo. Sirve para .exe y .cmd.
function Invoke-Limited($file, $arguments, $seconds = 30, $workdir = $env:USERPROFILE) {
    $si = New-Object System.Diagnostics.ProcessStartInfo
    if ($file -match '\.(cmd|bat)$') {
        $si.FileName = $env:ComSpec
        $si.Arguments = '/d /s /c ""' + $file + '" ' + $arguments + '"'
    } else { $si.FileName = $file; $si.Arguments = $arguments }
    $si.UseShellExecute = $false; $si.CreateNoWindow = $true
    $si.RedirectStandardInput = $true; $si.RedirectStandardOutput = $true; $si.RedirectStandardError = $true
    $si.StandardOutputEncoding = [Text.Encoding]::UTF8
    $si.WorkingDirectory = $workdir
    try { $p = [Diagnostics.Process]::Start($si) }
    catch { return @{ Code = 'no arranca'; Out = ''; Err = $_.Exception.Message } }
    $p.StandardInput.Close()
    $o = $p.StandardOutput.ReadToEndAsync(); $e = $p.StandardError.ReadToEndAsync()
    if (-not $p.WaitForExit($seconds * 1000)) {
        & "$env:SystemRoot\System32\taskkill.exe" /T /F /PID $p.Id | Out-Null
        $code = "sin respuesta en $seconds s"
    } else { $code = $p.ExitCode }
    $out = ''; $err = ''
    if ($o.Wait(3000)) { $out = $o.Result }
    if ($e.Wait(3000)) { $err = $e.Result }
    return @{ Code = $code; Out = $out.Trim(); Err = $err.Trim() }
}
function Add-Result($r) {
    Add-Line "codigo de salida: $($r.Code)"
    if ($r.Out) { Add-Line $r.Out }
    if ($r.Err) { Add-Line "stderr: $($r.Err)" }
}

Add-Title 'SISTEMA'
$os = Get-CimInstance Win32_OperatingSystem
Add-Line "$($os.Caption) $($os.Version) $($os.OSArchitecture) / CPU $env:PROCESSOR_ARCHITECTURE"
Add-Line "Fecha: $(Get-Date -Format s)  Zona: $([TimeZoneInfo]::Local.Id)"
Add-Line "Usuario: $env:USERNAME   Perfil: $env:USERPROFILE"
$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole('Administrators')
Add-Line "Este diagnostico se ejecuta como administrador: $admin"

Add-Title 'TRAYSENSE'
$procs = @(Get-CimInstance Win32_Process | Where-Object { $_.Name -like 'TraySense*' -or $_.Name -eq 'AiUsage.exe' })
if (-not $procs) { Add-Line 'No hay procesos TraySense ni AiUsage en marcha.' }
foreach ($p in $procs) { Add-Line "En marcha: $($p.Name) (PID $($p.ProcessId)) ruta: $(if ($p.ExecutablePath) { $p.ExecutablePath } else { 'no visible (posible proceso elevado)' })" }
$appDir = $dir
$running = $procs | Where-Object { $_.Name -like 'TraySense*' -and $_.ExecutablePath } | Select-Object -First 1
if ($running) { $appDir = Split-Path $running.ExecutablePath }
foreach ($d in @($dir, $appDir) | Select-Object -Unique) {
    Add-Line "Carpeta: $d"
    Get-ChildItem -LiteralPath $d -Filter *.exe -ErrorAction SilentlyContinue | ForEach-Object {
        $blocked = [bool](Get-Item -LiteralPath $_.FullName -Stream Zone.Identifier -ErrorAction SilentlyContinue)
        Add-Line "  $($_.Name)  $($_.Length) bytes  $($_.LastWriteTime.ToString('s'))  marcado como descargado: $blocked"
    }
}
$reg = Get-ItemProperty 'HKCU:\Software\TraySense' -ErrorAction SilentlyContinue
Add-Line "Arranque como tarea de administrador (registro Task): $($reg.Task)"
$task = Invoke-Limited "$env:SystemRoot\System32\schtasks.exe" '/Query /TN TraySense /XML'
Add-Line "Tarea programada TraySense: $(if ($task.Code -eq 0) { 'existe' } else { 'no encontrada o sin acceso' })"
if ($task.Out -match '<RunLevel>(\w+)</RunLevel>') { Add-Line "  RunLevel: $($Matches[1])" }
$run = (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -ErrorAction SilentlyContinue).TraySense
Add-Line "Arranque normal (clave Run): $run"

Add-Title '.NET'
$dotnet = Join-Path $env:ProgramFiles 'dotnet\dotnet.exe'
if (Test-Path $dotnet) { Add-Result (Invoke-Limited $dotnet '--list-runtimes') }
else { Add-Line "NO existe $dotnet (no hace falta si AiUsage.exe lleva .NET incluido, unos 35 MB o mas)" }
Add-Line "DOTNET_ROOT: $env:DOTNET_ROOT"

Add-Title 'PATH DEL USUARIO Y DE LA MAQUINA'
foreach ($scope in 'User', 'Machine') {
    Add-Line "[$scope]"
    "$([Environment]::GetEnvironmentVariable('PATH', $scope))" -split ';' | Where-Object { $_ } | ForEach-Object { Add-Line "  $_" }
}

# Misma busqueda que AiUsage.exe: PATH, tres carpetas del usuario y extensiones de VS Code.
$vscode = foreach ($e in @(@('anthropic.claude-code-*', 'resources\native-binary'), @('openai.chatgpt-*', 'bin\windows-x86_64'))) {
    Get-ChildItem "$env:USERPROFILE\.vscode\extensions" -Directory -Filter $e[0] -ErrorAction SilentlyContinue |
        Sort-Object CreationTimeUtc -Descending | ForEach-Object { Join-Path $_.FullName $e[1] }
}
$desktop = Get-ChildItem "$env:LOCALAPPDATA\OpenAI\Codex\bin" -Directory -ErrorAction SilentlyContinue |
    Sort-Object CreationTimeUtc -Descending | ForEach-Object FullName
$searched = @($env:PATH -split ';') + @("$env:USERPROFILE\.local\bin", "$env:APPDATA\npm", "$env:LOCALAPPDATA\Microsoft\WinGet\Links") + @($desktop) + @($vscode) |
    Where-Object { $_ -match '^([A-Za-z]:\\|\\\\)' }
$found = @{}
foreach ($tool in 'claude', 'codex') {
    Add-Title $tool.ToUpper()
    foreach ($d in $searched) {
        foreach ($n in "$tool.exe", "$tool.cmd") {
            $f = Join-Path $d $n
            if (-not $found[$tool] -and (Test-Path -LiteralPath $f)) { $found[$tool] = $f }
        }
    }
    if ($found[$tool]) {
        Add-Line "TraySense usaria: $($found[$tool])"
        Add-Line '-- version'
        Add-Result (Invoke-Limited $found[$tool] '--version')
    } else { Add-Line 'TraySense NO lo encuentra.' }
}

Add-Title 'OTRAS INSTALACIONES (puede tardar)'
$roots = "$env:USERPROFILE\.vscode\extensions\anthropic.*", "$env:USERPROFILE\.vscode\extensions\openai.*",
    "$env:USERPROFILE\.cursor\extensions\anthropic.*", "$env:USERPROFILE\.cursor\extensions\openai.*",
    "$env:APPDATA\Claude\claude-code", "$env:LOCALAPPDATA\Programs", "$env:LOCALAPPDATA\OpenAI",
    "$env:LOCALAPPDATA\Microsoft\WinGet\Packages", "$env:LOCALAPPDATA\Microsoft\WindowsApps",
    "$env:LOCALAPPDATA\pnpm", "$env:LOCALAPPDATA\Volta\bin", "$env:USERPROFILE\scoop\shims",
    "$env:USERPROFILE\.bun\bin", "$env:USERPROFILE\.codex", "$env:ProgramFiles\nodejs", "$env:ProgramData\npm"
foreach ($root in $roots) {
    Get-Item -Path $root -ErrorAction SilentlyContinue | ForEach-Object {
        Get-ChildItem -LiteralPath $_.FullName -Recurse -Depth 6 -File -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -match '^(claude|codex)\.(exe|cmd)$' } |
            ForEach-Object { Add-Line $_.FullName }
    }
}
Get-AppxPackage -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'Claude|Codex|OpenAI' } |
    ForEach-Object { Add-Line "App de la Store: $($_.Name) $($_.Version)" }

Add-Title 'SESIONES'
if ($found.claude) {
    $r = Invoke-Limited $found.claude 'auth status'
    # Solo se guardan estos campos: el resto identifica la cuenta.
    try { $j = $r.Out | ConvertFrom-Json; Add-Line "claude: loggedIn=$($j.loggedIn) authMethod=$($j.authMethod) plan=$($j.subscriptionType)" }
    catch { Add-Line "claude auth status: respuesta no interpretable (codigo $($r.Code))" }
}
if ($found.codex) { Add-Line '-- codex login status'; Add-Result (Invoke-Limited $found.codex 'login status') }

if ($found.claude) {
    Add-Title 'CONSULTA /usage DE CLAUDE (la misma que hace TraySense)'
    $r = Invoke-Limited $found.claude '-p /usage --output-format json --no-session-persistence --strict-mcp-config --settings "{\"disableAllHooks\":true}"' 60
    try {
        $j = $r.Out | ConvertFrom-Json
        Add-Line "codigo de salida: $($r.Code)  local_command: $($j.local_command)  is_error: $($j.is_error)"
        Add-Line (@("$($j.result)" -split "`r?`n" | Where-Object { $_ -match '^Current |error|login|log in' }) -join "`r`n")
        if ($r.Err) { Add-Line "stderr: $($r.Err)" }
    } catch { Add-Result $r }
}

Add-Title 'ULTIMO FICHERO DE TRAYSENSE'
$tsv = "$env:LOCALAPPDATA\TraySense\ai-usage.tsv"
if (Test-Path $tsv) { Add-Line "Modificado: $((Get-Item $tsv).LastWriteTime.ToString('s'))"; Add-Line (Get-Content $tsv -Raw -Encoding UTF8) }
else { Add-Line 'No existe: AiUsage.exe nunca ha llegado a escribir datos para este usuario.' }

Add-Title 'PRUEBA DIRECTA DE AiUsage.exe'
$ai = Join-Path $appDir 'AiUsage.exe'
if (-not (Test-Path -LiteralPath $ai)) { $ai = Join-Path $dir 'AiUsage.exe' }
if (-not (Test-Path -LiteralPath $ai)) { Add-Line "FALTA AiUsage.exe en $appDir (debe estar junto a TraySense+.exe)" }
else {
    Add-Line "Probando: $ai"
    $test = Join-Path $env:TEMP "aiusage-diag-$PID.tsv"
    $si = New-Object System.Diagnostics.ProcessStartInfo
    $si.FileName = $ai; $si.Arguments = "$PID `"$test`""
    $si.UseShellExecute = $false; $si.CreateNoWindow = $true; $si.RedirectStandardError = $true
    try {
        $p = [Diagnostics.Process]::Start($si)
        $err = $p.StandardError.ReadToEndAsync()
        for ($i = 0; $i -lt 100 -and -not (Test-Path $test) -and -not $p.HasExited; $i++) { Start-Sleep 1 }
        if (Test-Path $test) { Add-Line 'Resultado:'; Add-Line (Get-Content $test -Raw -Encoding UTF8) }
        elseif ($p.HasExited) { Add-Line "Se cerro sin escribir datos. Codigo: $($p.ExitCode)" }
        else { Add-Line 'No escribio datos en 100 s.' }
        if (-not $p.HasExited) { $p.Kill() }
        if ($err.Wait(3000) -and $err.Result) { Add-Line "stderr: $($err.Result)" }
    } catch { Add-Line "No arranca: $($_.Exception.Message)" }
    Remove-Item $test, "$test.tmp" -ErrorAction SilentlyContinue
}

Add-Title 'ERRORES DE WINDOWS RELACIONADOS (7 dias)'
Get-WinEvent -FilterHashtable @{ LogName = 'Application'; Level = 1, 2; StartTime = (Get-Date).AddDays(-7) } -ErrorAction SilentlyContinue |
    Where-Object { $_.Message -match 'AiUsage|TraySense' } | Select-Object -First 5 |
    ForEach-Object { Add-Line "$($_.TimeCreated.ToString('s')) $($_.ProviderName)"; Add-Line (($_.Message -split "`r?`n" | Select-Object -First 12) -join "`r`n") }

$name = "diagnostico-ia-$env:COMPUTERNAME.txt"
$report = Join-Path $dir $name
try { [IO.File]::WriteAllLines($report, $script:lines, (New-Object Text.UTF8Encoding $true)) }
catch {
    $report = Join-Path ([Environment]::GetFolderPath('Desktop')) $name
    [IO.File]::WriteAllLines($report, $script:lines, (New-Object Text.UTF8Encoding $true))
}
Write-Host ''
Write-Host "Informe guardado en: $report"
