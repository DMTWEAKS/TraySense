using System.Diagnostics;
using System.Text;
using System.Security.Cryptography;
using Windows.Devices.Enumeration;

if (args.Length != 2 || !int.TryParse(args[0], out int pid)) return;
Process parent;
try { parent = Process.GetProcessById(pid); } catch (ArgumentException) { return; }
const string batteryKey = "{104EA319-6EE2-4701-BD47-8DDBF425BBE5} 2";
const string cidAep = "System.Devices.Aep.ContainerId";
const string cidNode = "System.Devices.ContainerId";
static string Prop(DeviceInformation d, string key) => d.Properties.TryGetValue(key, out var v) ? v?.ToString() ?? "" : "";
static string Clean(string s) => s.Replace('\t', ' ').Replace('\r', ' ').Replace('\n', ' ').Trim();
static int Number(string s) => int.TryParse(s, out var n) ? n : -1;
static string Kind(DeviceInformation d) {
    int major = Number(Prop(d, "System.Devices.Aep.Bluetooth.Cod.Major"));
    int minor = Number(Prop(d, "System.Devices.Aep.Bluetooth.Cod.Minor"));
    int appearance = Number(Prop(d, "System.Devices.Aep.Bluetooth.Le.Appearance"));
    if (major == 4) return "headset";
    if (major == 5 && (minor & 0x30) == 0x20) return "mouse";
    if (major == 5 && ((minor & 0x30) == 0x10 || (minor & 0x30) == 0x30)) return "keyboard";
    if ((appearance >> 6) == 15 && (appearance & 63) == 1) return "keyboard";
    if ((appearance >> 6) == 15 && (appearance & 63) == 2) return "mouse";
    var n = d.Name.ToLowerInvariant();
    if (n.Contains("mouse") || n.Contains("ratón") || n.Contains("raton")) return "mouse";
    if (n.Contains("keyboard") || n.Contains("teclado")) return "keyboard";
    if (n.Contains("head") || n.Contains("buds") || n.Contains("auricular")) return "headset";
    return "device";
}
using (parent) while (!parent.HasExited) {
    try {
        string[] epProps = [cidAep, "System.Devices.Aep.IsConnected", "System.Devices.BatteryLife", batteryKey,
            "System.Devices.Aep.Bluetooth.Cod.Major", "System.Devices.Aep.Bluetooth.Cod.Minor", "System.Devices.Aep.Bluetooth.Le.Appearance"];
        string aqs = "System.Devices.Aep.ProtocolId:=\"{e0cbf06c-cd8b-4647-bb8a-263b43f0f974}\" OR System.Devices.Aep.ProtocolId:=\"{bb7bb05e-5972-42b5-94fc-76eaa7084d49}\"";
        var endpoints = await DeviceInformation.FindAllAsync(aqs, epProps, DeviceInformationKind.AssociationEndpoint).AsTask().WaitAsync(TimeSpan.FromSeconds(60));
        var nodes = await DeviceInformation.FindAllAsync("System.Devices.DeviceInstanceId:~<\"BTH\"", new[] {cidNode, batteryKey, "System.Devices.BatteryLife", "System.Devices.Present"}, DeviceInformationKind.Device).AsTask().WaitAsync(TimeSpan.FromSeconds(60));
        var levels = new Dictionary<string,int>(StringComparer.OrdinalIgnoreCase);
        foreach (var d in nodes) {
            string cid = Prop(d, cidNode); int b = Number(Prop(d, batteryKey));
            if (b < 0 || b > 100) b = Number(Prop(d, "System.Devices.BatteryLife"));
            if (cid.Length > 0 && b >= 0 && b <= 100 && !levels.ContainsKey(cid)) levels[cid] = b;
        }
        var rows = new StringBuilder(); var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (var d in endpoints) {
            if (!string.Equals(Prop(d, "System.Devices.Aep.IsConnected"), "True", StringComparison.OrdinalIgnoreCase)) continue;
            string cid = Prop(d, cidAep); string key = cid.Length > 0 ? cid : d.Id;
            if (seen.Contains(key)) continue;
            int b = Number(Prop(d, batteryKey)); if (b < 0 || b > 100) b = Number(Prop(d, "System.Devices.BatteryLife"));
            if ((b < 0 || b > 100) && !levels.TryGetValue(cid, out b)) b = -1;
            if (b < 0 || b > 100) continue;
            seen.Add(key);
            string stableId = Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(key.ToUpperInvariant())));
            rows.Append(Clean(d.Name)).Append('\t').Append(Kind(d)).Append('\t').Append(b).Append('\t').Append(stableId).Append('\n');
        }
        string temp = args[1] + ".tmp";
        await File.WriteAllTextAsync(temp, rows.ToString(), new UTF8Encoding(false)); File.Move(temp, args[1], true);
    } catch (Exception e) { Console.Error.WriteLine(e.Message); try { File.Delete(args[1]); } catch (IOException) { } catch (UnauthorizedAccessException) { } }
    await Task.Delay(TimeSpan.FromSeconds(30));
}
