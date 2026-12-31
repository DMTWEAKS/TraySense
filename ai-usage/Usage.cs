using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace UsageWidget;

/// <summary>Una ventana de límite. Las fechas son segundos Unix.</summary>
public sealed record UsageWindow(string Label, double UsedPercent, long ResetsAt, long CapturedAt);

public static class Usage
{
    public static string ClaudeFile => Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".claude", "widget-usage.json");

    // ---- Claude: archivo que escribe la barra de estado. No se tocan credenciales. ----

    public static List<UsageWindow> ParseClaude(string json)
    {
        using var doc = JsonDocument.Parse(json);
        var result = new List<UsageWindow>();
        foreach (var (key, label) in new[] { ("five_hour", "Session"), ("seven_day", "Weekly") })
        {
            if (doc.RootElement.TryGetProperty(key, out var w)
                && Number(w, "used_percentage") is { } used
                && Number(w, "resets_at") is { } reset
                && Number(w, "captured_at") is { } captured)
                result.Add(new UsageWindow(label, used, (long)reset, (long)captured));
        }
        return result;
    }

    // ---- Claude: además, `claude -p /usage`. Claude Code gestiona su propia sesión. ----

    private static readonly Regex UsageLine = new(
        @"^Current (?<window>session|week \(all models\)): (?<used>\d+(\.\d+)?)% used(?:[^\r\n]*?\bresets (?:(?<date>[A-Z][a-z]{2} \d{1,2})(?:,| at) )?(?<time>\d{1,2}(:\d{2})?[ap]m) \((?<zone>[^)]+)\)|[^\r\n]*$)",
        RegexOptions.Multiline);

    /// <summary>Lee el texto de `/usage`. Una línea que no se entiende se ignora.</summary>
    public static List<UsageWindow> ParseClaudeUsage(string text, long now)
    {
        var result = new List<UsageWindow>();
        foreach (Match match in UsageLine.Matches(text))
        {
            var label = match.Groups["window"].Value == "session" ? "Session" : "Weekly";
            var used = double.Parse(match.Groups["used"].Value, CultureInfo.InvariantCulture);
            // Sin ventana en curso (no hay sesión activa), `/usage` no da hora de reinicio: ResetsAt = 0.
            if (!match.Groups["time"].Success)
            {
                result.Add(new UsageWindow(label, used, 0, now));
                continue;
            }
            if (!TimeZoneInfo.TryFindSystemTimeZoneById(match.Groups["zone"].Value, out var zone)
                || !DateTime.TryParseExact(match.Groups["time"].Value, ["h:mmtt", "htt"],
                    CultureInfo.InvariantCulture, DateTimeStyles.None, out var time))
                continue;
            var local = TimeZoneInfo.ConvertTime(DateTimeOffset.FromUnixTimeSeconds(now), zone).DateTime;
            var date = local.Date;
            var dated = match.Groups["date"].Success;
            if (dated && !DateTime.TryParseExact($"{match.Groups["date"].Value} {local.Year}", "MMM d yyyy",
                    CultureInfo.InvariantCulture, DateTimeStyles.None, out date))
                continue;
            var reset = date + time.TimeOfDay;
            // El texto no trae año y, a veces, tampoco día: se toma la siguiente fecha posible.
            if (!dated && reset < local) reset = reset.AddDays(1);
            else if (dated && reset < local.AddDays(-1)) reset = reset.AddYears(1);
            result.Add(new UsageWindow(label, used,
                new DateTimeOffset(reset, zone.GetUtcOffset(reset)).ToUnixTimeSeconds(), now));
        }
        return result;
    }

    /// <summary>
    /// Combina las dos fuentes. En la misma ventana gana el mayor consumo (una sesión inactiva
    /// comunica datos antiguos); si son ventanas distintas, la que se reinicia más tarde.
    /// </summary>
    public static List<UsageWindow> Merge(IEnumerable<UsageWindow> file, IEnumerable<UsageWindow> command) =>
        file.Concat(command)
            .GroupBy(w => w.Label)
            .Select(group =>
            {
                // "Sin ventana en curso" sustituye a las ventanas que ya habían terminado al leerlo.
                var idle = group.FirstOrDefault(w => w.ResetsAt == 0);
                var windows = group.Where(w => w.ResetsAt != 0 && (idle is null || w.ResetsAt > idle.CapturedAt)).ToList();
                if (windows.Count == 0) return idle!;
                var latest = windows.Max(w => w.ResetsAt);
                // `/usage` redondea la hora de reinicio al minuto.
                return windows.Where(w => latest - w.ResetsAt <= 120)
                    .OrderByDescending(w => w.UsedPercent).ThenByDescending(w => w.CapturedAt).First();
            })
            .OrderBy(w => w.Label == "Session" ? 0 : 1)
            .ToList();

    /// <summary>
    /// Devuelve null si la respuesta no viene del comando local: el texto puede haber llegado al
    /// modelo, gastando cuota, y no se debe repetir la consulta.
    /// </summary>
    public static async Task<List<UsageWindow>?> ReadClaudeUsageAsync(CancellationToken cancel)
    {
        var exe = FindOnPath("claude.exe", "claude.cmd")
                  ?? throw new InvalidOperationException("No se encuentra Claude Code en el PATH.");
        var start = new ProcessStartInfo(exe)
        {
            // Sin hooks, servidores MCP ni historial de sesión: solo se quiere el texto de consumo.
            ArgumentList =
            {
                "-p", "/usage", "--output-format", "json", "--no-session-persistence",
                "--strict-mcp-config", "--settings", """{"disableAllHooks":true}""",
            },
            UseShellExecute = false,
            CreateNoWindow = true,
            RedirectStandardInput = true,
            RedirectStandardOutput = true,
            StandardOutputEncoding = System.Text.Encoding.UTF8,
            WorkingDirectory = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile),
        };
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(cancel);
        timeout.CancelAfter(TimeSpan.FromSeconds(60));
        using var process = Process.Start(start) ?? throw new InvalidOperationException("No se pudo iniciar Claude Code.");
        try
        {
            process.StandardInput.Close();
            using var doc = JsonDocument.Parse(await process.StandardOutput.ReadToEndAsync(timeout.Token));
            var root = doc.RootElement;
            if (root.ValueKind != JsonValueKind.Object || Text(root, "local_command") != "usage")
                return null;
            var windows = ParseClaudeUsage(Text(root, "result") ?? "", DateTimeOffset.UtcNow.ToUnixTimeSeconds());
            return windows.Count > 0
                ? windows
                : throw new InvalidOperationException("No se entiende la respuesta de `/usage`.");
        }
        finally
        {
            try { process.Kill(entireProcessTree: true); }
            catch (InvalidOperationException) { /* ya había terminado */ }
        }
    }

    private static string? Text(JsonElement element, string name) =>
        element.TryGetProperty(name, out var value) && value.ValueKind == JsonValueKind.String
            ? value.GetString()
            : null;

    // ---- ChatGPT: `codex app-server`. Codex gestiona su propia sesión. ----

    /// <summary>La ventana se identifica por su duración, no por ser primary o secondary.</summary>
    public static List<UsageWindow> ParseCodex(JsonElement result, long now)
    {
        var windows = new List<(double Minutes, UsageWindow Window)>();
        if (result.TryGetProperty("rateLimits", out var limits) && limits.ValueKind == JsonValueKind.Object)
        {
            foreach (var key in new[] { "primary", "secondary" })
            {
                if (limits.TryGetProperty(key, out var w)
                    && Number(w, "usedPercent") is { } used
                    && Number(w, "windowDurationMins") is { } minutes
                    && Number(w, "resetsAt") is { } reset)
                {
                    var label = minutes <= 1440 ? "Session" : minutes == 10080 ? "Weekly" : $"{minutes / 1440:0} d";
                    windows.Add((minutes, new UsageWindow(label, used, (long)reset, now)));
                }
            }
        }
        return windows.OrderBy(w => w.Minutes).Select(w => w.Window).ToList();
    }

    public static async Task<List<UsageWindow>> ReadCodexAsync(CancellationToken cancel)
    {
        var exe = FindOnPath("codex.exe", "codex.cmd")
                  ?? throw new InvalidOperationException("No se encuentra Codex en el PATH.");
        var start = new ProcessStartInfo(exe, "app-server")
        {
            UseShellExecute = false,
            CreateNoWindow = true,
            RedirectStandardInput = true,
            RedirectStandardOutput = true,
            WorkingDirectory = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile),
        };
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(cancel);
        timeout.CancelAfter(TimeSpan.FromSeconds(30));
        using var process = Process.Start(start) ?? throw new InvalidOperationException("No se pudo iniciar Codex.");
        try
        {
            await Send(process, """{"id":1,"method":"initialize","params":{"clientInfo":{"name":"usage-widget","version":"0.1"}}}""");
            await Reply(process, 1, timeout.Token);
            await Send(process, """{"method":"initialized"}""");
            await Send(process, """{"id":2,"method":"account/rateLimits/read"}""");
            // La respuesta trae también el identificador de la cuenta: solo se extraen los límites.
            return ParseCodex(await Reply(process, 2, timeout.Token), DateTimeOffset.UtcNow.ToUnixTimeSeconds());
        }
        finally
        {
            try { process.Kill(entireProcessTree: true); }
            catch (InvalidOperationException) { /* ya había terminado */ }
        }
    }

    private static async Task Send(Process process, string message)
    {
        await process.StandardInput.WriteLineAsync(message);
        await process.StandardInput.FlushAsync();
    }

    private static async Task<JsonElement> Reply(Process process, int id, CancellationToken cancel)
    {
        while (await process.StandardOutput.ReadLineAsync(cancel) is { } line)
        {
            JsonDocument doc;
            try { doc = JsonDocument.Parse(line); }
            catch (JsonException) { continue; }
            using (doc)
            {
                var root = doc.RootElement;
                if (root.ValueKind != JsonValueKind.Object || Number(root, "id") != id) continue;
                if (root.TryGetProperty("result", out var result)) return result.Clone();
                throw new InvalidOperationException("Codex devolvió un error. Comprueba `codex login status`.");
            }
        }
        throw new InvalidOperationException("Codex se cerró sin responder.");
    }

    /// <summary>
    /// Busca en el PATH y, si no está, en las carpetas de instalación habituales del usuario que
    /// ejecuta el programa. Solo rutas absolutas, nunca la carpeta actual.
    /// </summary>
    private static string? FindOnPath(params string[] names) =>
        (Environment.GetEnvironmentVariable("PATH") ?? "")
        .Split(';', StringSplitOptions.RemoveEmptyEntries)
        .Concat(
        [
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".local", "bin"),
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "npm"),
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Microsoft", "WinGet", "Links"),
        ])
        .Where(Path.IsPathFullyQualified)
        .Concat(CodexDesktopFolders())
        .Concat(VsCodeFolders("anthropic.claude-code-*", "resources", "native-binary"))
        .Concat(VsCodeFolders("openai.chatgpt-*", "bin", "windows-x86_64"))
        .SelectMany(dir => names.Select(name => Path.Combine(dir, name)))
        .FirstOrDefault(File.Exists);

    /// <summary>
    /// Copia de codex.exe que deja la app de escritorio. La app de escritorio de Claude no sirve:
    /// su claude.exe es la aplicación de ventana, no Claude Code.
    /// </summary>
    private static IEnumerable<string> CodexDesktopFolders()
    {
        var root = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "OpenAI", "Codex", "bin");
        return Directory.Exists(root)
            ? new DirectoryInfo(root).GetDirectories().OrderByDescending(d => d.CreationTimeUtc).Select(d => d.FullName)
            : [];
    }

    /// <summary>Binarios que traen las extensiones de VS Code; primero la instalada más recientemente.</summary>
    private static IEnumerable<string> VsCodeFolders(string extension, params string[] sub)
    {
        var root = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".vscode", "extensions");
        return Directory.Exists(root)
            ? new DirectoryInfo(root).GetDirectories(extension)
                .OrderByDescending(d => d.CreationTimeUtc)
                .Select(d => Path.Combine([d.FullName, .. sub]))
            : [];
    }

    private static double? Number(JsonElement element, string name) =>
        element.ValueKind == JsonValueKind.Object
        && element.TryGetProperty(name, out var value)
        && value.ValueKind == JsonValueKind.Number
            ? value.GetDouble()
            : null;

    // ---- Textos ----

    private static readonly CultureInfo Spanish = CultureInfo.GetCultureInfo("es-ES");

    /// <summary>Menos de un día: cuenta atrás. Si no: día de la semana y del mes.</summary>
    public static string ResetText(long resetsAt, long now)
    {
        var seconds = resetsAt - now;
        if (seconds <= 0) return "caducado";
        if (seconds >= 86400)
            return DateTimeOffset.FromUnixTimeSeconds(resetsAt).ToLocalTime().ToString("ddd d", Spanish).Replace(".", "");
        var minutes = (seconds + 59) / 60;
        return minutes >= 60 ? $"{minutes / 60}h {minutes % 60}m" : $"{minutes}m";
    }

    public static string AgeText(long seconds) =>
        seconds < 3600 ? $"{seconds / 60}m" : seconds < 86400 ? $"{seconds / 3600}h" : $"{seconds / 86400}d";
}
