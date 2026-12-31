using System.Globalization;
using System.Text;
using System.Text.Json;
using UsageWidget;

// The parent owns this process. No credentials or account identifiers are written.
if (args.Length != 2 || !int.TryParse(args[0], out var parentId)) return;
System.Diagnostics.Process parent;
try { parent = System.Diagnostics.Process.GetProcessById(parentId); }
catch (ArgumentException) { return; }
using (parent)
{
    List<UsageWindow> file = [], claude = [], codex = [];
    string claudeError = "", codexError = "";
    bool disabled = false;
    var nextClaudeQuery = DateTimeOffset.MinValue;
    var nextCodexQuery = DateTimeOffset.MinValue;
    while (!parent.HasExited)
    {
        try { file = Usage.ParseClaude(await File.ReadAllTextAsync(Usage.ClaudeFile)); }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or JsonException) { }
        if (DateTimeOffset.UtcNow >= nextClaudeQuery || DateTimeOffset.UtcNow >= nextCodexQuery)
        {
            var claudeTask = Task.Run(async () =>
            {
                if (disabled || DateTimeOffset.UtcNow < nextClaudeQuery) return;
                try
                {
                    var result = await Usage.ReadClaudeUsageAsync(CancellationToken.None);
                    if (result is null) { disabled = true; claudeError = "Respuesta no reconocida; consulta desactivada"; }
                    else { claude = result; claudeError = ""; }
                }
                catch (Exception e) when (e is OperationCanceledException or InvalidOperationException or IOException or JsonException or System.ComponentModel.Win32Exception) { claudeError = e.Message; }
                nextClaudeQuery = DateTimeOffset.UtcNow.AddMinutes(claudeError.Length == 0 ? 10 : 2);
            });
            var codexTask = Task.Run(async () =>
            {
                if (DateTimeOffset.UtcNow < nextCodexQuery) return;
                try { codex = await Usage.ReadCodexAsync(CancellationToken.None); codexError = ""; }
                catch (Exception e) when (e is OperationCanceledException or InvalidOperationException or IOException or JsonException or System.ComponentModel.Win32Exception) { codexError = e.Message; }
                nextCodexQuery = DateTimeOffset.UtcNow.AddMinutes(10);
            });
            await Task.WhenAll(claudeTask, codexTask);
        }
        var rows = new StringBuilder();
        void Add(string provider, IEnumerable<UsageWindow> windows)
        {
            foreach (var window in windows.Where(w => w.Label is "Session" or "Weekly"))
                rows.AppendLine(string.Join("\t", provider, window.Label,
                    window.UsedPercent.ToString(CultureInfo.InvariantCulture),
                    window.ResetsAt.ToString(CultureInfo.InvariantCulture),
                    window.CapturedAt.ToString(CultureInfo.InvariantCulture)));
        }
        Add("ChatGPT", codex);
        // No mostrar como actuales lecturas antiguas si ambas fuentes dejan de actualizarse.
        var oldestClaude = DateTimeOffset.UtcNow.AddMinutes(-30).ToUnixTimeSeconds();
        Add("Claude", Usage.Merge(file.Where(w => w.CapturedAt >= oldestClaude),
                                  claude.Where(w => w.CapturedAt >= oldestClaude)));
        rows.AppendLine("error\tChatGPT\t" + codexError.Replace('\t', ' ').Replace('\r', ' ').Replace('\n', ' '));
        rows.AppendLine("error\tClaude\t" + claudeError.Replace('\t', ' ').Replace('\r', ' ').Replace('\n', ' '));
        try
        {
            var temp = args[1] + ".tmp";
            await File.WriteAllTextAsync(temp, rows.ToString(), Encoding.UTF8);
            File.Move(temp, args[1], true);
        }
        catch (IOException) { }
        catch (UnauthorizedAccessException) { }
        await Task.Delay(TimeSpan.FromSeconds(15));
    }
}
