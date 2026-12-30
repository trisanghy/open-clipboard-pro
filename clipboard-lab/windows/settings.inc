// Native Windows counterpart of macOS SettingsView, PreviewView, NotesManager.
// Double-buffered, zero-flicker, matching macOS OCPThemeGrid, OCPFlatToggle,
// OCPFlatMenu, and OCPFlatButton styling.
static void applyBorderless(HWND h) {
  HMODULE dwm = LoadLibraryW(L"dwmapi.dll");
  if (!dwm) return;
  using Fn = HRESULT(WINAPI*)(HWND, DWORD, LPCVOID, DWORD);
  auto fn = reinterpret_cast<Fn>(GetProcAddress(dwm, "DwmSetWindowAttribute"));
  if (fn) {
    DWORD border = 0xFFFFFFFE, roundedCorner = 2;
    fn(h, 34, &border, sizeof(border));
    fn(h, 33, &roundedCorner, sizeof(roundedCorner));
  }
  FreeLibrary(dwm);
}
static const wchar_t* typeLabel(int i) {
  static const wchar_t* a[] = {L"All types", L"Text", L"Rich text", L"Image", L"Files", L"Other"};
  return tr(a[max(0, min(5, i))]);
}
static const wchar_t* sortLabel(int i) { return i == 2 ? L"A–Z" : tr(i == 1 ? L"Oldest" : L"Newest"); }
static const wchar_t* dateLabel(int i) { return tr(i == 1 ? L"Today" : i == 2 ? L"Last 7 days" : L"Any time"); }
static int choice(HWND h, HWND anchor, const vector<wstring>& names, int checked = -1) {
  HMENU menu = CreatePopupMenu();
  if (!menu) return -1;
  for (size_t i = 0; i < names.size(); i++)
    AppendMenuW(menu, MF_STRING | (i == (size_t)checked ? MF_CHECKED : 0), i + 1, names[i].c_str());
  RECT r{};
  GetWindowRect(anchor, &r);
  UINT selected = TrackPopupMenu(menu, TPM_RETURNCMD | TPM_LEFTALIGN | TPM_TOPALIGN | TPM_RIGHTBUTTON, r.left, r.bottom, 0, h, nullptr);
  DestroyMenu(menu);
  return selected ? (int)selected - 1 : -1;
}
static void filterMenu(int id) {
  vector<wstring> names;
  int old = 0;
  vector<wstring> sources;
  if (id == UI_TYPE) {
    for (int i = 0; i < 6; i++) names.push_back(typeLabel(i));
    old = typeFilter;
  } else if (id == UI_SORT) {
    for (int i = 0; i < 3; i++) names.push_back(sortLabel(i));
    old = sortFilter;
  } else if (id == UI_DATE) {
    for (int i = 0; i < 3; i++) names.push_back(dateLabel(i));
    old = dateFilter;
  } else {
    for (auto& c : history)
      if (!c.source.empty() && find(sources.begin(), sources.end(), c.source) == sources.end()) sources.push_back(c.source);
    sort(sources.begin(), sources.end());
    if (sources.size() > 100) sources.resize(100);
    names = {tr(L"Any application")};
    names.insert(names.end(), sources.begin(), sources.end());
    auto it = find(sources.begin(), sources.end(), sourceFilter);
    old = it == sources.end() ? 0 : (int)(it - sources.begin()) + 1;
  }
  int n = choice(window, GetDlgItem(window, id), names, old);
  if (n < 0) return;
  if (id == UI_TYPE) typeFilter = n;
  else if (id == UI_SORT) sortFilter = n;
  else if (id == UI_DATE) dateFilter = n;
  else sourceFilter = n ? sources[n - 1] : L"";
  explicitlyDeselected = false;
  refresh();
  for (int c : {UI_TYPE, UI_SORT, UI_SOURCE, UI_DATE}) InvalidateRect(GetDlgItem(window, c), nullptr, FALSE);
}
static void inlineQueueCommand(int id) {
  if (id == UI_QUEUE_NEXT) { pasteNext(); return; }
  if (id == UI_QUEUE_CLEAR) {
    if (!serialQueue.empty() && MessageBoxW(window, local(L"Xóa toàn bộ hàng đợi?", L"Clear the queue?"), L"Open Clipboard Pro", MB_YESNO | MB_ICONQUESTION) == IDYES) {
      serialQueue.clear();
      refresh();
    }
    return;
  }
  int i = (int)SendMessageW(inlineQueue, LB_GETCURSEL, 0, 0);
  if (i < 0 || i >= (int)serialQueue.size()) return;
  if (id == UI_QUEUE_UP && i > 0) { swap(serialQueue[i], serialQueue[i - 1]); --i; }
  else if (id == UI_QUEUE_DOWN && i + 1 < (int)serialQueue.size()) { swap(serialQueue[i], serialQueue[i + 1]); ++i; }
  else if (id == UI_QUEUE_REMOVE) { serialQueue.erase(serialQueue.begin() + i); }
  else return;
  refresh();
  if (!serialQueue.empty()) SendMessageW(inlineQueue, LB_SETCURSEL, min(i, (int)serialQueue.size() - 1), 0);
}

static HWND renameWindow = nullptr;
static Clip renameTarget;
static LRESULT CALLBACK renameProc(HWND h, UINT m, WPARAM w, LPARAM l) {
  switch (m) {
    case WM_CREATE: {
      scControl(h, L"STATIC", local(L"Tên gợi nhớ (không thay đổi nội dung clipboard)", L"Display name (clipboard content is unchanged)"), 0, 0, 14, 12, 365, 24);
      auto e = scControl(h, L"EDIT", renameTarget.title.c_str(), ES_AUTOHSCROLL | WS_BORDER | WS_TABSTOP, 1, 14, 41, 360, 28);
      SendMessageW(e, EM_SETLIMITTEXT, 512, 0);
      scControl(h, L"BUTTON", tr(L"Save"), BS_PUSHBUTTON, 2, 199, 82, 86, 30);
      scControl(h, L"BUTTON", tr(L"Cancel"), BS_PUSHBUTTON, 3, 291, 82, 83, 30);
      SetFocus(e);
      return 0;
    }
    case WM_COMMAND:
      if (LOWORD(w) == 2) {
        auto it = find_if(history.begin(), history.end(), [](const Clip& c) { return equal(c, renameTarget); });
        if (it != history.end() && historyReadable) {
          auto old = it->title;
          it->title = input(GetDlgItem(h, 1));
          it->updated = nowStamp();
          if (!save()) {
            it->title = old;
            MessageBoxW(h, tr(L"Could not save history"), L"Open Clipboard Pro", MB_OK | MB_ICONWARNING);
            return 0;
          }
          refresh();
        }
        DestroyWindow(h);
        return 0;
      }
      if (LOWORD(w) == 3) { DestroyWindow(h); return 0; }
      break;
    case WM_CLOSE: DestroyWindow(h); return 0;
    case WM_DESTROY: renameWindow = nullptr; renameTarget = Clip{}; return 0;
  }
  return DefWindowProcW(h, m, w, l);
}
static void renameSelected() {
  int i = selected();
  if (i < 0) return;
  if (renameWindow) { SetForegroundWindow(renameWindow); return; }
  renameTarget = history[i];
  WNDCLASSW c{};
  c.lpfnWndProc = renameProc;
  c.hInstance = GetModuleHandleW(nullptr);
  c.lpszClassName = L"OCPRename";
  c.hCursor = LoadCursorW(nullptr, IDC_ARROW);
  c.hbrBackground = GetSysColorBrush(COLOR_BTNFACE);
  RegisterClassW(&c);
  renameWindow = CreateWindowExW(WS_EX_TOOLWINDOW, c.lpszClassName, tr(L"Rename"),
                                 WS_OVERLAPPED | WS_CAPTION | WS_SYSMENU, CW_USEDEFAULT, CW_USEDEFAULT, 405, 166,
                                 window, nullptr, c.hInstance, nullptr);
  if (renameWindow) { styleLegacyWindow(renameWindow); ShowWindow(renameWindow, SW_SHOW); }
}

// Custom history limit input dialog (matching macOS v0.3.1 custom history limit)
static HWND customLimitWnd = nullptr;
static bool customLimitAccepted = false;
static int customLimitValue = 10000;
static LRESULT CALLBACK customLimitProc(HWND h, UINT m, WPARAM w, LPARAM l) {
  switch (m) {
    case WM_CREATE: {
      scControl(h, L"STATIC", local(L"Nhập giới hạn số mục (10 - 10000, 0 = không giới hạn):", L"Enter history limit (10 - 10000, 0 = unlimited):"), 0, 0, 14, 12, 340, 24);
      auto e = scControl(h, L"EDIT", to_wstring(historyLimit).c_str(), ES_NUMBER | ES_AUTOHSCROLL | WS_BORDER | WS_TABSTOP, 1, 14, 42, 336, 28);
      SendMessageW(e, EM_SETLIMITTEXT, 5, 0);
      scControl(h, L"BUTTON", tr(L"Save"), BS_PUSHBUTTON, 2, 174, 82, 86, 30);
      scControl(h, L"BUTTON", tr(L"Cancel"), BS_PUSHBUTTON, 3, 266, 82, 84, 30);
      SetFocus(e);
      return 0;
    }
    case WM_COMMAND:
      if (LOWORD(w) == 2) {
        int val = _wtoi(input(GetDlgItem(h, 1)).c_str());
        if (val == 0 || (val >= 10 && val <= 10000)) {
          customLimitValue = val;
          customLimitAccepted = true;
          DestroyWindow(h);
        } else {
          MessageBoxW(h, local(L"Nhập 0 hoặc số từ 10 đến 10000.", L"Enter 0 or a number between 10 and 10000."), L"Open Clipboard Pro", MB_OK | MB_ICONWARNING);
        }
        return 0;
      }
      if (LOWORD(w) == 3) { DestroyWindow(h); return 0; }
      break;
    case WM_CLOSE: DestroyWindow(h); return 0;
    case WM_DESTROY: customLimitWnd = nullptr; return 0;
  }
  return DefWindowProcW(h, m, w, l);
}
static bool promptCustomHistoryLimit(HWND parent) {
  customLimitAccepted = false;
  WNDCLASSW c{};
  c.lpfnWndProc = customLimitProc;
  c.hInstance = GetModuleHandleW(nullptr);
  c.lpszClassName = L"OCPCustomLimit";
  c.hCursor = LoadCursorW(nullptr, IDC_ARROW);
  c.hbrBackground = GetSysColorBrush(COLOR_BTNFACE);
  RegisterClassW(&c);
  customLimitWnd = CreateWindowExW(WS_EX_DLGMODALFRAME | WS_EX_TOOLWINDOW, c.lpszClassName,
                                   local(L"Giới hạn lịch sử tùy chỉnh", L"Custom history limit"),
                                   WS_OVERLAPPED | WS_CAPTION | WS_SYSMENU, CW_USEDEFAULT, CW_USEDEFAULT, 380, 166,
                                   parent, nullptr, c.hInstance, nullptr);
  if (!customLimitWnd) return false;
  styleLegacyWindow(customLimitWnd);
  ShowWindow(customLimitWnd, SW_SHOW);
  EnableWindow(parent, FALSE);
  MSG msg{};
  while (customLimitWnd && IsWindow(customLimitWnd) && GetMessageW(&msg, nullptr, 0, 0) > 0) {
    TranslateMessage(&msg);
    DispatchMessageW(&msg);
  }
  EnableWindow(parent, TRUE);
  SetForegroundWindow(parent);
  return customLimitAccepted;
}

enum {
  S_NAV = 2000, S_DONE = 2010, S_LANG, S_LIMIT, S_PLAIN, S_CLICK, S_START, S_TOP, S_TRAY,
  S_MODE = 2030, S_PALETTE = 2040, S_ACCENT = 2070, S_ACCENT_CUSTOM = 2080, S_APP_CUSTOM, S_RESET,
  S_WALL, S_WALL_REMOVE, S_WALL_MINUS, S_WALL_PLUS, S_FONT_MINUS, S_FONT_PLUS, S_ROW_MINUS, S_ROW_PLUS, S_OP_MINUS, S_OP_PLUS,
  S_SOUND = 2100, S_SOUND_THEME, S_VOL_MINUS, S_VOL_PLUS, S_CUE = 2110, S_SAMPLE = 2120, S_SYSTEM_SOUND = 2130,
  S_SC_LIST = 2140, S_SC_ACTION = 2150, S_SC_KEY = 2141, S_SC_CTRL = 2142, S_SC_ALT = 2143, S_SC_SHIFT = 2144, S_SC_WIN = 2145, S_SC_ENABLE = 2146, S_SC_SAVE = 2147, S_SC_RECORD = 2148, S_SC_RESET = 2149,
  S_PRIV_PAUSE = 2160, S_EXCLUDED, S_EXCLUDED_SAVE, S_CLEAR, S_BULK, S_PRIV_LIST, S_PRIV_REFRESH, S_PRIV_BROWSE,
  S_LAN = 2180, S_BACKUP_EXPORT, S_BACKUP_IMPORT, S_DATA_DIR, S_RELEASES, S_UPDATE_CHECK, S_AUTO_UPDATE, S_LICENSE, S_REPO, S_PHONE_INFO, S_UPDATE_CHECK_LAB, S_PRIV_SAVE, S_PRIV_SKIP_CREATIVE, S_PRIV_DEFER_CREATIVE, S_PRIV_KEEP_VECTOR
};
static int settingsPage = 0, settingsSC = 0, scHoverRow = -1;
static Shortcut draftSC{};
static wstring settingsNotice;
static HFONT settingsHead = nullptr;
static HWND settingsTips = nullptr;

struct PrivacyAppEntry {
  wstring exe;      // e.g. "Illustrator.exe"
  wstring fullPath; // full path to .exe for icon extraction
  wstring label;    // clean application name (never raw document title)
  HICON icon = nullptr;
  bool running = false;
  bool excluded = false;
};
static vector<PrivacyAppEntry> privacyApps;
static vector<size_t> privacyVisible;
static wstring privacyFilter;
static int privacyHoverRow = -1;

static void clearPrivacyApps() {
  for (auto& a : privacyApps) {
    if (a.icon) { DestroyIcon(a.icon); a.icon = nullptr; }
  }
  privacyApps.clear();
}

static wstring knownAppLabel(const wstring& exe) {
  wstring lo = lower(exe);
  static const pair<const wchar_t*, const wchar_t*> kKnown[] = {
    {L"illustrator.exe", L"Adobe Illustrator"},
    {L"photoshop.exe", L"Adobe Photoshop"},
    {L"indesign.exe", L"Adobe InDesign"},
    {L"afterfx.exe", L"Adobe After Effects"},
    {L"adobe premiere pro.exe", L"Adobe Premiere Pro"},
    {L"acrobat.exe", L"Adobe Acrobat"},
    {L"acrord32.exe", L"Adobe Acrobat Reader"},
    {L"chrome.exe", L"Google Chrome"},
    {L"msedge.exe", L"Microsoft Edge"},
    {L"firefox.exe", L"Mozilla Firefox"},
    {L"brave.exe", L"Brave Browser"},
    {L"opera.exe", L"Opera"},
    {L"coccoc.exe", L"Cốc Cốc"},
    {L"explorer.exe", L"File Explorer"},
    {L"code.exe", L"Visual Studio Code"},
    {L"zalo.exe", L"Zalo"},
    {L"telegram.exe", L"Telegram"},
    {L"discord.exe", L"Discord"},
    {L"slack.exe", L"Slack"},
    {L"winword.exe", L"Microsoft Word"},
    {L"excel.exe", L"Microsoft Excel"},
    {L"powerpnt.exe", L"Microsoft PowerPoint"},
    {L"outlook.exe", L"Microsoft Outlook"},
    {L"olk.exe", L"Microsoft Outlook"},
    {L"notepad.exe", L"Notepad"},
    {L"notepad++.exe", L"Notepad++"},
    {L"figma.exe", L"Figma"},
    {L"obs64.exe", L"OBS Studio"},
    {L"keepass.exe", L"KeePass"},
    {L"keepassxc.exe", L"KeePassXC"},
    {L"1password.exe", L"1Password"},
    {L"bitwarden.exe", L"Bitwarden"},
    {L"windowsterminal.exe", L"Windows Terminal"},
    {L"powershell.exe", L"Windows PowerShell"},
    {L"pwsh.exe", L"PowerShell"},
    {L"snippingtool.exe", L"Snipping Tool"},
    {L"mspaint.exe", L"Paint"},
    {L"capcut.exe", L"CapCut"},
    {L"vlc.exe", L"VLC Media Player"},
    {L"spotify.exe", L"Spotify"},
  };
  for (const auto& kv : kKnown) {
    if (lo == kv.first) return kv.second;
  }
  return L"";
}

static HICON extractAppIcon(const wstring& fullPath) {
  if (fullPath.empty() || GetFileAttributesW(fullPath.c_str()) == INVALID_FILE_ATTRIBUTES) return nullptr;
  SHFILEINFOW sfi{};
  if (SHGetFileInfoW(fullPath.c_str(), 0, &sfi, sizeof(sfi), SHGFI_ICON | SHGFI_SMALLICON) && sfi.hIcon) {
    return sfi.hIcon;
  }
  HICON smallIcon = nullptr;
  if (ExtractIconExW(fullPath.c_str(), 0, nullptr, &smallIcon, 1) > 0 && smallIcon) {
    return smallIcon;
  }
  return nullptr;
}

static vector<wstring> parseExcludedList() {
  vector<wstring> out;
  size_t start = 0;
  while (start <= excludedApps.size()) {
    size_t end = excludedApps.find_first_of(L";,\r\n", start);
    wstring tok = excludedApps.substr(start, end == wstring::npos ? wstring::npos : end - start);
    size_t a = tok.find_first_not_of(L" \t"), b = tok.find_last_not_of(L" \t");
    if (a != wstring::npos) {
      wstring clean = tok.substr(a, b - a + 1);
      wstring lo = lower(clean);
      if (none_of(out.begin(), out.end(), [&](const wstring& x) { return lower(x) == lo; })) out.push_back(clean);
    }
    if (end == wstring::npos) break;
    start = end + 1;
  }
  return out;
}

static void saveExcludedList(const vector<wstring>& items) {
  wstring joined;
  for (size_t i = 0; i < items.size(); i++) {
    if (i) joined += L"; ";
    joined += items[i];
  }
  excludedApps = joined;
  writeVisualPrefs();
}

static void toggleExcludedApp(const wstring& exe) {
  wstring lo = lower(exe);
  if (lo.empty()) return;
  auto items = parseExcludedList();
  auto it = find_if(items.begin(), items.end(), [&](const wstring& x) { return lower(x) == lo; });
  bool adding = (it == items.end());
  if (adding) items.push_back(exe);
  else items.erase(it);
  saveExcludedList(items);
  for (auto& a : privacyApps) {
    if (lower(a.exe) == lo) a.excluded = adding;
  }
}

static wstring friendlyExeTitle(const wstring& exe) {
  wstring base = exe;
  if (base.size() > 4 && lower(base.substr(base.size() - 4)) == L".exe") base.resize(base.size() - 4);
  if (!base.empty()) base[0] = (wchar_t)towupper(base[0]);
  return base;
}

static void scanPrivacyApps() {
  map<wstring, PrivacyAppEntry> byKey;
  auto upsert = [&](const wstring& exe, const wstring& fullPath, bool running) {
    if (exe.empty() || exe == L"Unknown") return;
    wstring lo = lower(exe);
    if (lo.find(L"openclipboardpro") != wstring::npos) return;
    auto& e = byKey[lo];
    if (e.exe.empty()) e.exe = exe;
    if (e.fullPath.empty() && !fullPath.empty()) e.fullPath = fullPath;
    if (running) e.running = true;
  };

  // 1. Currently excluded apps (always visible)
  for (const auto& ex : parseExcludedList()) upsert(ex, L"", false);

  // 2. Running desktop windows (extract real .exe path for icon, never raw document title)
  struct EnumCtx {
    map<wstring, PrivacyAppEntry>* byKey;
  } ctx{&byKey};
  struct EnumFn {
    static BOOL CALLBACK cb(HWND hwnd, LPARAM lp) {
      if (!IsWindowVisible(hwnd) || GetWindowTextLengthW(hwnd) == 0) return TRUE;
      DWORD pid = 0;
      GetWindowThreadProcessId(hwnd, &pid);
      if (!pid || pid == GetCurrentProcessId()) return TRUE;
      HANDLE proc = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
      if (!proc) return TRUE;
      wchar_t img[1024]{};
      DWORD n = 1024;
      BOOL ok = QueryFullProcessImageNameW(proc, 0, img, &n);
      CloseHandle(proc);
      if (!ok || !n) return TRUE;
      wstring full(img, n);
      size_t slash = full.find_last_of(L"\\/");
      wstring exe = (slash == wstring::npos) ? full : full.substr(slash + 1);
      wstring lo = lower(exe);
      if (lo.empty() || lo == L"unknown" || lo.find(L"openclipboardpro") != wstring::npos ||
          lo == L"applicationframehost.exe" || lo == L"textinputhost.exe" ||
          lo == L"shellexperiencehost.exe" || lo == L"searchhost.exe") return TRUE;
      auto& e = (*reinterpret_cast<EnumCtx*>(lp)->byKey)[lo];
      if (e.exe.empty()) e.exe = exe;
      if (e.fullPath.empty()) e.fullPath = full;
      e.running = true;
      return TRUE;
    }
  };
  EnumWindows(&EnumFn::cb, (LPARAM)&ctx);

  // 3. Apps seen in clipboard history
  for (const auto& c : history) {
    if (!c.source.empty() && c.source != L"Unknown" && c.source != L"Open Clipboard Phone")
      upsert(c.source, L"", false);
  }

  // 4. Installed apps from Windows App Paths registry (with executable path for icons)
  for (HKEY root : {HKEY_CURRENT_USER, HKEY_LOCAL_MACHINE}) {
    HKEY k = nullptr;
    if (RegOpenKeyExW(root, L"Software\\Microsoft\\Windows\\CurrentVersion\\App Paths", 0, KEY_ENUMERATE_SUB_KEYS, &k) == ERROR_SUCCESS) {
      for (DWORD i = 0; i < 300; i++) {
        wchar_t name[260]{};
        DWORD len = 260;
        if (RegEnumKeyExW(k, i, name, &len, nullptr, nullptr, nullptr, nullptr) != ERROR_SUCCESS) break;
        wstring exe(name, len);
        if (exe.size() > 4 && lower(exe.substr(exe.size() - 4)) == L".exe") {
          wstring regPath;
          HKEY sub = nullptr;
          if (RegOpenKeyExW(k, name, 0, KEY_QUERY_VALUE, &sub) == ERROR_SUCCESS) {
            wchar_t val[1024]{};
            DWORD bytes = sizeof(val) - sizeof(wchar_t), type = 0;
            if (RegQueryValueExW(sub, nullptr, nullptr, &type, (LPBYTE)val, &bytes) == ERROR_SUCCESS &&
                (type == REG_SZ || type == REG_EXPAND_SZ)) {
              wstring raw(val);
              if (!raw.empty() && raw.front() == L'"' && raw.back() == L'"' && raw.size() >= 2)
                raw = raw.substr(1, raw.size() - 2);
              if (type == REG_EXPAND_SZ) {
                wchar_t exp[1024]{};
                DWORD en = ExpandEnvironmentStringsW(raw.c_str(), exp, 1024);
                if (en > 0 && en < 1024) raw = exp;
              }
              regPath = raw;
            }
            RegCloseKey(sub);
          }
          upsert(exe, regPath, false);
        }
      }
      RegCloseKey(k);
    }
  }

  auto excluded = parseExcludedList();
  clearPrivacyApps();
  privacyApps.reserve(byKey.size());
  for (auto& kv : byKey) {
    auto& e = kv.second;
    wstring known = knownAppLabel(e.exe);
    e.label = !known.empty() ? known : friendlyExeTitle(e.exe);
    e.icon = extractAppIcon(e.fullPath);
    e.excluded = any_of(excluded.begin(), excluded.end(), [&](const wstring& x) { return lower(x) == kv.first; });
    privacyApps.push_back(move(e));
  }
  sort(privacyApps.begin(), privacyApps.end(), [](const PrivacyAppEntry& a, const PrivacyAppEntry& b) {
    if (a.excluded != b.excluded) return a.excluded > b.excluded;
    if (a.running != b.running) return a.running > b.running;
    return CompareStringOrdinal(a.label.c_str(), -1, b.label.c_str(), -1, TRUE) == CSTR_LESS_THAN;
  });
}

static void refreshPrivacyList(HWND h) {
  privacyVisible.clear();
  wstring q = searchNormalize(privacyFilter);
  for (size_t i = 0; i < privacyApps.size(); i++) {
    if (!q.empty() && searchScore(q, privacyApps[i].label + L" " + privacyApps[i].exe) < 0) continue;
    privacyVisible.push_back(i);
  }
  HWND lb = GetDlgItem(h, S_PRIV_LIST);
  if (!lb) return;
  SendMessageW(lb, WM_SETREDRAW, FALSE, 0);
  SendMessageW(lb, LB_RESETCONTENT, 0, 0);
  for (size_t idx : privacyVisible) {
    SendMessageW(lb, LB_ADDSTRING, 0, (LPARAM)privacyApps[idx].exe.c_str());
  }
  SendMessageW(lb, WM_SETREDRAW, TRUE, 0);
  InvalidateRect(lb, nullptr, FALSE);
}
static void buildSettings(HWND h);
static LRESULT CALLBACK privacyListSubclass(HWND h, UINT m, WPARAM w, LPARAM l, UINT_PTR, DWORD_PTR) {
  static int wheelCarry = 0;
  if (m == WM_ERASEBKGND) {
    HDC dc = (HDC)w;
    RECT rc{};
    GetClientRect(h, &rc);
    int cnt = (int)SendMessageW(h, LB_GETCOUNT, 0, 0);
    int top = (int)SendMessageW(h, LB_GETTOPINDEX, 0, 0);
    int itemH = (int)SendMessageW(h, LB_GETITEMHEIGHT, 0, 0);
    int usedBottom = (cnt > top && itemH > 0) ? (cnt - top) * itemH : 0;
    if (usedBottom < rc.bottom) solid(dc, {0, usedBottom, rc.right, rc.bottom}, baseColor());
    return 1;
  }
  if (m == WM_MOUSEWHEEL) {
    handleSmoothListWheel(h, w, wheelCarry);
    return 0;
  }
  if (m == WM_MOUSEMOVE) {
    TRACKMOUSEEVENT t{sizeof(t), TME_LEAVE, h, 0};
    TrackMouseEvent(&t);
    LRESULT hit = SendMessageW(h, LB_ITEMFROMPOINT, 0, l);
    int row = HIWORD(hit) ? -1 : LOWORD(hit);
    if (row != privacyHoverRow) {
      int old = privacyHoverRow;
      privacyHoverRow = row;
      RECT rr{};
      if (old >= 0 && SendMessageW(h, LB_GETITEMRECT, old, (LPARAM)&rr) != LB_ERR) InvalidateRect(h, &rr, FALSE);
      if (row >= 0 && SendMessageW(h, LB_GETITEMRECT, row, (LPARAM)&rr) != LB_ERR) InvalidateRect(h, &rr, FALSE);
    }
  }
  if (m == WM_MOUSELEAVE) {
    int old = privacyHoverRow;
    privacyHoverRow = -1;
    RECT rr{};
    if (old >= 0 && SendMessageW(h, LB_GETITEMRECT, old, (LPARAM)&rr) != LB_ERR) InvalidateRect(h, &rr, FALSE);
  }
  if (m == WM_LBUTTONDOWN || m == WM_LBUTTONDBLCLK) {
    LRESULT hit = SendMessageW(h, LB_ITEMFROMPOINT, 0, l);
    if (!HIWORD(hit) && LOWORD(hit) < privacyVisible.size()) {
      size_t idx = privacyVisible[LOWORD(hit)];
      if (idx < privacyApps.size()) {
        toggleExcludedApp(privacyApps[idx].exe);
        settingsNotice = local(L"Đã tự lưu danh sách loại trừ (", L"Saved excluded apps (") + to_wstring(parseExcludedList().size()) + L")";
        HWND parent = GetParent(h);
        if (parent) {
          int topIdx = (int)SendMessageW(h, LB_GETTOPINDEX, 0, 0);
          buildSettings(parent);
          HWND nlb = GetDlgItem(parent, S_PRIV_LIST);
          if (nlb && topIdx > 0) SendMessageW(nlb, LB_SETTOPINDEX, topIdx, 0);
        }
      }
    }
    return 0;
  }
  if (m == WM_NCDESTROY) {
    wheelCarry = 0;
    RemoveWindowSubclass(h, privacyListSubclass, 75);
  }
  return DefSubclassProc(h, m, w, l);
}

static wstring shortcutComboText(const Shortcut& s) {
  wstring t;
  if (s.mods & MOD_CONTROL) t += L"Ctrl+";
  if (s.mods & MOD_ALT) t += L"Alt+";
  if (s.mods & MOD_SHIFT) t += L"Shift+";
  if (s.mods & MOD_WIN) t += L"Win+";
  return t + keyName(s.key);
}

static LRESULT CALLBACK shortcutListSubclass(HWND h, UINT m, WPARAM w, LPARAM l, UINT_PTR, DWORD_PTR) {
  static int wheelCarry = 0;
  if (m == WM_ERASEBKGND) {
    HDC dc = (HDC)w;
    RECT rc{};
    GetClientRect(h, &rc);
    int cnt = (int)SendMessageW(h, LB_GETCOUNT, 0, 0);
    int top = (int)SendMessageW(h, LB_GETTOPINDEX, 0, 0);
    int itemH = (int)SendMessageW(h, LB_GETITEMHEIGHT, 0, 0);
    int usedBottom = (cnt > top && itemH > 0) ? (cnt - top) * itemH : 0;
    if (usedBottom < rc.bottom) solid(dc, {0, usedBottom, rc.right, rc.bottom}, baseColor());
    return 1;
  }
  if (m == WM_MOUSEWHEEL) {
    handleSmoothListWheel(h, w, wheelCarry);
    return 0;
  }
  if (m == WM_MOUSEMOVE) {
    TRACKMOUSEEVENT t{sizeof(t), TME_LEAVE, h, 0};
    TrackMouseEvent(&t);
    LRESULT hit = SendMessageW(h, LB_ITEMFROMPOINT, 0, l);
    int row = HIWORD(hit) ? -1 : LOWORD(hit);
    if (row != scHoverRow) {
      int old = scHoverRow;
      scHoverRow = row;
      RECT rr{};
      if (old >= 0 && SendMessageW(h, LB_GETITEMRECT, old, (LPARAM)&rr) != LB_ERR) InvalidateRect(h, &rr, FALSE);
      if (row >= 0 && SendMessageW(h, LB_GETITEMRECT, row, (LPARAM)&rr) != LB_ERR) InvalidateRect(h, &rr, FALSE);
    }
  }
  if (m == WM_MOUSELEAVE) {
    int old = scHoverRow;
    scHoverRow = -1;
    RECT rr{};
    if (old >= 0 && SendMessageW(h, LB_GETITEMRECT, old, (LPARAM)&rr) != LB_ERR) InvalidateRect(h, &rr, FALSE);
  }
  if (m == WM_LBUTTONDOWN || m == WM_LBUTTONDBLCLK) {
    LRESULT hit = SendMessageW(h, LB_ITEMFROMPOINT, 0, l);
    if (!HIWORD(hit) && LOWORD(hit) < shortcuts.size()) {
      int row = (int)LOWORD(hit);
      int px = (short)LOWORD(l);
      RECT rc{};
      GetClientRect(h, &rc);
      HWND parent = GetParent(h);
      settingsSC = row;
      draftSC = shortcuts[row];
      if (m == WM_LBUTTONDOWN && px <= 38) {
        if (settingsRecordingShortcut) { settingsRecordingShortcut = false; registerShortcuts(); }
        Shortcut next = shortcuts[row];
        next.enabled = !next.enabled;
        bool ok = applyShortcut(row, next);
        draftSC = shortcuts[row];
        if (ok) {
          settingsNotice = next.enabled
            ? (local(L"Đã bật ", L"Enabled ") + scAction(shortcuts[row]) + L" (" + shortcutComboText(shortcuts[row]) + L")")
            : (local(L"Đã tắt ", L"Disabled ") + scAction(shortcuts[row]));
        } else {
          settingsNotice = local(L"Phím tắt bị trùng hoặc hệ thống đang giữ", L"Shortcut conflicts or is reserved by Windows");
        }
        InvalidateRect(h, nullptr, FALSE);
        if (HWND btn = GetDlgItem(parent, S_SC_ENABLE)) InvalidateRect(btn, nullptr, FALSE);
        InvalidateRect(parent, nullptr, FALSE);
        refresh();
        return 0;
      }
      if (m == WM_LBUTTONDBLCLK || px >= rc.right - 134) {
        suspendShortcuts();
        settingsRecordingShortcut = true;
        settingsNotice = local(L"Nhấn tổ hợp phím mới cho ", L"Press new shortcut for ") + scAction(shortcuts[row]) + local(L" (Esc hủy)…", L" (Esc cancel)…");
        InvalidateRect(h, nullptr, FALSE);
        if (HWND rec = GetDlgItem(parent, S_SC_RECORD)) {
          SetWindowTextW(rec, local(L"Nhấn tổ hợp phím… (Esc hủy)", L"Press keys… (Esc cancel)"));
          InvalidateRect(rec, nullptr, FALSE);
        }
        InvalidateRect(parent, nullptr, FALSE);
        SetFocus(parent);
        return 0;
      }
      if (settingsRecordingShortcut) {
        settingsRecordingShortcut = false;
        registerShortcuts();
        if (HWND rec = GetDlgItem(parent, S_SC_RECORD)) {
          SetWindowTextW(rec, local(L"Ghi phím từ bàn phím…", L"Record from keyboard…"));
          InvalidateRect(rec, nullptr, FALSE);
        }
      }
      InvalidateRect(h, nullptr, FALSE);
      if (HWND btn = GetDlgItem(parent, S_SC_ENABLE)) InvalidateRect(btn, nullptr, FALSE);
      InvalidateRect(parent, nullptr, FALSE);
    }
    return 0;
  }
  if (m == WM_NCDESTROY) {
    wheelCarry = 0;
    scHoverRow = -1;
    RemoveWindowSubclass(h, shortcutListSubclass, 76);
  }
  return DefSubclassProc(h, m, w, l);
}

static wstring shortcutActionWithKey(const Shortcut& s) {
  return scAction(s) + L"   [" + (s.enabled ? shortcutLabel(s) : local(L"Đang tắt", L"Off")) + L"]";
}
static const wchar_t* settingsTitle(int i) {
  static const wchar_t* a[] = {L"General", L"Appearance", L"Sounds", L"Shortcuts", L"Privacy", L"Data", L"Updates", L"About"};
  if (i == 6) return local(L"Cập nhật", L"Updates");
  if (i == 7) return local(L"Giới thiệu & ứng dụng", L"About & apps");
  return tr(a[max(0, min(7, i))]);
}
static HWND settingChild(HWND h, const wchar_t* cls, const wstring& value, DWORD flags, int id, int x, int y, int w, int height) {
  HWND c = CreateWindowW(cls, value.c_str(), WS_CHILD | WS_VISIBLE | flags, x, y, w, height, h, (HMENU)(INT_PTR)id, GetModuleHandleW(nullptr), nullptr);
  if (c) SendMessageW(c, WM_SETFONT, (WPARAM)uiFont, TRUE);
  return c;
}
static HWND sb(HWND h, int id, const wstring& label, int x, int y, int w, int height = 34) {
  HWND c = settingChild(h, L"BUTTON", label, BS_OWNERDRAW | WS_TABSTOP, id, x, y, w, height);
  modernizeButton(c);
  return c;
}
static HWND sl(HWND h, const wstring& label, int x, int y, int w, int height = 26, bool head = false) {
  HWND c = settingChild(h, L"STATIC", label, SS_LEFT, 0, x, y, w, height);
  if (head) SendMessageW(c, WM_SETFONT, (WPARAM)settingsHead, TRUE);
  return c;
}
static const COLORREF accentOptions[] = {0, RGB(101, 153, 229), RGB(96, 180, 174), RGB(126, 185, 129), RGB(222, 163, 103), RGB(209, 135, 171), RGB(150, 155, 165)};
static const wchar_t* accentLabels[] = {L"Theme", L"Blue", L"Teal", L"Green", L"Orange", L"Pink", L"Gray"};
static const wchar_t* languages[] = {L"Tiếng Việt", L"English", L"简体中文", L"日本語", L"한국어", L"Русский", L"Español", L"Français"};
static const wchar_t* cueLabel(int j) {
  switch (j) {
    case 0: return tr(L"Copy sound");
    case 1: return tr(L"Paste shortcut sound");
    case 2: return tr(L"Direct paste sound");
    case 3: return local(L"Âm chọn tất cả (Ctrl+A)", L"Select all sound (Ctrl+A)");
    default: return local(L"Âm cắt (Ctrl+X)", L"Cut sound (Ctrl+X)");
  }
}
static bool* cueFlag(int j) { static bool* flags[] = {&soundCopy, &soundPaste, &soundDirect, &soundSelectAll, &soundCut}; return flags[j]; }
static const wchar_t* soundNames[] = {L"Minimal", L"Mechanical", L"Digital", L"Water", L"Bell", L"Wood", L"Glass", L"Bubble", L"Retro 8-bit", L"Soft Piano", L"Marimba", L"Crystal", L"Space", L"Zen", L"Typewriter", L"Camera", L"Rubber Pop", L"Cyber", L"Soft Chime", L"Bamboo", L"Starship Console", L"Warp Jump", L"Hologram", L"Alien Signal", L"Neon Grid", L"Arcade Coin", L"Pixel Quest", L"Combo Bonus", L"Tiny Robot", L"Synth Bass", L"Mechanical Keyboard", L"Film Shutter", L"Clockwork", L"Magnetic Snap", L"Ceramic Tap", L"Paper Fold", L"Rain on Glass", L"Deep Ocean", L"Bamboo Forest", L"Firefly", L"Velvet Rhodes", L"Kalimba", L"Harp Glissando", L"Music Box", L"Temple Bowl", L"Steel Tongue Drum", L"Luxury Chime", L"Magic Spark", L"Cartoon Bounce", L"Jelly Pop"};
static bool startAtLogin() {
  HKEY k;
  if (RegOpenKeyExW(HKEY_CURRENT_USER, L"Software\\Microsoft\\Windows\\CurrentVersion\\Run", 0, KEY_QUERY_VALUE, &k) != ERROR_SUCCESS) return false;
  bool ok = RegQueryValueExW(k, L"OpenClipboardPro", nullptr, nullptr, nullptr, nullptr) == ERROR_SUCCESS;
  RegCloseKey(k);
  return ok;
}
static bool setLogin(bool enable) {
  HKEY k;
  if (RegCreateKeyExW(HKEY_CURRENT_USER, L"Software\\Microsoft\\Windows\\CurrentVersion\\Run", 0, nullptr, 0, KEY_SET_VALUE, nullptr, &k, nullptr) != ERROR_SUCCESS) return false;
  LONG e;
  if (enable) {
    wchar_t exe[32768]{};
    DWORD n = GetModuleFileNameW(nullptr, exe, 32768);
    wstring value = L"\"" + wstring(exe, n) + L"\" --background";
    e = n && n < 32768 ? RegSetValueExW(k, L"OpenClipboardPro", 0, REG_SZ, (BYTE*)value.c_str(), (DWORD)((value.size() + 1) * sizeof(wchar_t))) : ERROR_INVALID_DATA;
  } else {
    e = RegDeleteValueW(k, L"OpenClipboardPro");
    if (e == ERROR_FILE_NOT_FOUND) e = ERROR_SUCCESS;
  }
  RegCloseKey(k);
  return e == ERROR_SUCCESS;
}
static void settingTip(HWND c, const wchar_t* text) {
  if (!settingsTips || !c) return;
  TOOLINFOW ti{};
  ti.cbSize = sizeof(ti);
  ti.uFlags = TTF_IDISHWND | TTF_SUBCLASS;
  ti.hwnd = GetParent(c);
  ti.uId = (UINT_PTR)c;
  ti.lpszText = (LPWSTR)text;
  SendMessageW(settingsTips, TTM_ADDTOOLW, 0, (LPARAM)&ti);
}

static bool isSettingsToggle(int id, bool& checkedOut) {
  if (id == S_PLAIN) { checkedOut = plain; return true; }
  if (id == S_CLICK) { checkedOut = singleClickPaste; return true; }
  if (id == S_START) { checkedOut = startAtLogin(); return true; }
  if (id == S_TOP) { checkedOut = keepOnTop; return true; }
  if (id == S_TRAY) { checkedOut = showTrayIcon; return true; }
  if (id == S_SOUND) { checkedOut = soundEnabled; return true; }
  if (id >= S_CUE && id < S_CUE + 5) { checkedOut = *cueFlag(id - S_CUE); return true; }
  if (id == S_SC_CTRL) { checkedOut = (draftSC.mods & MOD_CONTROL) != 0; return true; }
  if (id == S_SC_ALT) { checkedOut = (draftSC.mods & MOD_ALT) != 0; return true; }
  if (id == S_SC_SHIFT) { checkedOut = (draftSC.mods & MOD_SHIFT) != 0; return true; }
  if (id == S_SC_WIN) { checkedOut = (draftSC.mods & MOD_WIN) != 0; return true; }
  if (id == S_SC_ENABLE) { checkedOut = draftSC.enabled; return true; }
  if (id == S_PRIV_PAUSE) { checkedOut = paused; return true; }
  if (id == S_PRIV_SKIP_CREATIVE) { checkedOut = skipCreativeApps; return true; }
  if (id == S_PRIV_DEFER_CREATIVE) { checkedOut = deferCreativeCapture; return true; }
  if (id == S_PRIV_KEEP_VECTOR) { checkedOut = preserveCreativeVectors; return true; }
  if (id == S_AUTO_UPDATE) { checkedOut = automaticUpdates; return true; }
  return false;
}

static bool isSettingsDropdown(int id) {
  return id == S_LANG || id == S_LIMIT || id == S_SOUND_THEME || id == S_SC_ACTION || id == S_SC_KEY;
}

// Draw macOS OCPThemeGrid miniature window preview card
static void drawThemeModeCard(HDC dc, RECT rect, int modeIdx, bool active, bool hover) {
  bool light = (modeIdx == 0);
  bool amoled = (modeIdx == 2);
  bool sys = (modeIdx == 3);
  solid(dc, rect, baseColor());
  RECT outer = rect;
  InflateRect(&outer, -1, -1);
  if (active) alphaRect(dc, outer, accent(), 48, 12);
  else alphaRect(dc, outer, inkColor(), hover ? 24 : 13, 12);

  // Miniature window mockup inside the top portion of the card
  RECT mini{outer.left + 8, outer.top + 8, outer.right - 8, outer.bottom - 28};
  COLORREF mOuter = (light || sys) ? RGB(0xF0, 0xF0, 0xF2) : amoled ? RGB(0x00, 0x00, 0x00) : RGB(0x19, 0x1A, 0x1D);
  COLORREF mSide  = light ? RGB(0xE0, 0xE1, 0xE5) : amoled ? RGB(0x10, 0x10, 0x10) : RGB(0x29, 0x2A, 0x2E);
  COLORREF mBody  = light ? RGB(0xFF, 0xFF, 0xFF) : amoled ? RGB(0x08, 0x08, 0x08) : RGB(0x22, 0x23, 0x27);
  COLORREF mInk   = light ? RGB(0xBF, 0xC0, 0xC4) : RGB(0x62, 0x63, 0x69);
  alphaRect(dc, mini, mOuter, 255, 8);
  // 3 traffic-light dots
  alphaCircle(dc, mini.left + 9, mini.top + 7, 2, RGB(0xD4, 0x7C, 0x7E), 255);
  alphaCircle(dc, mini.left + 16, mini.top + 7, 2, RGB(0xD9, 0xB6, 0x6F), 255);
  alphaCircle(dc, mini.left + 23, mini.top + 7, 2, RGB(0x83, 0xAE, 0x86), 255);
  // Mini sidebar
  RECT side{mini.left + 5, mini.top + 14, mini.left + 32, mini.bottom - 5};
  alphaRect(dc, side, mSide, 255, 4);
  alphaRect(dc, {side.left + 4, side.top + 5, side.right - 4, side.top + 12}, accent(), 205, 3);
  for (int i = 0; i < 3; i++) {
    alphaRect(dc, {side.left + 4, side.top + 17 + i * 7, side.left + 18, side.top + 20 + i * 7}, mInk, 190, 2);
  }
  // Mini content area
  RECT body{side.right + 4, mini.top + 14, mini.right - 5, mini.bottom - 5};
  alphaRect(dc, body, mBody, 255, 4);
  alphaRect(dc, {body.left + 6, body.top + 6, min(body.right - 6, body.left + 38), body.top + 10}, mInk, 255, 2);
  alphaRect(dc, {body.left + 6, body.top + 15, body.right - 6, body.top + 29}, accent(), 52, 4);
  alphaRect(dc, {body.left + 12, body.top + 20, min(body.right - 12, body.left + 46), body.top + 24}, accent(), 255, 2);
  alphaRect(dc, {body.left + 6, body.top + 34, min(body.right - 6, body.left + 36), body.top + 44}, accent(), 255, 4);

  // Bottom label + green active checkmark
  const wchar_t* name = (modeIdx == 0) ? local(L"Sáng", L"Light") : (modeIdx == 1) ? local(L"Tối", L"Dark") : (modeIdx == 3) ? local(L"Hệ thống", L"System") : L"AMOLED";
  RECT labRect{outer.left + 6, outer.bottom - 24, outer.right - (active ? 22 : 6), outer.bottom - 4};
  textAt(dc, labRect, name, smallFont, active ? accent() : inkColor(), DT_CENTER | DT_VCENTER | DT_SINGLELINE | DT_NOPREFIX);
  if (active) {
    alphaCircle(dc, outer.right - 14, outer.bottom - 14, 6, RGB(72, 196, 114), 255);
    glyph(dc, outer.right - 14, outer.bottom - 14, 28, RGB(255, 255, 255), false, 0.42f);
  }
}

static void buildSettings(HWND h) {
  // Suppress all painting during child rebuild so switching pages/toggles has ZERO flicker!
  SendMessageW(h, WM_SETREDRAW, FALSE, 0);
  if (settingsTips) { DestroyWindow(settingsTips); settingsTips = nullptr; }
  for (HWND c = GetWindow(h, GW_CHILD); c;) {
    HWND next = GetWindow(c, GW_HWNDNEXT);
    DestroyWindow(c);
    c = next;
  }
  RECT r{};
  GetClientRect(h, &r);
  int width = r.right, height = r.bottom, x = 224, w = max(360, width - x - 20);
  settingsTips = CreateWindowExW(WS_EX_TOPMOST, TOOLTIPS_CLASSW, nullptr, WS_POPUP | TTS_ALWAYSTIP | TTS_NOPREFIX,
                                 CW_USEDEFAULT, CW_USEDEFAULT, CW_USEDEFAULT, CW_USEDEFAULT, h, nullptr, GetModuleHandleW(nullptr), nullptr);
  for (int i = 0; i < 8; i++) sb(h, S_NAV + i, settingsTitle(i), 12, 69 + i * 44, 192, 39);
  sb(h, S_DONE, tr(L"Done"), width - 104, 13, 86, 33);
  sl(h, settingsTitle(settingsPage), x, 70, w, 30, true);
  auto label = [&](const wstring& s, int y, int ht = 24) { sl(h, s, x + 4, y, w - 8, ht); };
  auto row = [&](int id, const wstring& s, int y) { sb(h, id, s, x, y, w, 34); };
  auto pair = [&](int id1, const wstring& a, int id2, const wstring& b, int y) { sb(h, id1, a, x, y, w / 2 - 4); sb(h, id2, b, x + w / 2 + 4, y, w / 2 - 4); };
  auto adjust = [&](int minus, int plus, const wstring& s, int y) { sl(h, s, x + 4, y + 4, w - 114); sb(h, minus, L"−", x + w - 98, y, 44, 30); sb(h, plus, L"+", x + w - 48, y, 44, 30); };

  if (settingsPage == 0) {
    label(tr(L"Language"), 108);
    row(S_LANG, languages[uiLanguage], 133);
    label(local(L"Giới hạn lịch sử (không tính ghim/yêu thích)", L"History limit (excluding pinned/favorites)"), 176);
    row(S_LIMIT, historyLimit ? to_wstring(historyLimit) : local(L"Không giới hạn cấu hình · giới hạn kỹ thuật 10.000", L"Unlimited · technical cap 10,000"), 201);
    row(S_PLAIN, local(L"Dán văn bản không định dạng", L"Paste text without formatting"), 246);
    row(S_CLICK, local(L"Bấm một lần để dán trực tiếp", L"Single click to paste directly"), 286);
    label(local(L"Bấm một lần để sao chép, bấm đúp để dán khi tùy chọn tắt.", L"Click once to copy, double-click to paste when disabled."), 325, 36);
    row(S_START, local(L"Khởi chạy cùng Windows", L"Launch at login"), 366);
    row(S_TOP, local(L"Luôn nằm trên các cửa sổ", L"Keep window on top"), 406);
    row(S_TRAY, local(L"Hiện icon khay hệ thống", L"Show tray icon"), 446);
    label(local(L"Ứng dụng vẫn chạy nền khi ẩn cửa sổ.", L"The app stays running when its window is hidden."), 486, 30);
  } else if (settingsPage == 1) {
    label(local(L"Chế độ hiển thị", L"Display mode"), 104);
    int modes[] = {0, 1, 3, 2};
    for (int j = 0; j < 4; j++) {
      int k = modes[j];
      sb(h, S_MODE + k, k == 0 ? local(L"Sáng", L"Light") : k == 1 ? local(L"Tối", L"Dark") : k == 3 ? local(L"Hệ thống", L"System") : L"AMOLED",
         x + j * w / 4, 128, w / 4 - 6, 98);
    }
    label(local(L"Màu nhấn", L"Accent color"), 234);
    for (int j = 0; j < 7; j++) { auto sw = sb(h, S_ACCENT + j, accentLabels[j], x + j * 36, 258, 32, 30); settingTip(sw, accentLabels[j]); }
    sb(h, S_ACCENT_CUSTOM, L"+", x + 7 * 36, 258, 32, 30);
    label(local(L"Màu ứng dụng", L"Application color"), 294);
    for (int j = 0; j < 16; j++) { int cell = w / 16; auto sw = sb(h, S_PALETTE + j + 4, paletteNames[j + 4], x + j * cell, 318, cell - 4, 30); settingTip(sw, paletteNames[j + 4]); }
    sb(h, S_APP_CUSTOM, local(L"Màu tùy chọn…", L"Custom color…"), x, 355, w / 2 - 5, 32);
    sb(h, S_RESET, local(L"Đặt lại", L"Reset"), x + w / 2 + 4, 355, w / 2 - 4, 32);
    pair(S_WALL, local(L"Chọn hình nền…", L"Choose wallpaper…"), S_WALL_REMOVE, local(L"Xóa hình nền", L"Remove wallpaper"), 394);
    adjust(S_WALL_MINUS, S_WALL_PLUS, local(L"Độ hiện hình nền: ", L"Wallpaper visibility: ") + to_wstring(wallpaperOpacity) + L"%", 436);
    adjust(S_FONT_MINUS, S_FONT_PLUS, local(L"Cỡ chữ: ", L"Text size: ") + to_wstring(textSize), 472);
    adjust(S_ROW_MINUS, S_ROW_PLUS, local(L"Chiều cao mục: ", L"Row height: ") + to_wstring(rowHeight), 508);
    adjust(S_OP_MINUS, S_OP_PLUS, local(L"Độ trong suốt: ", L"Window opacity: ") + to_wstring(windowOpacity) + L"%", 544);
  } else if (settingsPage == 2) {
    row(S_SOUND, tr(L"Enable sounds"), 108);
    label(tr(L"Sound theme"), 148);
    row(S_SOUND_THEME, soundNames[soundTheme], 172);
    adjust(S_VOL_MINUS, S_VOL_PLUS, wstring(tr(L"Sound volume")) + L": " + to_wstring(soundVolume) + L"%", 214);
    for (int j = 0; j < 5; j++) {
      sb(h, S_CUE + j, cueLabel(j), x, 254 + j * 40, w - 108);
      sb(h, S_SAMPLE + j, tr(L"Listen"), x + w - 100, 254 + j * 40, 100);
    }
    label(local(L"Âm tự tổng hợp ngoại tuyến; nhận biết phím tắt không xác nhận dán thành công.", L"Offline synthesized sounds; shortcut cues do not confirm paste completion."), 458, 38);
    row(S_SYSTEM_SOUND, local(L"Mở cài đặt âm thanh Windows", L"Open Windows sound settings"), 504);
  } else if (settingsPage == 3) {
    wstring scHead = to_wstring(shortcuts.size()) + local(L" phím tắt toàn cục (gồm Alt+A/C/V/X tùy chọn)", L" global shortcuts (incl. optional Alt+A/C/V/X)");
    sl(h, scHead, x + 4, 108, w - 154, 24);
    sb(h, S_SC_RESET, local(L"Mặc định tất cả", L"Reset all"), x + w - 144, 104, 144, 28);
    if (!shortcuts.empty()) {
      settingsSC = max(0, min((int)shortcuts.size() - 1, settingsSC));
      draftSC = shortcuts[settingsSC];
      HWND lb = settingChild(h, L"LISTBOX", L"", LBS_OWNERDRAWFIXED | LBS_HASSTRINGS | LBS_NOINTEGRALHEIGHT | WS_VSCROLL | WS_TABSTOP, S_SC_LIST, x, 140, w, 260);
      SendMessageW(lb, LB_SETITEMHEIGHT, 0, 40);
      SetWindowSubclass(lb, shortcutListSubclass, 76, 0);
      applyDarkScrollbar(lb);
      SendMessageW(lb, WM_SETREDRAW, FALSE, 0);
      for (const auto& sc : shortcuts) SendMessageW(lb, LB_ADDSTRING, 0, (LPARAM)scAction(sc).c_str());
      SendMessageW(lb, WM_SETREDRAW, TRUE, 0);
      if (settingsSC > 0) SendMessageW(lb, LB_SETTOPINDEX, max(0, settingsSC - 2), 0);
      wstring recLbl = settingsRecordingShortcut ? local(L"Nhấn tổ hợp phím… (Esc hủy)", L"Press keys… (Esc cancel)") : local(L"Ghi phím từ bàn phím…", L"Record from keyboard…");
      sb(h, S_SC_RECORD, recLbl, x, 408, w - 148, 34);
      sb(h, S_SC_ENABLE, local(L"Bật phím tắt", L"Enabled"), x + w - 140, 408, 140, 34);
      label(local(L"Tích ô vuông để bật/tắt nhanh (vd Alt+A/C/V/X). Bấm đúp dòng hoặc bấm vào ô phím để gán phím mới tự động lưu.",
                  L"Click the checkbox to toggle quickly (e.g. Alt+A/C/V/X). Double-click a row or click its key pill to record & save."), 448, 40);
    }
  } else if (settingsPage == 4) {
    if (privacyApps.empty()) scanPrivacyApps();
    row(S_PRIV_PAUSE, local(L"Tạm dừng ghi nhận & LAN", L"Pause capture & LAN"), 104);
    row(S_PRIV_SKIP_CREATIVE, local(L"Bỏ qua app đồ họa (Illustrator, Photoshop…)", L"Skip creative apps (Illustrator, Photoshop…)"), 140);
    row(S_PRIV_DEFER_CREATIVE, local(L"Chờ rời app / 1,8s mới chụp ảnh từ app đồ họa", L"Defer heavy image capture from creative apps"), 176);
    row(S_PRIV_KEEP_VECTOR, local(L"Lưu thêm định dạng vector gốc (PDF/AI)", L"Keep native vector formats (PDF/AI)"), 212);
    size_t exCount = parseExcludedList().size();
    wstring privHead = wstring(local(L"Loại trừ ứng dụng", L"Excluded applications")) + L" (" + to_wstring(exCount) + L")";
    sl(h, privHead, x + 4, 252, w - 216, 24);
    sb(h, S_PRIV_BROWSE, local(L"Chọn .exe…", L"Browse…"), x + w - 208, 248, 104, 28);
    sb(h, S_PRIV_REFRESH, local(L"Quét lại", L"Refresh"), x + w - 96, 248, 96, 28);
    HWND e = settingChild(h, L"EDIT", privacyFilter, WS_BORDER | ES_AUTOHSCROLL | WS_TABSTOP, S_EXCLUDED, x, 282, w - 168, 28);
    SendMessageW(e, EM_SETLIMITTEXT, 200, 0);
    SendMessageW(e, EM_SETCUEBANNER, TRUE, (LPARAM)local(L"Tìm ứng dụng hoặc nhập tên .exe…", L"Search apps or type .exe…"));
    sb(h, S_EXCLUDED_SAVE, local(L"Thêm", L"Add"), x + w - 160, 280, 76, 32);
    sb(h, S_PRIV_SAVE, local(L"Lưu", L"Save"), x + w - 76, 280, 76, 32);
    HWND lb = settingChild(h, L"LISTBOX", L"", LBS_OWNERDRAWFIXED | LBS_HASSTRINGS | LBS_NOINTEGRALHEIGHT | WS_VSCROLL | WS_TABSTOP, S_PRIV_LIST, x, 318, w, 160);
    SendMessageW(lb, LB_SETITEMHEIGHT, 0, 42);
    SetWindowSubclass(lb, privacyListSubclass, 75, 0);
    applyDarkScrollbar(lb);
    refreshPrivacyList(h);
    label(local(L"Mọi thay đổi đều tự lưu ngay (hoặc bấm Lưu). Dữ liệu riêng tư Windows và trình quản lý mật khẩu luôn được bảo vệ.",
                L"All changes auto-save immediately (or click Save). Windows privacy markers & password managers are always protected."), 486, 36);
    pair(S_BULK, local(L"Chọn nhiều mục xóa…", L"Bulk delete…"), S_CLEAR, local(L"Xóa lịch sử thường", L"Clear unpinned"), 528);
  } else if (settingsPage == 5) {
    label(local(L"Đồng bộ thiết bị", L"Device sync"), 108);
    row(S_LAN, livePaired ? local(L"Đã ghép đôi · Quản lý Wi-Fi / LAN", L"Paired · Manage Wi-Fi / LAN") : local(L"Ghép đôi Wi-Fi / LAN", L"Pair Wi-Fi / LAN"), 134);
    label(local(L"Mã hóa LAN v3 · Ghép đôi và giới hạn tệp trong cửa sổ LAN.", L"LAN v3 encryption · Pairing and file limits in LAN settings."), 176, 44);
    label(local(L"Sao lưu cục bộ", L"Local backup"), 234, 24);
    pair(S_BACKUP_EXPORT, tr(L"Export backup"), S_BACKUP_IMPORT, tr(L"Import backup"), 262);
    label(local(L"Bản sao lưu DPAPI chỉ khôi phục bằng cùng tài khoản Windows.", L"DPAPI backup restores on the same Windows account."), 304, 46);
    row(S_DATA_DIR, local(L"Mở thư mục dữ liệu", L"Open data folder"), 364);
    label(local(L"Quản lý trên điện thoại qua QR", L"Phone clipboard manager via QR"), 414, 24);
    row(S_PHONE_INFO, local(L"Mở quản lý qua QR · Nội bộ & Internet", L"Open QR manager · Local & Internet"), 442);
    label(local(L"Chia sẻ văn bản, ảnh, tệp và thư mục qua mạng nội bộ hoặc Cloudflare HTTPS.", L"Share text, images, files and folders over local LAN or Cloudflare HTTPS."), 484, 44);
  } else if (settingsPage == 6) {
    label(L"Open Clipboard Pro v" OCP_VERSION, 108);
    label(L"Build " OCP_BUILD, 138);
    pair(S_UPDATE_CHECK, local(L"Quét bản Stable mới nhất", L"Scan latest Stable"), S_UPDATE_CHECK_LAB, local(L"Quét bản Lab mới nhất", L"Scan latest Lab"), 178);
    row(S_RELEASES, local(L"Mở trang phát hành GitHub", L"Open GitHub releases"), 222);
    row(S_AUTO_UPDATE, local(L"Tự động kiểm tra khi ứng dụng đang chạy nền", L"Automatically check while in the background"), 264);
    label(local(L"Cả bản Lab và Stable đều hỗ trợ quét và cài bản Lab mới nhất (install/windows-preview.ps1) hoặc bản Stable mới nhất (install/windows.ps1) kèm xác minh SHA-256.", L"Both Lab and Stable builds can scan and install the latest Lab (install/windows-preview.ps1) or latest Stable (install/windows.ps1) with SHA-256 verification."), 310, 84);
  } else {
    label(L"Open Clipboard Pro", 108, 26);
    label(L"Trisanghy · MIT · Native Win32 / C++", 138);
    label(L"v" OCP_VERSION L" · build " OCP_BUILD, 168);
    pair(S_REPO, L"GitHub", S_LICENSE, local(L"Giấy phép", L"License"), 208);
    label(local(L"Ứng dụng trong hệ sinh thái", L"Ecosystem apps"), 262, 24);
    for (size_t j = 0; j < sizeof(ocpDiscoverApps) / sizeof(ocpDiscoverApps[0]); j++)
      row(2300 + (int)j, ocpDiscoverApps[j].name, 294 + (int)j * 40);
  }
  if (!settingsNotice.empty()) sl(h, settingsNotice, x + 4, height - 38, w - 8, 24);
  SendMessageW(h, WM_SETREDRAW, TRUE, 0);
  RedrawWindow(h, nullptr, nullptr, RDW_INVALIDATE | RDW_ERASE | RDW_ALLCHILDREN | RDW_UPDATENOW);
}

static bool modifyColor(HWND h, bool app) {
  static COLORREF custom[16]{};
  CHOOSECOLORW c{};
  c.lStructSize = sizeof(c);
  c.hwndOwner = h;
  c.rgbResult = app ? appCustom : accent();
  c.lpCustColors = custom;
  c.Flags = CC_RGBINIT | CC_FULLOPEN;
  if (!ChooseColorW(&c)) return false;
  if (app) { appCustom = c.rgbResult; theme = 20; }
  else customAccent = c.rgbResult;
  return true;
}
static void settingsPersist(HWND h, bool rebuild = true) {
  writePrefs();
  writeVisualPrefs();
  applyPrefs();
  if (rebuild) buildSettings(h);
  else RedrawWindow(h, nullptr, nullptr, RDW_INVALIDATE | RDW_ALLCHILDREN);
}

static LRESULT CALLBACK settingsProc(HWND h, UINT m, WPARAM w, LPARAM l) {
  switch (m) {
    case WM_CREATE:
      settingsWindow = h;
      applyBorderless(h);
      if (!settingsHead)
        settingsHead = CreateFontW(-19, 0, 0, 0, FW_SEMIBOLD, FALSE, FALSE, FALSE, DEFAULT_CHARSET,
                                   OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, ANTIALIASED_QUALITY, DEFAULT_PITCH, L"Segoe UI");
      if (!shortcuts.empty()) draftSC = shortcuts[0];
      buildSettings(h);
      return 0;
    case WM_NCCALCSIZE:
    case WM_NCPAINT: return 0;
    case WM_NCACTIVATE: return TRUE;
    case WM_NCHITTEST: {
      POINT p{(short)LOWORD(l), (short)HIWORD(l)};
      ScreenToClient(h, &p);
      if (p.y < 58 && p.x < 660) return HTCAPTION;
      return HTCLIENT;
    }
    case WM_ERASEBKGND: return 1;
    case WM_PRINTCLIENT:
    case WM_PAINT: {
      PAINTSTRUCT ps{};
      HDC screenDC = (m == WM_PRINTCLIENT) ? (HDC)w : BeginPaint(h, &ps);
      RECT r{};
      GetClientRect(h, &r);
      {
        DoubleBuf db(screenDC, r);
        HDC dc = db.dc();
        solid(dc, r, baseColor());
        solid(dc, {0, 59, 212, r.bottom - 42}, blendColor(baseColor(), panelColor(), 0.35));
        solid(dc, {212, 59, 213, r.bottom - 42}, blendColor(baseColor(), inkColor(), 0.10));
        glyph(dc, 28, 30, 9, accent());
        textAt(dc, {49, 10, r.right - 130, 49}, tr(L"Settings"), settingsHead, inkColor());
        solid(dc, {0, 58, r.right, 59}, blendColor(baseColor(), inkColor(), 0.10));
        solid(dc, {0, r.bottom - 42, r.right, r.bottom - 41}, blendColor(baseColor(), inkColor(), 0.10));
        textAt(dc, {16, r.bottom - 38, r.right - 16, r.bottom - 8},
               L"Open Clipboard Pro v" OCP_VERSION L" · build " OCP_BUILD L" • Native Windows", smallFont, muted());
      }
      if (m == WM_PAINT) EndPaint(h, &ps);
      return 0;
    }
    case WM_CTLCOLORSTATIC: {
      SetTextColor((HDC)w, inkColor());
      SetBkColor((HDC)w, baseColor());
      return (LRESULT)baseBrush;
    }
    case WM_CTLCOLOREDIT: {
      SetTextColor((HDC)w, inkColor());
      SetBkColor((HDC)w, panelColor());
      return (LRESULT)panelBrush;
    }
    case WM_CTLCOLORLISTBOX: {
      SetTextColor((HDC)w, inkColor());
      SetBkColor((HDC)w, baseColor());
      return (LRESULT)baseBrush;
    }
    case WM_APP + 30: {
      if (!settingsRecordingShortcut) return 0;
      UINT k = (UINT)w;
      if (k == VK_CONTROL || k == VK_SHIFT || k == VK_MENU || k == VK_LWIN || k == VK_RWIN) return 0;
      UINT mods = 0;
      if (GetKeyState(VK_CONTROL) < 0) mods |= MOD_CONTROL;
      if (GetKeyState(VK_MENU) < 0) mods |= MOD_ALT;
      if (GetKeyState(VK_SHIFT) < 0) mods |= MOD_SHIFT;
      if (GetKeyState(VK_LWIN) < 0 || GetKeyState(VK_RWIN) < 0) mods |= MOD_WIN;
      if (k == VK_ESCAPE && !mods) {
        settingsRecordingShortcut = false;
        registerShortcuts();
        settingsNotice = local(L"Đã hủy ghi phím", L"Recording cancelled");
        buildSettings(h);
        return 0;
      }
      if (settingsSC >= 0 && (size_t)settingsSC < shortcuts.size()) {
        Shortcut cand{shortcuts[settingsSC].id, mods, k, true};
        if (validShortcut(cand)) {
          settingsRecordingShortcut = false;
          bool ok = applyShortcut(settingsSC, cand);
          if (!ok) registerShortcuts();
          draftSC = shortcuts[settingsSC];
          settingsNotice = ok
            ? (local(L"Đã lưu ", L"Saved ") + scAction(shortcuts[settingsSC]) + L": " + shortcutComboText(shortcuts[settingsSC]))
            : local(L"Phím tắt bị trùng hoặc Windows đang giữ; giữ phím cũ", L"Conflict or reserved by Windows; old shortcut kept");
          settingsPersist(h, true);
        } else {
          settingsNotice = local(L"Cần Ctrl/Alt/Win hoặc phím F (và khác Ctrl+A/C/V/X)", L"Use Ctrl/Alt/Win or F-key (not raw Ctrl+A/C/V/X)");
          InvalidateRect(h, nullptr, FALSE);
        }
      }
      return 0;
    }
    case WM_DRAWITEM: {
      auto* d = (DRAWITEMSTRUCT*)l;
      int id = d->CtlID;
      RECT r = d->rcItem;
      DoubleBuf db(d->hDC, r);
      HDC dc = db.dc();
      RECT rect{0, 0, r.right - r.left, r.bottom - r.top};

      if (id == S_SC_LIST) {
        solid(dc, rect, baseColor());
        if (d->itemID == (UINT)-1 || d->itemID >= shortcuts.size()) return TRUE;
        const auto& sc = shortcuts[d->itemID];
        bool sel = ((int)d->itemID == settingsSC);
        bool hov = ((int)d->itemID == scHoverRow);
        bool rec = (sel && settingsRecordingShortcut);
        RECT card{0, 2, rect.right - 2, rect.bottom - 2};
        if (rec) alphaRect(dc, card, accent(), 64, 9);
        else if (sel) alphaRect(dc, card, accent(), 34, 9);
        else alphaRect(dc, card, panelColor(), hov ? 255 : 220, 9);
        if (hov && !rec) alphaRect(dc, card, accent(), 18, 9);
        int mid = (card.top + card.bottom) / 2;
        RECT box{card.left + 10, mid - 9, card.left + 28, mid + 9};
        if (sc.enabled) {
          alphaRect(dc, box, accent(), 78, 5);
          glyph(dc, box.left + 9, box.top + 9, 28, accent(), false, 0.56f);
        } else {
          alphaRect(dc, box, inkColor(), 24, 5);
        }
        int pillW = 122;
        RECT pill{card.right - pillW - 8, mid - 12, card.right - 8, mid + 12};
        if (rec) {
          alphaRect(dc, pill, accent(), 220, 7);
          textAt(dc, pill, local(L"Nhấn phím…", L"Press keys…"), smallFont, RGB(20, 22, 28),
                 DT_CENTER | DT_VCENTER | DT_SINGLELINE | DT_NOPREFIX);
        } else {
          alphaRect(dc, pill, sc.enabled ? accent() : inkColor(), sc.enabled ? 36 : 16, 7);
          textAt(dc, pill, shortcutComboText(sc), smallFont, sc.enabled ? inkColor() : muted(),
                 DT_CENTER | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS | DT_NOPREFIX);
        }
        textAt(dc, {card.left + 38, card.top, pill.left - 8, card.bottom}, scAction(sc), uiFont,
               sc.enabled ? inkColor() : muted(), DT_LEFT | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS | DT_NOPREFIX);
        return TRUE;
      }

      if (id == S_PRIV_LIST) {
        solid(dc, rect, baseColor());
        if (d->itemID == (UINT)-1 || d->itemID >= privacyVisible.size()) return TRUE;
        const auto& app = privacyApps[privacyVisible[d->itemID]];
        bool hov = ((int)d->itemID == privacyHoverRow);
        RECT card{0, 2, rect.right - 2, rect.bottom - 2};
        if (app.excluded) alphaRect(dc, card, accent(), 36, 9);
        else alphaRect(dc, card, panelColor(), hov ? 255 : 225, 9);
        if (hov) alphaRect(dc, card, accent(), 18, 9);
        int mid = (card.top + card.bottom) / 2;
        RECT box{card.left + 10, mid - 9, card.left + 28, mid + 9};
        if (app.excluded) {
          alphaRect(dc, box, accent(), 72, 5);
          glyph(dc, box.left + 9, box.top + 9, 28, accent(), false, 0.56f);
        } else {
          alphaRect(dc, box, inkColor(), 24, 5);
        }
        int iconX = card.left + 36;
        int iconY = mid - 10;
        if (app.icon) {
          DrawIconEx(dc, iconX, iconY, app.icon, 20, 20, 0, nullptr, DI_NORMAL);
        } else {
          RECT ib{iconX, iconY, iconX + 20, iconY + 20};
          alphaRect(dc, ib, inkColor(), 20, 6);
          glyph(dc, iconX + 10, mid, 35, muted(), false, 0.52f);
        }
        if (app.running) {
          alphaCircle(dc, iconX + 18, iconY + 18, 4, panelColor(), 255);
          alphaCircle(dc, iconX + 18, iconY + 18, 3, RGB(86, 204, 126), 255);
        }
        int nameLeft = iconX + 28;
        int exeW = min(160, max(86, (int)(card.right - card.left) / 3));
        textAt(dc, {nameLeft, card.top, card.right - exeW - 10, card.bottom}, app.label, uiFont, inkColor(),
               DT_LEFT | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS | DT_NOPREFIX);
        textAt(dc, {card.right - exeW - 6, card.top, card.right - 10, card.bottom}, app.exe, smallFont, muted(),
               DT_RIGHT | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS | DT_NOPREFIX);
        return TRUE;
      }

      bool nav = (id >= S_NAV && id < S_NAV + 8);
      bool active = nav && (id == S_NAV + settingsPage);
      bool hover = (hoveredButton == d->hwndItem);
      bool down = (d->itemState & ODS_SELECTED) != 0;
      COLORREF bg = nav ? blendColor(baseColor(), panelColor(), 0.35) : baseColor();

      if (id >= S_MODE && id < S_MODE + 4) {
        int n = id - S_MODE;
        drawThemeModeCard(dc, rect, n, theme == n, hover);
        return TRUE;
      }
      if (id >= S_PALETTE + 4 && id < S_PALETTE + 20) {
        int n = id - S_PALETTE;
        solid(dc, rect, bg);
        int cx = rect.right / 2, cy = rect.bottom / 2;
        if (theme == n) alphaCircle(dc, cx, cy, 12, rgbhex(palettes[n].accent), 56);
        alphaCircle(dc, cx, cy, 9, rgbhex(palettes[n].accent), 255);
        if (theme == n) glyph(dc, cx, cy, 28, RGB(20, 22, 28), false, 0.48f);
        return TRUE;
      }
      if (id >= S_ACCENT && id < S_ACCENT + 7) {
        int i = id - S_ACCENT;
        COLORREF col = i ? accentOptions[i] : rgbhex(palettes[paletteIndex()].accent);
        bool isAct = (i && customAccent == col) || (!i && customAccent == 0xFFFFFFFF);
        solid(dc, rect, bg);
        int cx = rect.right / 2, cy = rect.bottom / 2;
        if (isAct) alphaCircle(dc, cx, cy, 13, col, 56);
        alphaCircle(dc, cx, cy, 9, col, 255);
        if (isAct) glyph(dc, cx, cy, 28, RGB(20, 22, 28), false, 0.48f);
        return TRUE;
      }

      solid(dc, rect, bg);
      RECT q = rect;
      InflateRect(&q, -1, -1);

      // macOS OCPFlatToggle rounded checkbox row
      bool checked = false;
      if (isSettingsToggle(id, checked)) {
        alphaRect(dc, q, panelColor(), (hover || down) ? 255 : 220, 9);
        if (hover || down) alphaRect(dc, q, accent(), down ? 32 : 16, 9);
        RECT box{q.left + 10, (q.top + q.bottom) / 2 - 9, q.left + 28, (q.top + q.bottom) / 2 + 9};
        if (checked) {
          alphaRect(dc, box, blendColor(panelColor(), inkColor(), lightTheme() ? 0.14 : 0.22), 255, 5);
          glyph(dc, box.left + 9, box.top + 9, 28, inkColor(), false, 0.56f);
        } else {
          alphaRect(dc, box, inkColor(), 20, 5);
        }
        RECT trRect{q.left + 36, q.top, q.right - 10, q.bottom};
        textAt(dc, trRect, input(d->hwndItem), uiFont, inkColor(), DT_SINGLELINE | DT_VCENTER | DT_END_ELLIPSIS | DT_NOPREFIX);
        return TRUE;
      }

      bool primary = (id == S_DONE || id == S_SC_SAVE || (id == S_SC_RECORD && settingsRecordingShortcut) || id == S_PRIV_SAVE);
      bool centerText = (id == S_DONE || id == S_ACCENT_CUSTOM || id == S_WALL_MINUS || id == S_WALL_PLUS ||
                         id == S_FONT_MINUS || id == S_FONT_PLUS || id == S_ROW_MINUS || id == S_ROW_PLUS ||
                         id == S_OP_MINUS || id == S_OP_PLUS || id == S_VOL_MINUS || id == S_VOL_PLUS ||
                         id == S_PRIV_REFRESH || id == S_EXCLUDED_SAVE || id == S_PRIV_SAVE ||
                         (id >= S_SAMPLE && id < S_SAMPLE + 5));
      COLORREF elev = blendColor(panelColor(), inkColor(), lightTheme() ? 0.08 : 0.14);
      if (nav) {
        if (active) alphaRect(dc, q, elev, 255, 8);
        else if (hover || down) alphaRect(dc, q, inkColor(), down ? 26 : 14, 8);
        static const int navGlyphs[] = {37, 14, 38, 39, 40, 30, 42, 41};
        COLORREF fg = inkColor();
        glyph(dc, 22, (rect.top + rect.bottom) / 2, navGlyphs[id - S_NAV], active ? fg : muted(), false, 0.78f);
        textAt(dc, {42, 0, rect.right - 8, rect.bottom}, input(d->hwndItem), uiFont, fg, DT_SINGLELINE | DT_VCENTER | DT_END_ELLIPSIS | DT_NOPREFIX);
        return TRUE;
      }

      if (primary) {
        alphaRect(dc, q, elev, 255, 8);
        if (hover || down) alphaRect(dc, q, inkColor(), down ? 28 : 16, 8);
      } else {
        alphaRect(dc, q, panelColor(), 255, 8);
        if (hover || down) alphaRect(dc, q, inkColor(), down ? 26 : 14, 8);
      }
      COLORREF fg = inkColor();
      wstring t = input(d->hwndItem);
      if (centerText) {
        textAt(dc, q, t, uiFont, fg, DT_CENTER | DT_SINGLELINE | DT_VCENTER | DT_END_ELLIPSIS | DT_NOPREFIX);
      } else {
        RECT trRect{q.left + 12, q.top, q.right - (isSettingsDropdown(id) ? 26 : 10), q.bottom};
        textAt(dc, trRect, t, uiFont, fg, DT_LEFT | DT_SINGLELINE | DT_VCENTER | DT_END_ELLIPSIS | DT_NOPREFIX);
        if (isSettingsDropdown(id)) glyph(dc, q.right - 14, (q.top + q.bottom) / 2, 43, accent(), false, 0.60f);
      }
      return TRUE;
    }
    case WM_COMMAND: {
      int id = LOWORD(w), code = HIWORD(w);
      if (id == S_DONE) { DestroyWindow(h); return 0; }
      if (id >= S_NAV && id < S_NAV + 8) {
        int nextPage = id - S_NAV;
        if (nextPage == settingsPage) return 0;
        if (settingsRecordingShortcut) { settingsRecordingShortcut = false; registerShortcuts(); }
        settingsPage = nextPage;
        settingsNotice.clear();
        if (settingsPage == 3 && !shortcuts.empty()) { settingsSC = 0; draftSC = shortcuts[0]; }
        if (settingsPage == 4) {
          privacyFilter.clear();
          if (privacyApps.empty()) {
            scanPrivacyApps();
          } else {
            auto ex = parseExcludedList();
            for (auto& a : privacyApps) {
              wstring lo = a.exe;
              for (auto& ch : lo) ch = (wchar_t)towlower(ch);
              a.excluded = find(ex.begin(), ex.end(), lo) != ex.end();
            }
          }
        }
        buildSettings(h);
        return 0;
      }
      if (id == S_EXCLUDED && code == EN_CHANGE) {
        privacyFilter = input(GetDlgItem(h, S_EXCLUDED));
        refreshPrivacyList(h);
        return 0;
      }
      if (id == S_LANG) {
        vector<wstring> a(begin(languages), end(languages));
        int n = choice(h, GetDlgItem(h, id), a, uiLanguage);
        if (n >= 0) { uiLanguage = n; vietnamese = (n == 0); settingsPersist(h, true); }
        return 0;
      }
      if (id == S_LIMIT) {
        vector<wstring> a = {L"100", L"1,000", L"5,000", L"10,000", local(L"Không giới hạn", L"Unlimited"), local(L"Tùy chỉnh…", L"Custom…")};
        int n = choice(h, GetDlgItem(h, id), a);
        int values[] = {100, 1000, 5000, 10000, 0};
        if (n >= 0 && n < 5) { historyLimit = values[n]; settingsPersist(h, true); }
        else if (n == 5 && promptCustomHistoryLimit(h)) { historyLimit = customLimitValue; settingsPersist(h, true); }
        return 0;
      }
      if (id == S_PLAIN) { plain = !plain; settingsPersist(h, false); return 0; }
      if (id == S_CLICK) { singleClickPaste = !singleClickPaste; settingsPersist(h, false); return 0; }
      if (id == S_START) { settingsNotice = setLogin(!startAtLogin()) ? local(L"Đã lưu", L"Saved") : local(L"Không cập nhật được khởi động", L"Could not update startup"); settingsPersist(h, true); return 0; }
      if (id == S_TOP) { keepOnTop = !keepOnTop; settingsPersist(h, false); return 0; }
      if (id == S_TRAY) { setTrayVisibility(!showTrayIcon); settingsPersist(h, false); return 0; }
      if (id >= S_MODE && id < S_MODE + 4) { theme = id - S_MODE; settingsPersist(h, false); return 0; }
      if (id >= S_PALETTE + 4 && id < S_PALETTE + 20) { theme = id - S_PALETTE; settingsPersist(h, false); return 0; }
      if (id >= S_ACCENT && id < S_ACCENT + 7) { customAccent = (id == S_ACCENT) ? 0xFFFFFFFF : accentOptions[id - S_ACCENT]; settingsPersist(h, false); return 0; }
      if (id == S_ACCENT_CUSTOM || id == S_APP_CUSTOM) { if (modifyColor(h, id == S_APP_CUSTOM)) settingsPersist(h, false); return 0; }
      if (id == S_RESET) { theme = 3; customAccent = 0xFFFFFFFF; settingsPersist(h, false); return 0; }
      if (id == S_WALL) { chooseWallpaper(); SetForegroundWindow(h); settingsPersist(h, false); return 0; }
      if (id == S_WALL_REMOVE) { removeWallpaper(); settingsPersist(h, false); return 0; }
      if (id == S_WALL_MINUS || id == S_WALL_PLUS) { wallpaperOpacity = max(0, min(65, wallpaperOpacity + (id == S_WALL_PLUS ? 5 : -5))); settingsPersist(h, true); return 0; }
      if (id == S_FONT_MINUS || id == S_FONT_PLUS) { textSize = max(11, min(20, textSize + (id == S_FONT_PLUS ? 1 : -1))); settingsPersist(h, true); return 0; }
      if (id == S_ROW_MINUS || id == S_ROW_PLUS) { rowHeight = max(52, min(110, rowHeight + (id == S_ROW_PLUS ? 2 : -2))); settingsPersist(h, true); return 0; }
      if (id == S_OP_MINUS || id == S_OP_PLUS) { windowOpacity = max(60, min(100, windowOpacity + (id == S_OP_PLUS ? 5 : -5))); settingsPersist(h, true); return 0; }
      if (id == S_SOUND) { soundEnabled = !soundEnabled; if (!soundEnabled) PlaySoundW(nullptr, nullptr, 0); configurePasteHook(); settingsPersist(h, false); return 0; }
      if (id == S_SOUND_THEME) {
        vector<wstring> a(begin(soundNames), end(soundNames));
        int n = choice(h, GetDlgItem(h, id), a, soundTheme);
        if (n >= 0) { soundTheme = n; settingsPersist(h, true); }
        return 0;
      }
      if (id == S_VOL_PLUS || id == S_VOL_MINUS) { soundVolume = max(0, min(100, soundVolume + (id == S_VOL_PLUS ? 5 : -5))); settingsPersist(h, true); return 0; }
      if (id >= S_CUE && id < S_CUE + 5) { *cueFlag(id - S_CUE) = !*cueFlag(id - S_CUE); configurePasteHook(); settingsPersist(h, false); return 0; }
      if (id >= S_SAMPLE && id < S_SAMPLE + 5) { playCue(id - S_SAMPLE, true); return 0; }
      if (id == S_SYSTEM_SOUND) { ShellExecuteW(h, L"open", L"control.exe", L"mmsys.cpl,,2", nullptr, SW_SHOWNORMAL); return 0; }
      if (id == S_SC_ACTION) {
        if (settingsRecordingShortcut) { settingsRecordingShortcut = false; registerShortcuts(); }
        vector<wstring> a;
        for (auto& sc : shortcuts) a.push_back(shortcutActionWithKey(sc));
        int n = choice(h, GetDlgItem(h, id), a, settingsSC);
        if (n >= 0) { settingsSC = n; draftSC = shortcuts[n]; buildSettings(h); }
        return 0;
      }
      if (id == S_SC_KEY) {
        if (settingsRecordingShortcut) { settingsRecordingShortcut = false; registerShortcuts(); }
        auto keys = shortcutKeys();
        vector<wstring> a;
        for (auto k : keys) a.push_back(keyName(k));
        int n = choice(h, GetDlgItem(h, id), a);
        if (n >= 0) { draftSC.key = keys[n]; buildSettings(h); }
        return 0;
      }
      if (id >= S_SC_CTRL && id <= S_SC_WIN) {
        UINT mods[] = {MOD_CONTROL, MOD_ALT, MOD_SHIFT, MOD_WIN};
        draftSC.mods ^= mods[id - S_SC_CTRL];
        InvalidateRect(GetDlgItem(h, id), nullptr, FALSE);
        return 0;
      }
      if (id == S_SC_ENABLE && settingsSC >= 0 && (size_t)settingsSC < shortcuts.size()) {
        if (settingsRecordingShortcut) { settingsRecordingShortcut = false; registerShortcuts(); }
        Shortcut next = shortcuts[settingsSC];
        next.enabled = !next.enabled;
        bool ok = applyShortcut(settingsSC, next);
        draftSC = shortcuts[settingsSC];
        settingsNotice = ok
          ? (next.enabled ? (local(L"Đã bật ", L"Enabled ") + scAction(shortcuts[settingsSC])) : (local(L"Đã tắt ", L"Disabled ") + scAction(shortcuts[settingsSC])))
          : local(L"Phím tắt bị trùng hoặc Windows đang giữ", L"Shortcut conflicts or is reserved by Windows");
        if (HWND lb = GetDlgItem(h, S_SC_LIST)) InvalidateRect(lb, nullptr, FALSE);
        InvalidateRect(GetDlgItem(h, id), nullptr, FALSE);
        InvalidateRect(h, nullptr, FALSE);
        refresh();
        return 0;
      }
      if (id == S_SC_SAVE) {
        if (settingsRecordingShortcut) { settingsRecordingShortcut = false; registerShortcuts(); }
        bool ok = applyShortcut(settingsSC, draftSC);
        settingsNotice = ok ? local(L"Đã lưu phím tắt", L"Shortcut saved") : local(L"Trùng, không hợp lệ hoặc bị Windows giữ; giữ phím cũ", L"Conflict, invalid, or unavailable; old shortcut kept");
        draftSC = shortcuts[settingsSC];
        settingsPersist(h, true);
        return 0;
      }
      if (id == S_SC_RECORD) {
        if (settingsRecordingShortcut) {
          settingsRecordingShortcut = false;
          registerShortcuts();
          settingsNotice.clear();
        } else {
          suspendShortcuts();
          settingsRecordingShortcut = true;
          settingsNotice = local(L"Nhấn tổ hợp phím mong muốn (Esc để hủy)…", L"Press desired key combo (Esc to cancel)…");
        }
        buildSettings(h);
        SetFocus(h);
        return 0;
      }
      if (id == S_SC_RESET) {
        if (settingsRecordingShortcut) { settingsRecordingShortcut = false; registerShortcuts(); }
        if (MessageBoxW(h, local(L"Khôi phục toàn bộ phím tắt?", L"Reset all shortcuts?"), L"Open Clipboard Pro", MB_YESNO | MB_ICONQUESTION) != IDYES) return 0;
        auto old = shortcuts;
        shortcuts = defaultShortcuts();
        if (!registerShortcuts()) { shortcuts = old; registerShortcuts(); settingsNotice = local(L"Không thể cấp phím tắt", L"Shortcut unavailable"); }
        else saveShortcuts();
        draftSC = shortcuts[settingsSC];
        settingsPersist(h, true);
        return 0;
      }
      if (id == S_PRIV_PAUSE) { SendMessageW(window, WM_COMMAND, PAUSE, 0); InvalidateRect(GetDlgItem(h, id), nullptr, FALSE); return 0; }
      if (id == S_PRIV_SKIP_CREATIVE) { skipCreativeApps = !skipCreativeApps; writeVisualPrefs(); settingsNotice = local(L"Đã lưu thiết lập app đồ họa", L"Saved creative app setting"); buildSettings(h); return 0; }
      if (id == S_PRIV_DEFER_CREATIVE) { deferCreativeCapture = !deferCreativeCapture; writeVisualPrefs(); settingsNotice = local(L"Đã lưu chế độ chờ chụp đồ họa", L"Saved deferred capture setting"); buildSettings(h); return 0; }
      if (id == S_PRIV_KEEP_VECTOR) { preserveCreativeVectors = !preserveCreativeVectors; writeVisualPrefs(); settingsNotice = local(L"Đã lưu tùy chọn định dạng vector", L"Saved native vector setting"); buildSettings(h); return 0; }
      if (id == S_PRIV_BROWSE) {
        wchar_t fileBuf[MAX_PATH]{};
        OPENFILENAMEW ofn{};
        ofn.lStructSize = sizeof(ofn);
        ofn.hwndOwner = h;
        ofn.lpstrFilter = L"Applications (*.exe)\0*.exe\0All Files (*.*)\0*.*\0";
        ofn.lpstrFile = fileBuf;
        ofn.nMaxFile = MAX_PATH;
        ofn.Flags = OFN_FILEMUSTEXIST | OFN_PATHMUSTEXIST | OFN_HIDEREADONLY;
        if (GetOpenFileNameW(&ofn) && fileBuf[0]) {
          wstring full(fileBuf);
          size_t slash = full.find_last_of(L"\\/");
          wstring exe = (slash != wstring::npos) ? full.substr(slash + 1) : full;
          if (!exe.empty()) {
            auto items = parseExcludedList();
            wstring lo = lower(exe);
            if (none_of(items.begin(), items.end(), [&](const wstring& x) { return lower(x) == lo; })) {
              items.push_back(exe);
              saveExcludedList(items);
            }
            privacyFilter.clear();
            scanPrivacyApps();
            for (auto& a : privacyApps) {
              if (lower(a.exe) == lo && a.fullPath.empty()) {
                a.fullPath = full;
                a.icon = extractAppIcon(full);
              }
            }
            settingsNotice = local(L"Đã thêm ", L"Added ") + exe;
            buildSettings(h);
          }
        }
        return 0;
      }
      if (id == S_PRIV_REFRESH) {
        scanPrivacyApps();
        settingsNotice = local(L"Đã quét lại danh sách ứng dụng", L"App list refreshed");
        buildSettings(h);
        return 0;
      }
      if (id == S_EXCLUDED_SAVE || id == S_PRIV_SAVE) {
        wstring raw = input(GetDlgItem(h, S_EXCLUDED));
        size_t a = raw.find_first_not_of(L" \t\r\n"), b = raw.find_last_not_of(L" \t\r\n");
        wstring addedTok;
        if (a != wstring::npos) {
          wstring tok = raw.substr(a, b - a + 1);
          if (tok.find(L'.') == wstring::npos) tok += L".exe";
          auto items = parseExcludedList();
          wstring lo = lower(tok);
          if (none_of(items.begin(), items.end(), [&](const wstring& x) { return lower(x) == lo; })) {
            items.push_back(tok);
            saveExcludedList(items);
            addedTok = tok;
          } else if (id == S_PRIV_SAVE) {
            writeVisualPrefs();
          }
          privacyFilter.clear();
          scanPrivacyApps();
        } else if (id == S_PRIV_SAVE) {
          writeVisualPrefs();
        }
        settingsNotice = !addedTok.empty()
          ? (local(L"Đã thêm và lưu ", L"Added & saved ") + addedTok)
          : (local(L"Đã lưu danh sách loại trừ (", L"Saved excluded apps (") + to_wstring(parseExcludedList().size()) + L")");
        buildSettings(h);
        return 0;
      }
      if (id == S_CLEAR || id == S_BULK) { SendMessageW(window, WM_COMMAND, id == S_CLEAR ? CLEAR : BULK_DELETE, 0); return 0; }
      if (id == S_LAN) { openLAN(); return 0; }
      if (id == S_PHONE_INFO) { openPhoneManager(); return 0; }
      if (id == S_BACKUP_EXPORT || id == S_BACKUP_IMPORT) { backupDialog(id == S_BACKUP_EXPORT); return 0; }
      if (id == S_DATA_DIR) { auto dir = path.substr(0, path.find_last_of(L"\\")); ShellExecuteW(h, L"open", dir.c_str(), nullptr, nullptr, SW_SHOWNORMAL); return 0; }
      if (id == S_UPDATE_CHECK) { settingsNotice = local(L"Đang quét bản Stable mới nhất…", L"Scanning latest Stable…"); requestUpdateCheck(false, false); buildSettings(h); return 0; }
      if (id == S_UPDATE_CHECK_LAB) { settingsNotice = local(L"Đang quét bản Lab mới nhất…", L"Scanning latest Lab…"); requestUpdateCheck(false, true); buildSettings(h); return 0; }
      if (id == S_AUTO_UPDATE) { automaticUpdates = !automaticUpdates; settingsPersist(h, false); return 0; }
      if (id == S_RELEASES || id == S_REPO || id == S_LICENSE) {
        ShellExecuteW(h, L"open",
                      id == S_RELEASES ? L"https://github.com/trisanghy/open-clipboard-pro/releases"
                                       : id == S_REPO ? L"https://github.com/trisanghy/open-clipboard-pro"
                                                      : L"https://github.com/trisanghy/open-clipboard-pro/blob/main/LICENSE",
                      nullptr, nullptr, SW_SHOWNORMAL);
        return 0;
      }
      if (id >= 2300 && id < 2300 + (int)(sizeof(ocpDiscoverApps) / sizeof(ocpDiscoverApps[0]))) {
        wstring url = wstring(L"https://github.com/trisanghy/") + ocpDiscoverApps[id - 2300].repo;
        ShellExecuteW(h, L"open", url.c_str(), nullptr, nullptr, SW_SHOWNORMAL);
        return 0;
      }
      return 0;
    }
    case WM_CLOSE: DestroyWindow(h); return 0;
    case WM_DESTROY:
      if (settingsRecordingShortcut) { settingsRecordingShortcut = false; registerShortcuts(); }
      if (settingsTips) { DestroyWindow(settingsTips); settingsTips = nullptr; }
      settingsWindow = nullptr;
      privacyHoverRow = -1;
      settingsNotice.clear();
      return 0;
  }
  return DefWindowProcW(h, m, w, l);
}

static void openSettings() {
  if (settingsWindow && IsWindow(settingsWindow)) { ShowWindow(settingsWindow, SW_SHOW); SetForegroundWindow(settingsWindow); return; }
  WNDCLASSW wc{};
  wc.lpfnWndProc = settingsProc;
  wc.hInstance = GetModuleHandleW(nullptr);
  wc.lpszClassName = L"OCPSettings";
  wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
  wc.hIcon = loadAppIcon(false);
  RegisterClassW(&wc);
  RECT r{}, work{};
  GetWindowRect(window, &r);
  SystemParametersInfoW(SPI_GETWORKAREA, 0, &work, 0);
  int width = 790, height = 640;
  int x = max((int)work.left, min((int)work.right - width, (int)(r.left + r.right - width) / 2));
  int y = max((int)work.top, min((int)work.bottom - height, (int)(r.top + r.bottom - height) / 2));
  settingsPage = 0;
  settingsWindow = CreateWindowExW(WS_EX_TOOLWINDOW, wc.lpszClassName, tr(L"Settings"),
                                   WS_POPUP | WS_SYSMENU | WS_CLIPCHILDREN, x, y, width, height, window, nullptr, wc.hInstance, nullptr);
  if (settingsWindow) { applyWindowChrome(settingsWindow); applyWindowIcon(settingsWindow); ShowWindow(settingsWindow, SW_SHOW); SetForegroundWindow(settingsWindow); }
}

static void footerMenu() {
  RECT r{};
  GetWindowRect(GetDlgItem(window, UI_MORE), &r);
  HMENU m = CreatePopupMenu();
  AppendMenuW(m, MF_STRING, TRAY_TOGGLE, showTrayIcon ? local(L"Ẩn icon khay hệ thống", L"Hide tray icon") : local(L"Hiện icon khay hệ thống", L"Show tray icon"));
  AppendMenuW(m, MF_STRING, UI_MENU, tr(L"Settings"));
  AppendMenuW(m, MF_STRING, UI_RENAME, local(L"Đổi tên gợi nhớ", L"Rename clipping"));
  AppendMenuW(m, MF_STRING, BULK_DELETE, local(L"Chọn nhiều mục để xóa…", L"Select multiple to delete…"));
  AppendMenuW(m, MF_STRING, CLEAR, local(L"Xóa lịch sử không ghim/yêu thích", L"Clear unpinned, non-favorite history"));
  AppendMenuW(m, MF_SEPARATOR, 0, nullptr);
  AppendMenuW(m, MF_STRING, QUIT, tr(L"Quit"));
  UINT n = TrackPopupMenu(m, TPM_RETURNCMD | TPM_BOTTOMALIGN | TPM_RIGHTALIGN, r.right, r.top, 0, window, nullptr);
  DestroyMenu(m);
  if (n) SendMessageW(window, WM_COMMAND, n, 0);
}

// Dedicated Preview and Notes Manager windows, double-buffered and matching macOS.
static HWND nativePreview = nullptr, notesManager = nullptr;
static Clip previewSnapshot;
static HWND themedChild(HWND h, const wchar_t* cls, const wstring& t, DWORD style, int id, int x, int y, int w, int ht) {
  return settingChild(h, cls, t, style, id, x, y, w, ht);
}
static LRESULT themedWindowColors(HWND h, UINT m, WPARAM w, LPARAM l) {
  if (m == WM_CTLCOLORSTATIC || m == WM_CTLCOLOREDIT || m == WM_CTLCOLORLISTBOX) {
    SetTextColor((HDC)w, inkColor());
    SetBkColor((HDC)w, (m == WM_CTLCOLORLISTBOX || m == WM_CTLCOLOREDIT) ? panelColor() : baseColor());
    return (LRESULT)((m == WM_CTLCOLORLISTBOX || m == WM_CTLCOLOREDIT) ? panelBrush : baseBrush);
  }
  return DefWindowProcW(h, m, w, l);
}
static void utilityHeader(HWND h, HDC dc, RECT r, const wchar_t* title, int icon) {
  solid(dc, r, baseColor());
  glyph(dc, 25, 26, icon, accent());
  textAt(dc, {45, 6, r.right - 92, 46}, title, titleFont, inkColor());
  solid(dc, {12, 49, r.right - 12, 50}, blendColor(baseColor(), inkColor(), 0.10));
}

static LRESULT CALLBACK nativePreviewProc(HWND h, UINT m, WPARAM w, LPARAM l) {
  switch (m) {
    case WM_CREATE: {
      applyBorderless(h);
      sb(h, 1, tr(L"Done"), 0, 0, 74, 30);
      sb(h, 3, tr(L"Copy"), 0, 0, 92, 32);
      sb(h, 4, local(L"Dán", L"Paste"), 0, 0, 92, 32);
      if (!imagePart(previewSnapshot)) {
        auto body = label(previewSnapshot);
        if (body.size() > 100000) body.resize(100000);
        if (kindOf(previewSnapshot) == 4) {
          auto files = clipText(previewSnapshot);
          if (!files.empty()) body = files;
        }
        HWND ed = themedChild(h, L"EDIT", body, ES_MULTILINE | ES_READONLY | ES_AUTOVSCROLL | WS_VSCROLL | WS_TABSTOP, 2, 14, 64, 400, 300);
        applyDarkScrollbar(ed);
      }
      return 0;
    }
    case WM_NCCALCSIZE:
    case WM_NCPAINT: return 0;
    case WM_NCACTIVATE: return TRUE;
    case WM_NCHITTEST: return borderHit(h, l, 50);
    case WM_SIZE: {
      int a = LOWORD(l), b = HIWORD(l);
      MoveWindow(GetDlgItem(h, 1), a - 86, 10, 74, 30, FALSE);
      if (auto e = GetDlgItem(h, 2)) MoveWindow(e, 14, 62, a - 28, max(60, b - 116), FALSE);
      MoveWindow(GetDlgItem(h, 3), 14, b - 42, 92, 32, FALSE);
      MoveWindow(GetDlgItem(h, 4), 114, b - 42, 92, 32, FALSE);
      InvalidateRect(h, nullptr, FALSE);
      return 0;
    }
    case WM_ERASEBKGND: return 1;
    case WM_PRINTCLIENT:
    case WM_PAINT: {
      PAINTSTRUCT ps{};
      HDC screenDC = (m == WM_PRINTCLIENT) ? (HDC)w : BeginPaint(h, &ps);
      RECT r{};
      GetClientRect(h, &r);
      {
        DoubleBuf db(screenDC, r);
        HDC dc = db.dc();
        wstring head = previewSnapshot.title.empty() ? wstring(tr(L"Preview")) : previewSnapshot.title;
        utilityHeader(h, dc, r, head.c_str(), 3);
        if (auto p = imagePart(previewSnapshot)) {
          RECT frame{14, 62, r.right - 14, r.bottom - 54};
          alphaRect(dc, frame, panelColor(), 255, 12);
          InflateRect(&frame, -8, -8);
          drawImage(dc, frame, *p);
        }
        textAt(dc, {216, r.bottom - 40, r.right - 14, r.bottom - 10},
               previewSnapshot.source + L"  •  " + clipTime(previewSnapshot), smallFont, muted(),
               DT_RIGHT | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS | DT_NOPREFIX);
      }
      if (m == WM_PAINT) EndPaint(h, &ps);
      return 0;
    }
    case WM_DRAWITEM: {
      auto* d = (DRAWITEMSTRUCT*)l;
      bool prim = (d->CtlID == 1 || d->CtlID == 4);
      buttonFace(d, input(d->hwndItem), 0, false, prim, baseColor(), prim ? accent() : inkColor(), selectedColor());
      return TRUE;
    }
    case WM_COMMAND: {
      int id = LOWORD(w);
      if (id == 1) { DestroyWindow(h); return 0; }
      if (id == 3) { copyPayload(previewSnapshot); DestroyWindow(h); return 0; }
      if (id == 4) { Clip snap = previewSnapshot; DestroyWindow(h); pastePayload(snap); return 0; }
      break;
    }
    case WM_GETMINMAXINFO: ((MINMAXINFO*)l)->ptMinTrackSize = {380, 300}; return 0;
    case WM_CLOSE: DestroyWindow(h); return 0;
    case WM_DESTROY: nativePreview = nullptr; previewSnapshot = Clip{}; return 0;
  }
  return themedWindowColors(h, m, w, l);
}

static void openNativePreview() {
  int i = selected();
  if (i < 0 || queueTab) return;
  if (nativePreview) DestroyWindow(nativePreview);
  previewSnapshot = history[i];
  WNDCLASSW c{};
  c.lpfnWndProc = nativePreviewProc;
  c.hInstance = GetModuleHandleW(nullptr);
  c.lpszClassName = L"OCPNativePreview";
  c.hCursor = LoadCursorW(nullptr, IDC_ARROW);
  c.hIcon = loadAppIcon(false);
  RegisterClassW(&c);
  nativePreview = CreateWindowExW(WS_EX_TOOLWINDOW, c.lpszClassName, tr(L"Preview"),
                                  WS_POPUP | WS_THICKFRAME | WS_SYSMENU | WS_CLIPCHILDREN,
                                  CW_USEDEFAULT, CW_USEDEFAULT, 560, 440, window, nullptr, c.hInstance, nullptr);
  if (nativePreview) { applyWindowChrome(nativePreview); applyWindowIcon(nativePreview); ShowWindow(nativePreview, SW_SHOW); }
}

static void refreshNotesManager(HWND h) {
  HWND list = GetDlgItem(h, 1);
  SendMessageW(list, WM_SETREDRAW, FALSE, 0);
  SendMessageW(list, LB_RESETCONTENT, 0, 0);
  for (auto& n : notes) {
    wstring t = n.title.empty() ? clipText(n.content) : n.title;
    if (t.empty()) t = tr(L"New note");
    for (auto& c : t) if (c == L'\r' || c == L'\n' || c == L'\t') c = L' ';
    if (t.size() > 180) t.resize(180);
    auto row = SendMessageW(list, LB_ADDSTRING, 0, (LPARAM)t.c_str());
    if (row != LB_ERR && row != LB_ERRSPACE) SendMessageW(list, LB_SETITEMDATA, row, n.id);
  }
  if (!notes.empty()) SendMessageW(list, LB_SETCURSEL, 0, 0);
  SendMessageW(list, WM_SETREDRAW, TRUE, 0);
  ShowWindow(list, notes.empty() ? SW_HIDE : SW_SHOW);
  InvalidateRect(list, nullptr, FALSE);
  InvalidateRect(h, nullptr, FALSE);
}

static LRESULT CALLBACK notesManagerProc(HWND h, UINT m, WPARAM w, LPARAM l) {
  switch (m) {
    case WM_CREATE: {
      applyBorderless(h);
      HWND lb = themedChild(h, L"LISTBOX", L"", LBS_NOTIFY | LBS_OWNERDRAWFIXED | LBS_HASSTRINGS | LBS_NOINTEGRALHEIGHT | WS_VSCROLL | WS_TABSTOP, 1, 13, 58, 400, 250);
      SendMessageW(lb, LB_SETITEMHEIGHT, 0, 42);
      applyDarkScrollbar(lb);
      sb(h, 2, tr(L"New note"), 13, 315, 100);
      sb(h, 3, local(L"Mở ghi chú", L"Open note"), 117, 315, 105);
      sb(h, 4, tr(L"Delete"), 226, 315, 80);
      sb(h, 5, tr(L"Close"), 310, 315, 80);
      refreshNotesManager(h);
      SetTimer(h, 1, 1200, nullptr);
      return 0;
    }
    case WM_NCCALCSIZE:
    case WM_NCPAINT: return 0;
    case WM_NCACTIVATE: return TRUE;
    case WM_NCHITTEST: return borderHit(h, l, 50);
    case WM_SIZE: {
      int a = LOWORD(l), b = HIWORD(l);
      MoveWindow(GetDlgItem(h, 1), 13, 58, a - 26, max(60, b - 114), FALSE);
      int bw = (a - 26 - 18) / 4;
      for (int i = 0; i < 4; i++) MoveWindow(GetDlgItem(h, i + 2), 13 + i * (bw + 6), b - 44, bw, 32, FALSE);
      InvalidateRect(h, nullptr, FALSE);
      return 0;
    }
    case WM_GETMINMAXINFO: ((MINMAXINFO*)l)->ptMinTrackSize = {400, 280}; return 0;
    case WM_ERASEBKGND: return 1;
    case WM_PRINTCLIENT:
    case WM_PAINT: {
      PAINTSTRUCT ps{};
      HDC screenDC = (m == WM_PRINTCLIENT) ? (HDC)w : BeginPaint(h, &ps);
      RECT r{};
      GetClientRect(h, &r);
      {
        DoubleBuf db(screenDC, r);
        HDC dc = db.dc();
        utilityHeader(h, dc, r, tr(L"Notes"), 13);
        if (notes.empty()) {
          RECT box{13, 58, r.right - 13, r.bottom - 56};
          alphaRect(dc, box, panelColor(), 255, 12);
          int cy = (box.top + box.bottom) / 2;
          glyph(dc, r.right / 2, cy - 18, 13, muted(), false, 1.15f);
          textAt(dc, {24, cy + 4, r.right - 24, cy + 28}, local(L"Chưa có ghi chú nổi nào", L"No floating notes yet"),
                 uiFont, muted(), DT_CENTER | DT_SINGLELINE | DT_VCENTER | DT_NOPREFIX);
        }
      }
      if (m == WM_PAINT) EndPaint(h, &ps);
      return 0;
    }
    case WM_DRAWITEM: {
      auto* d = (DRAWITEMSTRUCT*)l;
      if (d->CtlID == 1) {
        RECT r = d->rcItem;
        DoubleBuf db(d->hDC, r);
        HDC dc = db.dc();
        RECT lr{0, 0, r.right - r.left, r.bottom - r.top};
        solid(dc, lr, baseColor());
        if (d->itemID == (UINT)-1) return TRUE;
        uint32_t noteId = (uint32_t)SendMessageW(d->hwndItem, LB_GETITEMDATA, d->itemID, 0);
        auto* n = noteById(noteId);
        bool sel = (d->itemState & ODS_SELECTED) != 0;
        RECT card{0, 2, lr.right - 2, lr.bottom - 2};
        alphaRect(dc, card, sel ? selectedColor() : panelColor(), 255, 9);
        int mid = (card.top + card.bottom) / 2;
        alphaCircle(dc, card.left + 16, mid, 5, (n && n->visible) ? RGB(86, 204, 126) : muted(), 255);
        int len = (int)SendMessageW(d->hwndItem, LB_GETTEXTLEN, d->itemID, 0);
        wstring txt(max(0, len) + 1, L'\0');
        if (len > 0) SendMessageW(d->hwndItem, LB_GETTEXT, d->itemID, (LPARAM)txt.data());
        txt.resize(max(0, len));
        textAt(dc, {card.left + 30, card.top, card.right - 10, card.bottom}, txt, uiFont, inkColor());
        return TRUE;
      }
      bool prim = (d->CtlID == 2);
      buttonFace(d, input(d->hwndItem), 0, false, prim, baseColor(), prim ? accent() : inkColor(), selectedColor());
      return TRUE;
    }
    case WM_CTLCOLORLISTBOX: {
      SetTextColor((HDC)w, inkColor());
      SetBkColor((HDC)w, baseColor());
      return (LRESULT)baseBrush;
    }
    case WM_TIMER:
      if (GetForegroundWindow() == h && SendDlgItemMessageW(h, 1, LB_GETCOUNT, 0, 0) != (LRESULT)notes.size())
        refreshNotesManager(h);
      return 0;
    case WM_COMMAND: {
      int id = LOWORD(w);
      if (id == 5) { DestroyWindow(h); return 0; }
      if (id == 2) { createNote(nullptr); refreshNotesManager(h); return 0; }
      if (id == 3 || id == 4 || (id == 1 && HIWORD(w) == LBN_DBLCLK)) {
        auto row = SendDlgItemMessageW(h, 1, LB_GETCURSEL, 0, 0);
        if (row < 0) return 0;
        uint32_t noteId = (uint32_t)SendDlgItemMessageW(h, 1, LB_GETITEMDATA, row, 0);
        auto n = noteById(noteId);
        if (!n) return 0;
        if (id == 4) {
          if (!notesReadable || MessageBoxW(h, tr(L"Delete this note?"), L"Open Clipboard Pro", MB_YESNO | MB_ICONQUESTION) != IDYES) return 0;
          auto found = noteWindows.find(noteId);
          if (found != noteWindows.end()) SendMessageW(found->second, WM_CLOSE, 0, 0);
          auto it = find_if(notes.begin(), notes.end(), [&](const Note& item) { return item.id == noteId; });
          if (it != notes.end()) {
            Note backup = *it;
            auto index = it - notes.begin();
            notes.erase(it);
            if (!saveNotes()) notes.insert(notes.begin() + index, move(backup));
          }
          refreshNotesManager(h);
        } else {
          showNote(noteId);
        }
        return 0;
      }
      break;
    }
    case WM_CLOSE: DestroyWindow(h); return 0;
    case WM_DESTROY: KillTimer(h, 1); notesManager = nullptr; return 0;
  }
  return themedWindowColors(h, m, w, l);
}

static void openNotesManager() {
  if (notesManager) { refreshNotesManager(notesManager); SetForegroundWindow(notesManager); return; }
  WNDCLASSW c{};
  c.lpfnWndProc = notesManagerProc;
  c.hInstance = GetModuleHandleW(nullptr);
  c.lpszClassName = L"OCPNotesManager";
  c.hCursor = LoadCursorW(nullptr, IDC_ARROW);
  c.hIcon = loadAppIcon(false);
  RegisterClassW(&c);
  notesManager = CreateWindowExW(WS_EX_TOOLWINDOW, c.lpszClassName, tr(L"Notes"),
                                 WS_POPUP | WS_THICKFRAME | WS_SYSMENU | WS_CLIPCHILDREN,
                                 CW_USEDEFAULT, CW_USEDEFAULT, 490, 420, window, nullptr, c.hInstance, nullptr);
  if (notesManager) { applyWindowChrome(notesManager); applyWindowIcon(notesManager); ShowWindow(notesManager, SW_SHOW); }
}
