/* TraySense installer / uninstaller.
 * Embeds TraySense.exe (resource 200), installs it to "Program Files\TraySense", registers the
 * same logon task TraySense itself creates ("Start with Windows"), adds a Start menu shortcut and
 * an entry in Settings > Apps. Run with /uninstall to remove everything again.
 * Build: installer\build-setup.bat (after building TraySense.exe). */
#define _WIN32_WINNT 0x0A00
#define WIN32_LEAN_AND_MEAN
#define COBJMACROS
#ifndef UNICODE
#define UNICODE
#endif
#ifndef _UNICODE
#define _UNICODE
#endif
#include <windows.h>
#include <shellapi.h>
#include <shlobj.h>
#include <shobjidl.h>
#include <objbase.h>
#include <sddl.h>
#include <tlhelp32.h>
#include <wchar.h>

#define TITLE     L"TraySense Setup"
#define APPNAME   L"TraySense"
#define VERSION   L"1.3 + battery"
#define UNINSTKEY L"SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\TraySense"
#define REGKEY    L"Software\\TraySense"
#define RUNKEY    L"Software\\Microsoft\\Windows\\CurrentVersion\\Run"

static wchar_t g_dir[MAX_PATH], g_exe[MAX_PATH], g_unin[MAX_PATH], g_lnk[MAX_PATH];

static int paths(void)
{
    DWORD sz = sizeof g_dir;
    if (RegGetValueW(HKEY_LOCAL_MACHINE, L"SOFTWARE\\Microsoft\\Windows\\CurrentVersion", L"ProgramFilesDir",
                     RRF_RT_REG_SZ, NULL, g_dir, &sz) != ERROR_SUCCESS || lstrlenW(g_dir) > MAX_PATH - 48) return 0;
    lstrcatW(g_dir, L"\\TraySense");
    _snwprintf(g_exe, MAX_PATH, L"%s\\TraySense.exe", g_dir);
    _snwprintf(g_unin, MAX_PATH, L"%s\\uninstall.exe", g_dir);
    wchar_t sm[MAX_PATH];
    if (FAILED(SHGetFolderPathW(NULL, CSIDL_COMMON_PROGRAMS, NULL, 0, sm))) return 0;
    _snwprintf(g_lnk, MAX_PATH, L"%s\\TraySense.lnk", sm);
    return 1;
}

static DWORD run_wait(const wchar_t *exe, wchar_t *args)
{
    STARTUPINFOW si = { sizeof si };
    PROCESS_INFORMATION pi;
    DWORD code = (DWORD)-1;
    si.dwFlags = STARTF_USESHOWWINDOW; si.wShowWindow = SW_HIDE;
    if (!CreateProcessW(exe, args, NULL, NULL, FALSE, CREATE_NO_WINDOW, NULL, NULL, &si, &pi)) return code;
    WaitForSingleObject(pi.hProcess, 30000);
    GetExitCodeProcess(pi.hProcess, &code);
    CloseHandle(pi.hThread); CloseHandle(pi.hProcess);
    return code;
}

static DWORD schtasks(const wchar_t *args)
{
    wchar_t exe[MAX_PATH], cmd[MAX_PATH * 3];
    GetSystemDirectoryW(exe, MAX_PATH);
    lstrcatW(exe, L"\\schtasks.exe");
    _snwprintf(cmd, MAX_PATH * 3, L"\"%s\" %s", exe, args); cmd[MAX_PATH * 3 - 1] = 0;
    return run_wait(exe, cmd);
}

/* Ask every running TraySense to quit (it listens for "TraySense.Quit"), then kill leftovers. */
static void stop_traysense(void)
{
    UINT q = RegisterWindowMessageW(L"TraySense.Quit");
    HWND w = NULL;
    while ((w = FindWindowExW(NULL, w, L"TraySense", L"TraySense")) != NULL) PostMessageW(w, q, 0, 0);
    for (int i = 0; i < 30 && FindWindowW(L"TraySense", L"TraySense"); i++) Sleep(100);
    HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
    if (snap == INVALID_HANDLE_VALUE) return;
    PROCESSENTRY32W pe = { sizeof pe };
    for (BOOL ok = Process32FirstW(snap, &pe); ok; ok = Process32NextW(snap, &pe))
        if (!lstrcmpiW(pe.szExeFile, L"TraySense.exe")) {
            HANDLE p = OpenProcess(PROCESS_TERMINATE | SYNCHRONIZE, FALSE, pe.th32ProcessID);
            if (p) { TerminateProcess(p, 0); WaitForSingleObject(p, 3000); CloseHandle(p); }
        }
    CloseHandle(snap);
}

static int write_file(const wchar_t *path, const void *data, DWORD len)
{
    HANDLE f = CreateFileW(path, GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, 0, NULL);
    if (f == INVALID_HANDLE_VALUE) return 0;
    DWORD w = 0;
    int ok = WriteFile(f, data, len, &w, NULL) && w == len;
    CloseHandle(f);
    return ok;
}

static int extract_app(void)
{
    HRSRC r = FindResourceW(NULL, MAKEINTRESOURCEW(200), (LPCWSTR)RT_RCDATA);
    HGLOBAL g = r ? LoadResource(NULL, r) : NULL;
    void *p = g ? LockResource(g) : NULL;
    DWORD n = r ? SizeofResource(NULL, r) : 0;
    if (!p || !n) return 0;
    for (int i = 0; i < 20; i++) {             /* file can stay locked for a moment after the process exits */
        if (write_file(g_exe, p, n)) return 1;
        Sleep(250);
    }
    return 0;
}

static int user_sid(wchar_t *out, int n)
{
    HANDLE t; BYTE b[256]; DWORD got; LPWSTR s; int ok = 0;
    if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &t)) return 0;
    if (GetTokenInformation(t, TokenUser, b, sizeof b, &got) && ConvertSidToStringSidW(((TOKEN_USER *)b)->User.Sid, &s)) {
        lstrcpynW(out, s, n); LocalFree(s); ok = 1;
    }
    CloseHandle(t);
    return ok;
}

/* Same task TraySense creates itself: start at logon, highest privileges (needed for the CPU sensor). */
static int create_task(void)
{
    wchar_t sid[184], xml[3072], xmlPath[MAX_PATH], args[MAX_PATH + 64];
    if (!user_sid(sid, 184)) return 0;
    _snwprintf(xml, 3072,
        L"\xFEFF<?xml version=\"1.0\" encoding=\"UTF-16\"?>\r\n"
        L"<Task version=\"1.2\" xmlns=\"http://schemas.microsoft.com/windows/2004/02/mit/task\">"
        L"<Triggers><LogonTrigger><Enabled>true</Enabled><UserId>%s</UserId></LogonTrigger></Triggers>"
        L"<Principals><Principal id=\"Author\"><UserId>%s</UserId><LogonType>InteractiveToken</LogonType>"
        L"<RunLevel>HighestAvailable</RunLevel></Principal></Principals>"
        L"<Settings><DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>"
        L"<StopIfGoingOnBatteries>false</StopIfGoingOnBatteries><ExecutionTimeLimit>PT0S</ExecutionTimeLimit>"
        L"<MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy><Priority>5</Priority></Settings>"
        L"<Actions Context=\"Author\"><Exec><Command>%s</Command></Exec></Actions></Task>", sid, sid, g_exe);
    xml[3071] = 0;
    _snwprintf(xmlPath, MAX_PATH, L"%s\\task.xml", g_dir);
    if (!write_file(xmlPath, xml, lstrlenW(xml) * sizeof(wchar_t))) return 0;
    _snwprintf(args, MAX_PATH + 64, L"/Create /F /TN TraySense /XML \"%s\"", xmlPath);
    DWORD rc = schtasks(args);
    DeleteFileW(xmlPath);
    return rc == 0;
}

static void make_shortcut(void)
{
    IShellLinkW *sl = NULL;
    IPersistFile *pf = NULL;
    if (FAILED(CoCreateInstance(&CLSID_ShellLink, NULL, CLSCTX_INPROC_SERVER, &IID_IShellLinkW, (void **)&sl))) return;
    IShellLinkW_SetPath(sl, g_exe);
    IShellLinkW_SetWorkingDirectory(sl, g_dir);
    IShellLinkW_SetDescription(sl, L"CPU, GPU, RAM and wireless battery on the taskbar");
    if (SUCCEEDED(IShellLinkW_QueryInterface(sl, &IID_IPersistFile, (void **)&pf))) {
        IPersistFile_Save(pf, g_lnk, TRUE);
        IPersistFile_Release(pf);
    }
    IShellLinkW_Release(sl);
}

static void set_sz(HKEY k, const wchar_t *name, const wchar_t *v)
{
    RegSetValueExW(k, name, 0, REG_SZ, (const BYTE *)v, (lstrlenW(v) + 1) * sizeof(wchar_t));
}

static void register_uninstall(DWORD sizeKB)
{
    HKEY k;
    wchar_t cmd[MAX_PATH + 32];
    if (RegCreateKeyExW(HKEY_LOCAL_MACHINE, UNINSTKEY, 0, NULL, 0, KEY_WRITE, NULL, &k, NULL)) return;
    _snwprintf(cmd, MAX_PATH + 32, L"\"%s\" /uninstall", g_unin);
    set_sz(k, L"DisplayName", L"TraySense (with wireless battery)");
    set_sz(k, L"DisplayVersion", VERSION);
    set_sz(k, L"Publisher", L"DMTWEAKS (modified build)");
    set_sz(k, L"DisplayIcon", g_exe);
    set_sz(k, L"InstallLocation", g_dir);
    set_sz(k, L"UninstallString", cmd);
    DWORD one = 1;
    RegSetValueExW(k, L"NoModify", 0, REG_DWORD, (const BYTE *)&one, sizeof one);
    RegSetValueExW(k, L"NoRepair", 0, REG_DWORD, (const BYTE *)&one, sizeof one);
    RegSetValueExW(k, L"EstimatedSize", 0, REG_DWORD, (const BYTE *)&sizeKB, sizeof sizeKB);
    RegCloseKey(k);
}

static int install(void)
{
    wchar_t self[MAX_PATH], msg[512];
    if (MessageBoxW(NULL, L"Install TraySense (CPU / GPU / RAM / wireless battery on the taskbar)?\n\n"
                          L"It will be installed to Program Files, start with Windows and replace any "
                          L"running TraySense.", TITLE, MB_OKCANCEL | MB_ICONQUESTION) != IDOK) return 1;
    stop_traysense();
    CreateDirectoryW(g_dir, NULL);
    if (!extract_app()) {
        _snwprintf(msg, 512, L"Couldn't write %s.\nClose TraySense and try again.", g_exe);
        MessageBoxW(NULL, msg, TITLE, MB_ICONERROR);
        return 2;
    }
    GetModuleFileNameW(NULL, self, MAX_PATH);
    if (lstrcmpiW(self, g_unin)) CopyFileW(self, g_unin, FALSE);

    int task = create_task();
    DWORD one = 1;
    RegDeleteKeyValueW(HKEY_CURRENT_USER, RUNKEY, APPNAME);        /* old non-admin autostart */
    if (task) RegSetKeyValueW(HKEY_CURRENT_USER, REGKEY, L"Task", REG_DWORD, &one, sizeof one);
    make_shortcut();

    WIN32_FILE_ATTRIBUTE_DATA a, b;
    DWORD kb = 0;
    if (GetFileAttributesExW(g_exe, GetFileExInfoStandard, &a)) kb += a.nFileSizeLow / 1024;
    if (GetFileAttributesExW(g_unin, GetFileExInfoStandard, &b)) kb += b.nFileSizeLow / 1024;
    register_uninstall(kb);

    if (!task || schtasks(L"/Run /TN TraySense") != 0)
        ShellExecuteW(NULL, L"open", g_exe, NULL, g_dir, SW_SHOWNORMAL);
    _snwprintf(msg, 512, L"TraySense is installed and running.\n\nFolder: %s\nStart with Windows: %s\n\n"
                         L"Remove it any time from Settings > Apps.", g_dir, task ? L"on" : L"couldn't be set up");
    MessageBoxW(NULL, msg, TITLE, MB_ICONINFORMATION);
    return 0;
}

static int uninstall(void)
{
    wchar_t self[MAX_PATH];
    if (MessageBoxW(NULL, L"Remove TraySense from this PC?", TITLE, MB_OKCANCEL | MB_ICONQUESTION) != IDOK) return 1;
    stop_traysense();
    schtasks(L"/Delete /F /TN TraySense");
    RegDeleteKeyValueW(HKEY_CURRENT_USER, RUNKEY, APPNAME);
    DWORD zero = 0;
    RegSetKeyValueW(HKEY_CURRENT_USER, REGKEY, L"Task", REG_DWORD, &zero, sizeof zero);
    DeleteFileW(g_lnk);
    RegDeleteKeyW(HKEY_LOCAL_MACHINE, UNINSTKEY);
    for (int i = 0; i < 20 && !DeleteFileW(g_exe) && GetFileAttributesW(g_exe) != INVALID_FILE_ATTRIBUTES; i++) Sleep(250);
    GetModuleFileNameW(NULL, self, MAX_PATH);
    if (!lstrcmpiW(self, g_unin) || !DeleteFileW(g_unin)) MoveFileExW(g_unin, NULL, MOVEFILE_DELAY_UNTIL_REBOOT);
    if (!RemoveDirectoryW(g_dir)) MoveFileExW(g_dir, NULL, MOVEFILE_DELAY_UNTIL_REBOOT);
    MessageBoxW(NULL, L"TraySense was removed.\n\nYour settings are kept in the registry (HKCU\\Software\\TraySense). "
                      L"If you don't need the PawnIO driver anymore, remove it from Settings > Apps.",
                TITLE, MB_ICONINFORMATION);
    return 0;
}

int WINAPI wWinMain(HINSTANCE hi, HINSTANCE prev, PWSTR cmd, int show)
{
    (void)hi; (void)prev; (void)show;
    SetProcessDPIAware();
    if (!paths()) { MessageBoxW(NULL, L"Couldn't find the Program Files folder.", TITLE, MB_ICONERROR); return 3; }
    CoInitializeEx(NULL, COINIT_APARTMENTTHREADED);
    int rc = (cmd && (wcsstr(cmd, L"/uninstall") || wcsstr(cmd, L"/u"))) ? uninstall() : install();
    CoUninitialize();
    return rc;
}
