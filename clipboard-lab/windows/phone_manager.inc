// Included after settings.inc.
// Full Windows counterpart of macOS PhoneManager.swift (OCPPhoneManagerView,
// OCPQuickTunnel, OCPPhoneTransfer, OCPPhoneUpload, OCPPhoneSession, and the
// identical mobile web UI with HTTP Parallel 8 uploads, thumbnails, downloads,
// folder auto-ZIP, destination picker, duration control, and connected devices).
#include "qr_matrix.h"
#include <atomic>
#include <condition_variable>
#include <cstdio>
#include <functional>
#include <iphlpapi.h>
#include <memory>
#include <mutex>
#include <new>
#include <set>
#include <sstream>
#include <unordered_map>

namespace ocpphone {

enum Mode { MODE_AUTO = 0, MODE_LOCAL = 1, MODE_INTERNET = 2 };
enum CloudStage {
  STAGE_NONE = 0,
  STAGE_CHECKING,
  STAGE_DOWNLOADING,
  STAGE_VERIFYING,
  STAGE_CONNECTING
};

// Control IDs: 2800..2807 kept stable for CI smoke verification.
enum {
  ID_LIST = 2800,
  ID_SEARCH = 2801,
  ID_TYPE = 2802,
  ID_CONSENT = 2803,
  ID_START = 2804,
  ID_MODE_AUTO = 2805,
  ID_MODE_LOCAL = 2806,
  ID_HIDE = 2807,
  ID_MODE_INTERNET = 2808,
  ID_SEL_ALL = 2809,
  ID_SEL_CLEAR = 2810,
  ID_FALLBACK = 2811,
  ID_COPY_LINK = 2812,
  ID_MINUTES = 2813,
  ID_APPLY_DUR = 2814,
  ID_UNLIMITED = 2815,
  ID_SWITCH_MODE = 2816,
  ID_STOP = 2817,
  ID_RETRY = 2818,
  ID_LAN_PAIR = 2819,
  ID_FIREWALL = 2820
};

static constexpr size_t kMaxTextBytes = 65536;
static constexpr size_t kMaxAssets = 80;
static constexpr size_t kChunkLimit = 32 * 1024 * 1024;
static constexpr int64_t kReceiverBufferLimit = 128LL * 1024 * 1024;
static constexpr int kMaxLanes = 8;
static constexpr double kReadyTimeoutSec = 15.0;
static constexpr double kInternetTimeoutSec = 75.0;
static constexpr double kTransportGraceSec = 8.0;

#if defined(_WIN64)
static const wchar_t* kCfVersion = L"2026.12.0";
static const wchar_t* kCfFileName = L"cloudflared-windows-amd64.exe";
static const char* kCfSha256 = "d0e5ea55d46d0d28e5b55029f5a960b08751594634eb75e43652aeeb0082bcba";
static const wchar_t* kCfSizeLabel = L"53 MB";
#else
static const wchar_t* kCfVersion = L"2026.12.0";
static const wchar_t* kCfFileName = L"cloudflared-windows-386.exe";
static const char* kCfSha256 = "77b5d4ca359c6672b8a4904777cdb073f868cad23c52d5bedf7d245ed545e7c4";
static const wchar_t* kCfSizeLabel = L"36 MB";
#endif

static std::wstring fromUtf8(const std::string& s) {
  if (s.empty()) return {};
  int n = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, s.data(), (int)s.size(), nullptr, 0);
  if (n <= 0) n = MultiByteToWideChar(CP_UTF8, 0, s.data(), (int)s.size(), nullptr, 0);
  if (n <= 0) return {};
  std::wstring out(size_t(n), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, s.data(), (int)s.size(), out.data(), n);
  return out;
}

static std::string toUtf8(const std::wstring& s) { return utf8(s); }

static std::string toLowerAscii(std::string s) {
  for (char& c : s) {
    if (c >= 'A' && c <= 'Z') c = char(c + 32);
  }
  return s;
}

static std::string trimAscii(const std::string& s) {
  size_t a = s.find_first_not_of(" \t\r\n");
  if (a == std::string::npos) return {};
  size_t b = s.find_last_not_of(" \t\r\n");
  return s.substr(a, b - a + 1);
}

static std::string jsonEscape(const std::string& s) {
  std::string out = "\"";
  const char* hex = "0123456789abcdef";
  for (unsigned char c : s) {
    if (c == '"' || c == '\\') {
      out += '\\';
      out += (char)c;
    } else if (c == '\n') {
      out += "\\n";
    } else if (c == '\r') {
      out += "\\r";
    } else if (c == '\t') {
      out += "\\t";
    } else if (c < 32) {
      out += "\\u00";
      out += hex[c >> 4];
      out += hex[c & 15];
    } else {
      out += (char)c;
    }
  }
  return out + '"';
}

static std::string hexColor(COLORREF c) {
  char buf[16];
  snprintf(buf, sizeof(buf), "#%02X%02X%02X", (unsigned)GetRValue(c), (unsigned)GetGValue(c), (unsigned)GetBValue(c));
  return buf;
}

static std::string urlEncodeRFC(const std::string& s) {
  const char* hex = "0123456789ABCDEF";
  std::string out;
  out.reserve(s.size() * 2);
  for (unsigned char c : s) {
    if ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '-' || c == '.' || c == '_' || c == '~') {
      out += (char)c;
    } else {
      out += '%';
      out += hex[c >> 4];
      out += hex[c & 15];
    }
  }
  return out;
}

static std::string urlDecode(const std::string& s) {
  std::string out;
  out.reserve(s.size());
  auto hexVal = [](char c) -> int {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    return -1;
  };
  for (size_t i = 0; i < s.size(); i++) {
    if (s[i] == '%' && i + 2 < s.size()) {
      int a = hexVal(s[i + 1]), b = hexVal(s[i + 2]);
      if (a >= 0 && b >= 0) {
        out += char((a << 4) | b);
        i += 2;
        continue;
      }
    }
    out += s[i];
  }
  return out;
}

static std::string safeFileName(const std::string& raw) {
  std::string cleaned;
  for (unsigned char c : raw) {
    if (c < 32 || c == '/' || c == '\\' || c == ':' || c == '*' || c == '?' || c == '"' || c == '<' || c == '>' || c == '|') continue;
    cleaned += (char)c;
    if (cleaned.size() >= 160) break;
  }
  cleaned = trimAscii(cleaned);
  while (!cleaned.empty() && (cleaned.back() == '.' || cleaned.back() == ' ')) cleaned.pop_back();
  if (cleaned.empty() || cleaned == "." || cleaned == "..") return "clipboard.bin";
  std::string base = toLowerAscii(cleaned.substr(0, cleaned.find('.')));
  if (base == "con" || base == "prn" || base == "aux" || base == "nul" ||
      (base.size() == 4 && (base.substr(0, 3) == "com" || base.substr(0, 3) == "lpt") && base[3] >= '1' && base[3] <= '9')) {
    return "file_" + cleaned;
  }
  return cleaned;
}

static bool validDeviceID(const std::string& s) {
  if (s.size() < 8 || s.size() > 128) return false;
  for (unsigned char c : s) {
    if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '.' || c == '_' || c == ':' || c == '-')) return false;
  }
  return true;
}

static bool validDestination(const std::string& d) {
  return d == "clipboard" || d == "downloads" || d == "desktop" || d == "documents" || d == "movies" || d == "music" || d == "pictures";
}

static bool isPrivateIPv4(uint32_t hostOrder) {
  return (hostOrder >> 24) == 10 || (hostOrder >> 20) == 0xac1 || (hostOrder >> 16) == 0xc0a8;
}

static bool isVirtualAdapterName(const std::wstring& s) {
  std::wstring lo = lower(s);
  const wchar_t* bad[] = {
      L"wsl", L"hyper-v", L"vethernet", L"docker", L"vmware", L"virtualbox", L"vbox",
      L"tailscale", L"zerotier", L"hamachi", L"wireguard", L"wintun", L"tap-", L"bluetooth",
      L"npcap", L"loopback", L"teredo", L"isatap", L"6to4", L"nordlynx", L"radmin"
  };
  for (auto* k : bad) {
    if (lo.find(k) != std::wstring::npos) return true;
  }
  return false;
}

// Prioritize physical Wi-Fi / Ethernet adapters with a default gateway so phones
// on the same Wi-Fi/hotspot can actually reach the Windows machine.
static std::string detectLocalIP() {
  struct Cand {
    int score;
    std::string ip;
  };
  std::vector<Cand> cands;
  HMODULE iphlp = LoadLibraryW(L"iphlpapi.dll");
  if (iphlp) {
    using Fn = ULONG(WINAPI*)(ULONG, ULONG, PVOID, PIP_ADAPTER_ADDRESSES, PULONG);
    auto fn = reinterpret_cast<Fn>(GetProcAddress(iphlp, "GetAdaptersAddresses"));
    if (fn) {
      ULONG len = 32768;
      std::vector<BYTE> buf(len);
      ULONG flags = GAA_FLAG_SKIP_ANYCAST | GAA_FLAG_SKIP_MULTICAST | GAA_FLAG_SKIP_DNS_SERVER | GAA_FLAG_INCLUDE_GATEWAYS;
      ULONG rc = fn(AF_INET, flags, nullptr, (PIP_ADAPTER_ADDRESSES)buf.data(), &len);
      if (rc == ERROR_BUFFER_OVERFLOW && len <= 1024 * 1024) {
        buf.resize(len);
        rc = fn(AF_INET, flags, nullptr, (PIP_ADAPTER_ADDRESSES)buf.data(), &len);
      }
      if (rc == NO_ERROR) {
        for (auto* a = (PIP_ADAPTER_ADDRESSES)buf.data(); a; a = a->Next) {
          if (a->OperStatus != IfOperStatusUp) continue;
          if (a->IfType == IF_TYPE_SOFTWARE_LOOPBACK || a->IfType == IF_TYPE_TUNNEL) continue;
          std::wstring desc = (a->Description ? std::wstring(a->Description) : L"") + L" " +
                              (a->FriendlyName ? std::wstring(a->FriendlyName) : L"");
          bool virt = isVirtualAdapterName(desc);
          bool hasGw = a->FirstGatewayAddress != nullptr;
          bool wifi = a->IfType == IF_TYPE_IEEE80211;
          bool eth = a->IfType == IF_TYPE_ETHERNET_CSMACD;
          for (auto* u = a->FirstUnicastAddress; u; u = u->Next) {
            if (!u->Address.lpSockaddr || u->Address.lpSockaddr->sa_family != AF_INET) continue;
            auto* sin = (sockaddr_in*)u->Address.lpSockaddr;
            uint32_t h = ntohl(sin->sin_addr.s_addr);
            if (!isPrivateIPv4(h)) continue;
            char ip[INET_ADDRSTRLEN]{};
            if (!InetNtopA(AF_INET, &sin->sin_addr, ip, sizeof(ip))) continue;
            int score = 0;
            if (!virt) score += 100;
            if (hasGw) score += 50;
            if (wifi) score += 20;
            else if (eth) score += 15;
            if ((h >> 16) == 0xc0a8) score += 5;  // 192.168.x.x common home/hotspot LAN
            cands.push_back({score, ip});
          }
        }
      }
    }
    FreeLibrary(iphlp);
  }
  if (!cands.empty()) {
    std::sort(cands.begin(), cands.end(), [](const Cand& a, const Cand& b) { return a.score > b.score; });
    return cands.front().ip;
  }
  // Fallback to gethostname/getaddrinfo
  WSADATA wd{};
  if (WSAStartup(MAKEWORD(2, 2), &wd) == 0) {
    char host[256]{};
    addrinfo hints{}, *res = nullptr;
    hints.ai_family = AF_INET;
    hints.ai_socktype = SOCK_STREAM;
    std::string fallback;
    if (gethostname(host, sizeof(host)) == 0 && getaddrinfo(host, nullptr, &hints, &res) == 0) {
      for (auto* p = res; p; p = p->ai_next) {
        auto* sin = (sockaddr_in*)p->ai_addr;
        if (!isPrivateIPv4(ntohl(sin->sin_addr.s_addr))) continue;
        char ip[INET_ADDRSTRLEN]{};
        if (InetNtopA(AF_INET, &sin->sin_addr, ip, sizeof(ip))) {
          fallback = ip;
          break;
        }
      }
      freeaddrinfo(res);
    }
    WSACleanup();
    return fallback;
  }
  return {};
}

static bool hasInternetRoute() {
  // Fast non-blocking check: any non-loopback UP IPv4 adapter with a gateway.
  return !detectLocalIP().empty();
}

static Mode resolveMode(Mode m, const std::string& localIP) {
  if (m != MODE_AUTO) return m;
  return localIP.empty() ? MODE_INTERNET : MODE_LOCAL;
}

static std::string mimeFromExt(const std::wstring& extIn, std::string& mediaKind) {
  std::wstring ext = lower(extIn);
  mediaKind.clear();
  if (ext == L".png") { mediaKind = "image"; return "image/png"; }
  if (ext == L".jpg" || ext == L".jpeg") { mediaKind = "image"; return "image/jpeg"; }
  if (ext == L".gif") { mediaKind = "image"; return "image/gif"; }
  if (ext == L".webp") { mediaKind = "image"; return "image/webp"; }
  if (ext == L".bmp") { mediaKind = "image"; return "image/bmp"; }
  if (ext == L".tif" || ext == L".tiff") { mediaKind = "image"; return "image/tiff"; }
  if (ext == L".heic" || ext == L".heif") { mediaKind = "image"; return "image/heic"; }
  if (ext == L".mp4" || ext == L".m4v") { mediaKind = "video"; return "video/mp4"; }
  if (ext == L".mov") { mediaKind = "video"; return "video/quicktime"; }
  if (ext == L".webm") { mediaKind = "video"; return "video/webm"; }
  if (ext == L".mkv") { mediaKind = "video"; return "video/x-matroska"; }
  if (ext == L".avi") { mediaKind = "video"; return "video/x-msvideo"; }
  if (ext == L".mp3") return "audio/mpeg";
  if (ext == L".wav") return "audio/wav";
  if (ext == L".pdf") return "application/pdf";
  if (ext == L".zip") return "application/zip";
  if (ext == L".txt" || ext == L".md" || ext == L".log") return "text/plain";
  if (ext == L".json") return "application/json";
  return "application/octet-stream";
}

static std::string deviceLabelFromUA(const std::string& ua) {
  std::string device = "Web";
  if (ua.find("iPhone") != std::string::npos) device = "iPhone";
  else if (ua.find("iPad") != std::string::npos) device = "iPad";
  else if (ua.find("Android") != std::string::npos) device = "Android";
  else if (ua.find("Macintosh") != std::string::npos || ua.find("Mac OS X") != std::string::npos) device = "Mac";
  else if (ua.find("Windows") != std::string::npos) device = "Windows";
  else if (ua.find("Linux") != std::string::npos) device = "Linux";
  std::string browser;
  if (ua.find("Edg/") != std::string::npos || ua.find("EdgiOS") != std::string::npos || ua.find("EdgA") != std::string::npos) browser = "Edge";
  else if (ua.find("CriOS") != std::string::npos || (ua.find("Chrome/") != std::string::npos && ua.find("OPR/") == std::string::npos)) browser = "Chrome";
  else if (ua.find("FxiOS") != std::string::npos || ua.find("Firefox/") != std::string::npos) browser = "Firefox";
  else if (ua.find("OPR/") != std::string::npos) browser = "Opera";
  else if (ua.find("Safari/") != std::string::npos) browser = "Safari";
  return browser.empty() ? device : (device + " (" + browser + ")");
}

static bool constTimeEq(const std::string& a, const std::string& b) {
  if (a.size() != b.size()) return false;
  unsigned diff = 0;
  for (size_t i = 0; i < a.size(); i++) diff |= (unsigned char)a[i] ^ (unsigned char)b[i];
  return diff == 0;
}

// Compute SHA-256 hex digest of a file on disk using Windows BCrypt.
static bool fileSha256Hex(const std::wstring& filePath, std::string& hexOut) {
  hexOut.clear();
  HANDLE f = CreateFileW(filePath.c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING, FILE_FLAG_SEQUENTIAL_SCAN, nullptr);
  if (f == INVALID_HANDLE_VALUE) return false;
  LARGE_INTEGER sz{};
  if (!GetFileSizeEx(f, &sz) || sz.QuadPart <= 0 || sz.QuadPart > 120LL * 1024 * 1024) {
    CloseHandle(f);
    return false;
  }
  BCRYPT_ALG_HANDLE alg = nullptr;
  BCRYPT_HASH_HANDLE hash = nullptr;
  DWORD objLen = 0, got = 0;
  Bytes obj;
  BYTE digest[32]{};
  bool ok = BCryptOpenAlgorithmProvider(&alg, BCRYPT_SHA256_ALGORITHM, nullptr, 0) >= 0 &&
            BCryptGetProperty(alg, BCRYPT_OBJECT_LENGTH, (PUCHAR)&objLen, sizeof(objLen), &got, 0) >= 0 &&
            objLen > 0 && objLen < 65536;
  if (ok) {
    obj.resize(objLen);
    ok = BCryptCreateHash(alg, &hash, obj.data(), objLen, nullptr, 0, 0) >= 0;
  }
  if (ok) {
    std::vector<BYTE> buf(65536);
    for (;;) {
      DWORD n = 0;
      if (!ReadFile(f, buf.data(), (DWORD)buf.size(), &n, nullptr)) { ok = false; break; }
      if (n == 0) break;
      if (BCryptHashData(hash, buf.data(), n, 0) < 0) { ok = false; break; }
    }
    if (ok) ok = BCryptFinishHash(hash, digest, 32, 0) >= 0;
  }
  if (hash) BCryptDestroyHash(hash);
  if (alg) BCryptCloseAlgorithmProvider(alg, 0);
  CloseHandle(f);
  if (!ok) return false;
  const char* hex = "0123456789abcdef";
  hexOut.reserve(64);
  for (BYTE b : digest) { hexOut += hex[b >> 4]; hexOut += hex[b & 15]; }
  return true;
}

static std::wstring tunnelCacheDir() {
  if (path.empty()) return {};
  std::wstring dir = path.substr(0, path.find_last_of(L"\\")) + L"\\Tunnel";
  CreateDirectoryW(dir.c_str(), nullptr);
  return dir;
}

static std::wstring cachedCloudflaredPath() {
  std::wstring dir = tunnelCacheDir();
  if (dir.empty()) return {};
  return dir + L"\\" + kCfVersion + L"-" + kCfFileName;
}

static bool hasVerifiedCloudflared() {
  std::wstring p = cachedCloudflaredPath();
  if (p.empty()) return false;
  DWORD attr = GetFileAttributesW(p.c_str());
  if (attr == INVALID_FILE_ATTRIBUTES || (attr & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT))) return false;
  std::string digest;
  return fileSha256Hex(p, digest) && digest == kCfSha256;
}

static std::wstring knownUploadDir(const std::string& dest) {
  if (dest == "clipboard") {
    std::wstring base = path.substr(0, path.find_last_of(L"\\")) + L"\\Phone Imports";
    CreateDirectoryW(base.c_str(), nullptr);
    return base;
  }
  // Resolve standard Windows user folders via SHGetKnownFolderPath (Vista+).
  static const GUID kDownloads = {0x374DE290, 0x123F, 0x4565, {0x91, 0x64, 0x39, 0xC4, 0x92, 0x5E, 0x46, 0x7B}};
  static const GUID kDesktop   = {0xB4BFCC3A, 0xDB2C, 0x424C, {0xB0, 0x29, 0x7F, 0xE9, 0x9A, 0x87, 0xC6, 0x41}};
  static const GUID kDocuments = {0xFDD39AD0, 0x238F, 0x46AF, {0xAD, 0xB4, 0x6C, 0x85, 0x48, 0x03, 0x69, 0xC7}};
  static const GUID kVideos    = {0x18989B1D, 0x99B5, 0x455B, {0x84, 0x1C, 0xAB, 0x7C, 0x74, 0xE4, 0xDD, 0xFC}};
  static const GUID kMusic     = {0x4BD8D571, 0x6D19, 0x48D3, {0xBE, 0x97, 0x42, 0x22, 0x20, 0x08, 0x0E, 0x43}};
  static const GUID kPictures  = {0x33E28130, 0x4E1E, 0x4676, {0x83, 0x5A, 0x98, 0x39, 0x5C, 0x3B, 0xC3, 0xBB}};
  const GUID* id = &kDownloads;
  if (dest == "desktop") id = &kDesktop;
  else if (dest == "documents") id = &kDocuments;
  else if (dest == "movies") id = &kVideos;
  else if (dest == "music") id = &kMusic;
  else if (dest == "pictures") id = &kPictures;
  using Fn = HRESULT(WINAPI*)(REFKNOWNFOLDERID, DWORD, HANDLE, PWSTR*);
  HMODULE sh = LoadLibraryW(L"shell32.dll");
  if (sh) {
    auto fn = reinterpret_cast<Fn>(GetProcAddress(sh, "SHGetKnownFolderPath"));
    PWSTR out = nullptr;
    if (fn && SUCCEEDED(fn(*id, 0, nullptr, &out)) && out) {
      std::wstring result(out);
      CoTaskMemFree(out);
      FreeLibrary(sh);
      return result;
    }
    FreeLibrary(sh);
  }
  wchar_t profile[MAX_PATH]{};
  if (SUCCEEDED(SHGetFolderPathW(nullptr, CSIDL_PROFILE, nullptr, SHGFP_TYPE_CURRENT, profile))) {
    std::wstring p = std::wstring(profile) + L"\\Downloads";
    CreateDirectoryW(p.c_str(), nullptr);
    return p;
  }
  return path.substr(0, path.find_last_of(L"\\"));
}

// Persistent preferences for Phone Manager (duration, preferred transport, destinations)
static int loadSavedDuration() {
  HKEY k;
  if (RegOpenKeyExW(HKEY_CURRENT_USER, L"Software\\OpenClipboardPro", 0, KEY_READ, &k) != ERROR_SUCCESS) return 5;
  DWORD v = 5, n = 4, type = 0;
  if (RegQueryValueExW(k, L"PhoneDurationMinutes", nullptr, &type, (BYTE*)&v, &n) != ERROR_SUCCESS || type != REG_DWORD) v = 5;
  RegCloseKey(k);
  return (int)min(v, (DWORD)10080);
}

static void saveSavedDuration(int minutes) {
  HKEY k;
  if (RegCreateKeyExW(HKEY_CURRENT_USER, L"Software\\OpenClipboardPro", 0, nullptr, 0, KEY_SET_VALUE, nullptr, &k, nullptr) != ERROR_SUCCESS) return;
  DWORD v = (DWORD)max(0, minutes);
  RegSetValueExW(k, L"PhoneDurationMinutes", 0, REG_DWORD, (BYTE*)&v, 4);
  RegCloseKey(k);
}

static std::string loadPreferredTransport() {
  HKEY k;
  if (RegOpenKeyExW(HKEY_CURRENT_USER, L"Software\\OpenClipboardPro", 0, KEY_READ, &k) != ERROR_SUCCESS) return "http2";
  wchar_t buf[32]{};
  DWORD n = sizeof(buf), type = 0;
  std::string out = "http2";
  if (RegQueryValueExW(k, L"PhoneTransport", nullptr, &type, (BYTE*)buf, &n) == ERROR_SUCCESS && type == REG_SZ) {
    if (wcscmp(buf, L"quic") == 0) out = "quic";
  }
  RegCloseKey(k);
  return out;
}

static void savePreferredTransport(const std::string& t) {
  HKEY k;
  if (RegCreateKeyExW(HKEY_CURRENT_USER, L"Software\\OpenClipboardPro", 0, nullptr, 0, KEY_SET_VALUE, nullptr, &k, nullptr) != ERROR_SUCCESS) return;
  std::wstring w = fromUtf8(t);
  RegSetValueExW(k, L"PhoneTransport", 0, REG_SZ, (const BYTE*)w.c_str(), (DWORD)((w.size() + 1) * sizeof(wchar_t)));
  RegCloseKey(k);
}

static std::string loadDestPref(const std::string& dev) {
  if (!validDeviceID(dev)) return {};
  HKEY k;
  if (RegOpenKeyExW(HKEY_CURRENT_USER, L"Software\\OpenClipboardPro\\PhoneDest", 0, KEY_READ, &k) != ERROR_SUCCESS) return {};
  std::wstring name = fromUtf8(dev);
  wchar_t buf[64]{};
  DWORD n = sizeof(buf), type = 0;
  std::string out;
  if (RegQueryValueExW(k, name.c_str(), nullptr, &type, (BYTE*)buf, &n) == ERROR_SUCCESS && type == REG_SZ) {
    std::string val = toUtf8(buf);
    if (validDestination(val)) out = val;
  }
  RegCloseKey(k);
  return out;
}

static void saveDestPref(const std::string& dev, const std::string& dest) {
  if (!validDeviceID(dev) || !validDestination(dest)) return;
  HKEY k;
  if (RegCreateKeyExW(HKEY_CURRENT_USER, L"Software\\OpenClipboardPro\\PhoneDest", 0, nullptr, 0, KEY_SET_VALUE, nullptr, &k, nullptr) != ERROR_SUCCESS) return;
  std::wstring name = fromUtf8(dev), val = fromUtf8(dest);
  RegSetValueExW(k, name.c_str(), 0, REG_SZ, (const BYTE*)val.c_str(), (DWORD)((val.size() + 1) * sizeof(wchar_t)));
  RegCloseKey(k);
}

struct Asset {
  std::string name;
  std::string mime;
  std::string format;
  std::string mediaKind;
  bool preview = false;
  int64_t size = 0;
  Bytes data;            // For in-memory clipboard parts
  std::wstring filePath; // For file-backed clips
};

struct SharedClip {
  std::string id;        // UUID string
  std::string title;
  std::string kind;      // "Text", "Rich text", "Image", "Files", "Other"
  std::string app;
  std::string text;
  std::string revision;
  bool editable = false;
  int omitted = 0;
  std::vector<Asset> assets;
};

struct DownloadTicket {
  std::string clipID;
  size_t assetIndex = 0;
  std::string revision;
  ULONGLONG expiresTick = 0;
};

struct ActiveUpload {
  std::string id;
  std::string name;
  int64_t size = 0;
  std::string ownerDevice;
  std::string requestID;
  int64_t selectionGen = 0;
  std::string selectionID;
  std::string saveDestination = "clipboard";
  std::wstring tempDir;
  std::wstring tempFile;
  HANDLE fileHandle = INVALID_HANDLE_VALUE;
  std::mutex ioMutex;
  std::map<int64_t, size_t> committedSegments;
  int64_t received = 0;
  int64_t submitted = 0;
  ULONGLONG startedTick = 0;
  ULONGLONG lastActivityTick = 0;
  bool parallel = false;
  bool closed = false;

  void closeAndRemove() {
    std::lock_guard<std::mutex> g(ioMutex);
    closed = true;
    if (fileHandle != INVALID_HANDLE_VALUE) {
      CloseHandle(fileHandle);
      fileHandle = INVALID_HANDLE_VALUE;
    }
    if (!tempFile.empty()) DeleteFileW(tempFile.c_str());
    if (!tempDir.empty()) RemoveDirectoryW(tempDir.c_str());
  }
  ~ActiveUpload() {
    if (fileHandle != INVALID_HANDLE_VALUE) CloseHandle(fileHandle);
  }
};

static std::string kindEn(int k) {
  switch (k) {
    case 1: return "Text";
    case 2: return "Rich text";
    case 3: return "Image";
    case 4: return "Files";
    default: return "Other";
  }
}

static SharedClip snapshotClip(const Clip& c) {
  SharedClip sc;
  sc.id = toUtf8(c.uid);
  std::wstring sum = displayLabel(c);
  for (auto& ch : sum) if (ch == L'\r' || ch == L'\n' || ch == L'\t') ch = L' ';
  if (sum.size() > 180) sum.resize(180);
  sc.title = toUtf8(sum);
  int k = kindOf(c);
  sc.kind = kindEn(k);
  sc.app = toUtf8(c.source.empty() ? L"OCP" : c.source);
  std::wstring t = clipText(c);
  std::string tu = toUtf8(t);
  if (tu.size() > kMaxTextBytes) tu.resize(kMaxTextBytes);
  sc.text = tu;
  sc.revision = std::to_string(c.updated ? c.updated : c.captured) + ":" + std::to_string(c.parts.size()) + ":" + std::to_string(tu.size());
  sc.editable = (k == 1 && c.parts.size() == 1 && c.parts[0].name == L"text" && tu.size() <= kMaxTextBytes);

  for (size_t pi = 0; pi < c.parts.size(); pi++) {
    const auto& p = c.parts[pi];
    if (p.name == L"files" && p.data.size() >= sizeof(DROPFILES)) {
      HGLOBAL mem = GlobalAlloc(GMEM_MOVEABLE, p.data.size());
      if (!mem) { sc.omitted++; continue; }
      void* q = GlobalLock(mem);
      if (!q) { GlobalFree(mem); sc.omitted++; continue; }
      memcpy(q, p.data.data(), p.data.size());
      GlobalUnlock(mem);
      HDROP drop = (HDROP)mem;
      UINT cnt = DragQueryFileW(drop, 0xFFFFFFFF, nullptr, 0);
      for (UINT i = 0; i < cnt; i++) {
        if (sc.assets.size() >= kMaxAssets) { sc.omitted++; continue; }
        UINT n = DragQueryFileW(drop, i, nullptr, 0);
        if (!n || n >= 32767) { sc.omitted++; continue; }
        std::vector<wchar_t> buf(n + 1);
        DragQueryFileW(drop, i, buf.data(), n + 1);
        std::wstring fp = buf.data();
        DWORD attr = GetFileAttributesW(fp.c_str());
        if (attr == INVALID_FILE_ATTRIBUTES || (attr & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT))) {
          sc.omitted++;
          continue;
        }
        WIN32_FILE_ATTRIBUTE_DATA fad{};
        if (!GetFileAttributesExW(fp.c_str(), GetFileExInfoStandard, &fad)) { sc.omitted++; continue; }
        int64_t fsz = (int64_t(fad.nFileSizeHigh) << 32) | fad.nFileSizeLow;
        size_t sl = fp.find_last_of(L"\\/");
        std::wstring fn = (sl == std::wstring::npos) ? fp : fp.substr(sl + 1);
        size_t dot = fn.find_last_of(L'.');
        std::wstring ext = (dot == std::wstring::npos) ? L"" : fn.substr(dot);
        Asset a;
        a.name = safeFileName(toUtf8(fn));
        a.mime = mimeFromExt(ext, a.mediaKind);
        a.format = "file";
        a.preview = (a.mediaKind == "image");
        a.size = fsz;
        a.filePath = fp;
        sc.assets.push_back(std::move(a));
      }
      GlobalFree(mem);
    } else if (p.name == L"PNG" || p.name == L"dibv5" || p.name == L"dib") {
      if (sc.assets.size() >= kMaxAssets) { sc.omitted++; continue; }
      Bytes png;
      if (p.name == L"PNG") png = p.data;
      else if (!pngFromPart(p, png, 32 * 1024 * 1024)) continue;
      Asset a;
      a.name = "clipboard-" + std::to_string(pi + 1) + "-image.png";
      a.mime = "image/png";
      a.format = "public.png";
      a.mediaKind = "image";
      a.preview = true;
      a.size = (int64_t)png.size();
      a.data = std::move(png);
      sc.assets.push_back(std::move(a));
    } else if (p.name == L"HTML Format" || p.name == L"Rich Text Format") {
      if (sc.assets.size() >= kMaxAssets) { sc.omitted++; continue; }
      Asset a;
      bool html = (p.name == L"HTML Format");
      a.name = "clipboard-" + std::to_string(pi + 1) + (html ? "-html.html" : "-rtf.rtf");
      a.mime = html ? "text/html" : "application/rtf";
      a.format = html ? "public.html" : "public.rtf";
      a.size = (int64_t)p.data.size();
      a.data = p.data;
      sc.assets.push_back(std::move(a));
    } else if (p.name == L"text") {
      if (sc.assets.size() >= kMaxAssets) { sc.omitted++; continue; }
      std::string u8 = toUtf8(asText(p.data));
      Asset a;
      a.name = "clipboard-" + std::to_string(pi + 1) + "-text.txt";
      a.mime = "text/plain; charset=utf-8";
      a.format = "public.utf8-plain-text";
      a.size = (int64_t)u8.size();
      a.data.assign(u8.begin(), u8.end());
      sc.assets.push_back(std::move(a));
    }
  }
  return sc;
}

// Generate bounded max-640px PNG thumbnail from an image Asset via GDI+.
static bool makeThumbnailPNG(const Asset& a, Bytes& outPng) {
  outPng.clear();
  if (a.mediaKind != "image") return false;
  std::unique_ptr<Gdiplus::Bitmap> src;
  IStream* inStream = nullptr;
  if (!a.filePath.empty()) {
    src.reset(new Gdiplus::Bitmap(a.filePath.c_str()));
  } else if (!a.data.empty()) {
    HGLOBAL h = GlobalAlloc(GMEM_MOVEABLE, a.data.size());
    if (!h) return false;
    void* p = GlobalLock(h);
    if (!p) { GlobalFree(h); return false; }
    memcpy(p, a.data.data(), a.data.size());
    GlobalUnlock(h);
    if (FAILED(CreateStreamOnHGlobal(h, TRUE, &inStream))) { GlobalFree(h); return false; }
    src.reset(new Gdiplus::Bitmap(inStream));
  } else {
    return false;
  }
  bool ok = false;
  if (src && src->GetLastStatus() == Gdiplus::Ok) {
    UINT iw = src->GetWidth(), ih = src->GetHeight();
    if (iw > 0 && ih > 0 && uint64_t(iw) * ih <= 64000000ULL) {
      double scale = min(1.0, 640.0 / (double)max(iw, ih));
      UINT dw = max(1u, (UINT)(iw * scale)), dh = max(1u, (UINT)(ih * scale));
      Gdiplus::Bitmap scaled(dw, dh, PixelFormat32bppARGB);
      if (scaled.GetLastStatus() == Gdiplus::Ok) {
        Gdiplus::Graphics g(&scaled);
        g.SetInterpolationMode(Gdiplus::InterpolationModeHighQualityBicubic);
        g.DrawImage(src.get(), 0, 0, (INT)dw, (INT)dh);
        UINT count = 0, encSize = 0;
        Gdiplus::GetImageEncodersSize(&count, &encSize);
        if (count && encSize) {
          Bytes enc(encSize);
          auto* codecs = (Gdiplus::ImageCodecInfo*)enc.data();
          if (Gdiplus::GetImageEncoders(count, encSize, codecs) == Gdiplus::Ok) {
            for (UINT i = 0; i < count; i++) {
              if (wcscmp(codecs[i].MimeType, L"image/png") == 0) {
                IStream* out = nullptr;
                if (SUCCEEDED(CreateStreamOnHGlobal(nullptr, TRUE, &out))) {
                  if (scaled.Save(out, &codecs[i].Clsid, nullptr) == Gdiplus::Ok) {
                    STATSTG st{};
                    LARGE_INTEGER zero{};
                    if (SUCCEEDED(out->Stat(&st, STATFLAG_NONAME)) && st.cbSize.QuadPart > 0 &&
                        st.cbSize.QuadPart <= 8 * 1024 * 1024 && SUCCEEDED(out->Seek(zero, STREAM_SEEK_SET, nullptr))) {
                      outPng.resize((size_t)st.cbSize.QuadPart);
                      ULONG rd = 0;
                      ok = SUCCEEDED(out->Read(outPng.data(), (ULONG)outPng.size(), &rd)) && rd == outPng.size();
                    }
                  }
                  out->Release();
                }
                break;
              }
            }
          }
        }
      }
    }
  }
  src.reset();
  if (inStream) inStream->Release();
  return ok;
}

// Exact macOS mobile web UI (PhoneManager.swift) adapted cleanly for Windows.
static const char kWebPage[] = R"OCPWEB(<!doctype html>
<html lang="vi"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no,viewport-fit=cover"><meta name="color-scheme" content="dark light"><title>Open Clipboard Pro</title>
<style>
:root{color-scheme:dark;--bg:#15171e;--surface:#242833;--accent:#ba9cff;--onaccent:#15171e;--ink:#f4f4f7;--muted:#adb1bf;--soft:rgba(255,255,255,.07);--danger:#ff9aab;font:15px -apple-system,BlinkMacSystemFont,system-ui,sans-serif}*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--ink);min-height:100dvh;line-height:1.45}main{width:min(100%,700px);margin:auto;padding:calc(18px + env(safe-area-inset-top)) 16px calc(32px + env(safe-area-inset-bottom))}header{display:flex;align-items:center;gap:12px;margin-bottom:18px}.brand{width:44px;height:44px;border-radius:14px;display:grid;place-items:center;background:var(--accent);color:var(--onaccent)}.brand svg{width:25px;height:25px}.ico{width:15px;height:15px;flex:none;display:inline-block;vertical-align:-2px;shape-rendering:geometricPrecision}h1{font-size:21px;margin:0;letter-spacing:-.5px}h2{font-size:16px;margin:0}small,.sub{color:var(--muted);font-size:12px}.session{margin-left:auto;font-variant-numeric:tabular-nums;white-space:nowrap;font-size:12px;color:var(--muted)}.panel,article{background:var(--surface);border-radius:16px;padding:15px;margin-bottom:12px}.row{display:flex;align-items:center;gap:8px;flex-wrap:wrap}.between{justify-content:space-between}.label{color:var(--muted);font-size:12px;font-weight:650}.status{min-height:20px;font-size:13px;color:var(--muted);margin:9px 0 15px}.status.error{color:var(--danger)}textarea,input[type=search],input[inputmode=numeric]{width:100%;background:var(--soft);color:var(--ink);border:0;outline:none;border-radius:10px;padding:12px;font:inherit}textarea{min-height:80px;resize:vertical;margin:10px 0}textarea:focus,input:focus{outline:2px solid var(--accent);outline-offset:1px}button,.button{display:inline-flex;align-items:center;justify-content:center;gap:6px;min-height:40px;border:0;border-radius:10px;padding:9px 13px;font:inherit;font-weight:600;color:var(--ink);background:var(--soft);cursor:pointer;text-decoration:none}button:disabled{opacity:.45;cursor:default}.primary{background:var(--accent);color:var(--onaccent)}.danger{color:var(--danger)}.head{display:flex;align-items:center;gap:10px}.glyph{height:36px;width:36px;flex:none;border-radius:10px;background:var(--soft);display:grid;place-items:center;color:var(--accent);font-weight:750;font-size:13px}.title{font-weight:650;overflow-wrap:anywhere}.pill{font-size:11px;color:var(--accent);background:var(--soft);border-radius:7px;padding:3px 7px;margin-left:auto;flex:none}.preview{display:block;max-width:100%;max-height:280px;object-fit:contain;margin:10px auto;border-radius:10px}.media-preview{position:relative;display:block;margin:10px 0;min-height:54px;border-radius:12px;background:var(--soft);overflow:hidden;cursor:pointer}.media-preview .preview{width:100%;max-height:340px;margin:0;object-fit:contain}.media-preview .media-label{position:absolute;right:9px;bottom:9px;padding:5px 8px;border-radius:8px;background:rgba(0,0,0,.72);color:white;font-size:12px;pointer-events:none}.media-placeholder{padding:16px 10px;text-align:center;color:var(--muted);font-size:12px}.snippet{white-space:pre-wrap;overflow-wrap:anywhere;max-height:9em;overflow:auto;margin:10px 0;font-size:14px;scrollbar-width:none}.asset{display:flex;align-items:center;justify-content:space-between;gap:8px;padding:9px 0;border-top:1px solid var(--soft)}.asset>div{min-width:0;overflow-wrap:anywhere}.asset button{flex:none;font-size:12px;min-height:36px}.actions{margin-top:10px}details{margin-top:12px}summary{cursor:pointer;color:var(--muted);font-size:13px;padding:7px 0}.empty{padding:28px 8px;text-align:center;color:var(--muted)}.hint{font-size:12px;color:var(--muted);margin:7px 0}.filepick,[hidden]{display:none!important}.drop-hint{margin:10px 0 0;padding:10px;border:1px dashed var(--muted);border-radius:10px;text-align:center}#dropzone.drag-over{outline:2px dashed var(--accent);outline-offset:-3px}#dropzone.drag-over .drop-hint{background:var(--soft);color:var(--accent)}#listhead{margin:20px 0 10px}.count{font-size:12px;color:var(--muted)}@media(prefers-reduced-motion:no-preference){button:active{transform:scale(.98)}}
html{touch-action:manipulation}input,textarea,select{font-size:16px}.toast{position:fixed;left:50%;bottom:calc(28px + env(safe-area-inset-bottom));transform:translateX(-50%);z-index:100;max-width:90%;padding:10px 16px;border-radius:10px;background:var(--ink);color:var(--bg);box-shadow:0 4px 20px #0005;text-align:center}
.compact-session,.compact-upload{display:flex;flex-wrap:nowrap;gap:5px;align-items:center}.compact-session #minutes{width:42px!important;min-width:0;flex:0 1 42px;padding:8px 5px}.compact-session button,.compact-upload button{min-width:0;flex:1 1 auto;white-space:nowrap;font-size:clamp(10px,3vw,14px);padding:9px 4px}.compact-upload{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:8px;align-items:stretch}.compact-upload button{width:100%;min-width:0;min-height:44px;white-space:normal;overflow-wrap:anywhere;line-height:1.25;font-size:clamp(12px,3.5vw,14px);padding:8px 4px;box-sizing:border-box}.compact-upload #cancelupload{grid-column:1/-1}.compact-upload [hidden]{display:none!important}.destination{display:flex;align-items:center;gap:8px;margin-top:10px}.destination select{min-width:0;flex:1;background:var(--soft);color:var(--ink);border:0;border-radius:8px;padding:8px}</style></head><body><main>
<header><div class="brand"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><rect x="5" y="5" width="14" height="16" rx="3"/><rect x="8" y="3" width="8" height="4" rx="2" fill="currentColor" stroke="none"/><path d="m9 13 2 2 4-4"/></svg></div><div><h1>Open Clipboard Pro</h1><small id="subtitle">Clipboard trên điện thoại</small></div><div class="session" id="timer">05:00</div></header>
<section class="panel"><div class="row between"><h2 id="sessiontitle">Thời gian chia sẻ</h2></div><div class="row compact-session" style="margin-top:10px"><input id="minutes" inputmode="numeric" pattern="[0-9]*" value="5" aria-label="Số phút / Minutes" style="width:90px"><button id="duration">Áp dụng</button><button id="unlimited">Không giới hạn</button><button class="danger" id="stop">Dừng phiên</button></div></section>
<section class="panel" id="dropzone"><div class="row between"><h2 id="addtitle">Thêm vào Windows</h2><small id="limit">Không giới hạn dung lượng tệp</small></div><textarea id="new" placeholder="Nhập hoặc dán văn bản"></textarea><div class="row compact-upload"><button class="primary" id="add"><svg class="ico" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round"><path d="M12 5v14M5 12h14"/></svg><span>Thêm văn bản</span></button><button id="upload"><svg class="ico" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 19V5M5 12l7-7 7 7"/></svg><span>Tải tệp lên</span></button><button id="folderupload"><svg class="ico" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M3 7a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/></svg><span>Chọn thư mục</span></button><button id="cancelupload" class="danger" hidden>Hủy tải</button><input class="filepick" id="files" type="file" multiple><input class="filepick" id="folders" type="file" webkitdirectory multiple></div><label class="destination">Lưu tệp vào <select id="uploaddestination"><option value="clipboard">Clipboard</option><option value="downloads">Downloads trên Windows</option><option value="desktop">Desktop trên Windows</option><option value="documents">Documents trên Windows</option><option value="movies">Videos trên Windows</option><option value="music">Music trên Windows</option><option value="pictures">Pictures trên Windows</option></select></label><details id="iosguide" hidden style="margin-top:8px"><summary id="iosguidetitle">Gửi ảnh và video nhanh hơn trên iPhone</summary><div id="iosguideintro" class="hint"></div><div id="iosguidesteps" style="display:flex;overflow-x:auto;scroll-snap-type:x mandatory;gap:8px"></div><div class="row"><button id="iosguideok">Đã hiểu</button><button id="iosguidehide">Không hiện lại</button></div></details><button id="iosguidereopen" hidden>Hướng dẫn iPhone</button><div id="drophint" class="hint drop-hint">Kéo thả tệp hoặc thư mục vào đây · Thư mục tự đóng ZIP</div></section>
<div class="row between" id="listhead"><h2 id="shared">Đã chia sẻ</h2><button id="refresh"><svg class="ico" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><path d="M21 12a9 9 0 1 1-2.64-6.36"/><path d="M21 3v6h-6"/></svg><span>Làm mới</span></button></div><input type="search" id="search" placeholder="Tìm nội dung…"><div id="status" class="status" role="status" aria-live="polite"></div><section id="items"></section>
</main><script>
"use strict";
for(const event of ["gesturestart","gesturechange"])document.addEventListener(event,e=>e.preventDefault(),{passive:false});
document.addEventListener("touchmove",e=>{if(e.touches.length>1)e.preventDefault()},{passive:false});
const sessionSlot="ocp.phone.session.v2";
let key="";
const fromQR=location.hash.slice(1);
const validKey=v=>/^[a-f0-9]{64}$/i.test(v||"");
if(validKey(fromQR)){
 key=fromQR;
 try{if(sessionStorage.getItem(sessionSlot)!==key)sessionStorage.removeItem("ocp.http.pending.v26");sessionStorage.setItem(sessionSlot,key);if(sessionStorage.getItem(sessionSlot)===key)history.replaceState(null,"",location.pathname+location.search)}catch{}
}else{try{const saved=sessionStorage.getItem(sessionSlot);if(validKey(saved))key=saved}catch{}}
function clearSessionKey(){try{sessionStorage.removeItem(sessionSlot)}catch{}key="";if(location.hash)history.replaceState(null,"",location.pathname+location.search)}
const $=id=>document.getElementById(id),items=$("items"),status=$("status"),input=$("new");
const destinationSlot="ocp.phone.upload.destination.v2",deviceSlot="ocp.phone.device.id.v1";
const validDestination=v=>["clipboard","downloads","desktop","documents","movies","music","pictures"].includes(v);
function stableDeviceID(){
 const valid=v=>/^[A-Za-z0-9._:-]{8,128}$/.test(v||"");
 let saved=null;
 try{saved=localStorage.getItem(deviceSlot)}catch{}
 if(!valid(saved)){try{saved=sessionStorage.getItem(deviceSlot)}catch{}}
 if(!valid(saved))saved=globalThis.crypto?.randomUUID?.()||"ocp-"+Array.from(globalThis.crypto?.getRandomValues?.(new Uint8Array(16))||Uint8Array.from({length:16},()=>Math.floor(Math.random()*256)),b=>b.toString(16).padStart(2,"0")).join("");
 try{localStorage.setItem(deviceSlot,saved)}catch{}
 try{sessionStorage.setItem(deviceSlot,saved)}catch{}
 return saved;
}
const deviceID=stableDeviceID();
function localDestination(){try{const value=localStorage.getItem(destinationSlot);return validDestination(value)?value:null}catch{return null}}
function restoreDestination(serverValue){
 const local=localDestination(),value=local||(validDestination(serverValue)?serverValue:null);
 if(!value)return;
 const select=$("uploaddestination");if(select&&select.value!==value)select.value=value;
 if(!local&&validDestination(serverValue)){try{localStorage.setItem(destinationSlot,serverValue)}catch{}}
}
function persistDestination(value){
 if(!validDestination(value))return;
 const select=$("uploaddestination");if(select&&select.value!==value)select.value=value;
 try{localStorage.setItem(destinationSlot,value)}catch{}
 request("/upload/preference",{method:"POST",headers:{"X-OCP-Destination":value},timeoutMs:5000}).catch(()=>{});
}
let busy=false,list=[],vi=true,deadline=null,urls=[],ready=false,ended=false;
let uploading=false,uploadCancelled=false,currentXHR=null,currentUploadAbort=null;
let previewEpoch=0,previewQueue=[],previewActive=0,previewObserver=null;
const tr=(v,e)=>vi?v:e;
function node(tag,txt,cls){const n=document.createElement(tag);if(txt!==undefined)n.textContent=txt;if(cls)n.className=cls;return n}
const ICONS={plus:'<svg class="ico" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round"><path d="M12 5v14M5 12h14"/></svg>',upload:'<svg class="ico" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 19V5M5 12l7-7 7 7"/></svg>',refresh:'<svg class="ico" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><path d="M21 12a9 9 0 1 1-2.64-6.36"/><path d="M21 3v6h-6"/></svg>',play:'<svg class="ico" viewBox="0 0 24 24" fill="currentColor"><path d="M8 5v14l11-7z"/></svg>',dots:'<svg class="ico" viewBox="0 0 24 24" fill="currentColor"><circle cx="5" cy="12" r="2"/><circle cx="12" cy="12" r="2"/><circle cx="19" cy="12" r="2"/></svg>',gear:'<svg class="ico" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 1 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 1 1-4 0v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 1 1-2.83-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 1 1 0-4h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 1 1 2.83-2.83l.06.06a1.65 1.65 0 0 0 1.82.33H9a1.65 1.65 0 0 0 1-1.51V3a2 2 0 1 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 1 1 2.83 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82V9c.26.6.85 1 1.51 1H21a2 2 0 1 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1z"/></svg>',check:'<svg class="ico" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><path d="M20 6 9 17l-5-5"/></svg>',folder:'<svg class="ico" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M3 7a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/></svg>',infinity:'<svg class="ico" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M18.178 8c5.096 0 5.096 8 0 8-5.095 0-7.133-8-12.739-8-4.585 0-4.585 8 0 8 5.606 0 7.644-8 12.74-8z"/></svg>'};
function setIconText(el,icon,text){el.innerHTML=(ICONS[icon]||"")+"<span></span>";el.lastChild.textContent=text}
function btn(txt,fn,cls){const b=node("button",txt,cls);b.type="button";b.onclick=fn;return b}
function msg(txt,error=false){status.textContent=txt;status.className="status"+(error?" error":"")}
function renderIOSGuide(){
 const guide=$("iosguide"),reopen=$("iosguidereopen");
 const ios=/iPhone|iPad|iPod/i.test(navigator.userAgent)||(navigator.platform==="MacIntel"&&navigator.maxTouchPoints>1);
 if(!ios)return;
 let dismissed=false;try{dismissed=localStorage.getItem("ocp.iosguide.v1")==="1"}catch{}
 guide.hidden=dismissed;reopen.hidden=!dismissed;
 $("iosguidetitle").textContent=tr("Gửi ảnh và video nhanh hơn trên iPhone","Send photos and videos faster on iPhone");
 $("iosguideintro").textContent=tr("Giữ nguyên chất lượng và hạn chế chuyển đổi. iOS vẫn có thể cần chuẩn bị hoặc tải từ iCloud.","Preserve quality and reduce conversion. iOS may still need to prepare or download media from iCloud.");
 const steps=[["1","dots","Mở Thư viện ảnh, nhấn dấu ba chấm ở góc dưới bên trái.","Open Photo Library and tap the bottom-left ellipsis."],["2","gear","Chọn Tùy chọn.","Choose Options."],["3","check","Chọn Kích cỡ đầy đủ và Định dạng Hiện tại, xác nhận rồi chọn ảnh hoặc video.","Select Full Size and Current format, confirm, then select media."]];
 const cards=$("iosguidesteps");cards.replaceChildren();for(const [num,ico,v,e] of steps){const card=node("div");card.style.cssText="flex:0 0 90%;scroll-snap-align:start;padding:12px;background:var(--soft);border-radius:10px;box-sizing:border-box";const h=node("h2");h.innerHTML=num+" · "+(ICONS[ico]||"");card.append(h,node("p",tr(v,e)));cards.append(card)}
 $("iosguideok").textContent=tr("Đã hiểu","Got it");$("iosguidehide").textContent=tr("Không hiện lại","Do not show again");reopen.textContent=tr("Hướng dẫn iPhone","iPhone guide");
 $("iosguideok").onclick=()=>{guide.open=false};
 $("iosguidehide").onclick=()=>{try{localStorage.setItem("ocp.iosguide.v1","1")}catch{}guide.open=false;guide.hidden=true;reopen.hidden=false};
 reopen.onclick=()=>{guide.hidden=false;guide.open=true;reopen.hidden=true};
}
function theme(t){vi=t.language==="vi";renderIOSGuide();document.documentElement.lang=vi?"vi":"en";const root=document.documentElement.style;for(const k of ["canvas","surface","accent"]){if(!/^#[0-9A-F]{6}$/i.test(t[k]))return}root.setProperty("--bg",t.canvas);root.setProperty("--surface",t.surface);root.setProperty("--accent",t.accent);root.colorScheme=t.light?"light":"dark";root.setProperty("--ink",t.light?"#17212b":"#f4f4f7");root.setProperty("--muted",t.light?"#59636e":"#adb1bf");root.setProperty("--soft",t.light?"rgba(0,0,0,.06)":"rgba(255,255,255,.07)");root.setProperty("--danger",t.light?"#a52240":"#ff9aab");const a=t.accent.slice(1).match(/../g).map(x=>parseInt(x,16)/255).map(x=>x<=.04045?x/12.92:((x+.055)/1.055)**2.4);root.setProperty("--onaccent",.2126*a[0]+.7152*a[1]+.0722*a[2]>.179?"#101418":"#fff");
$("sessiontitle").textContent=tr("Thời gian chia sẻ","Sharing duration");$("duration").textContent=tr("Áp dụng","Apply");$("unlimited").textContent=tr("Không giới hạn","Unlimited");$("stop").textContent=tr("Dừng phiên","Stop session");$("subtitle").textContent=tr("Clipboard trên điện thoại","Mobile clipboard");$("addtitle").textContent=tr("Thêm vào Windows","Add to Windows");$("limit").textContent=tr("Không giới hạn dung lượng tệp","No file size limit");setIconText($("add"),"plus",tr("Thêm văn bản","Add text"));setIconText($("upload"),"upload",tr("Tải tệp lên","Upload files"));setIconText($("folderupload"),"folder",tr("Chọn thư mục","Choose folder"));$("drophint").textContent=tr("Kéo thả tệp hoặc thư mục vào đây · Thư mục tự đóng ZIP","Drop files or folders here · Folders are automatically zipped");setIconText($("refresh"),"refresh",tr("Làm mới","Refresh"));$("shared").textContent=tr("Đã chia sẻ","Shared items");$("search").placeholder=tr("Tìm nội dung…","Search…");input.placeholder=tr("Nhập hoặc dán văn bản","Type or paste text");const destinationOptions=$("uploaddestination")?.options;if(destinationOptions){destinationOptions[0].text=tr("Clipboard","Clipboard");destinationOptions[1].text=tr("Downloads trên Windows","Downloads on Windows");destinationOptions[2].text=tr("Desktop trên Windows","Desktop on Windows");destinationOptions[3].text=tr("Documents trên Windows","Documents on Windows");destinationOptions[4].text=tr("Videos trên Windows","Videos on Windows");destinationOptions[5].text=tr("Music trên Windows","Music on Windows");destinationOptions[6].text=tr("Pictures trên Windows","Pictures on Windows")}}
function setBusy(v){busy=v;for(const id of ["add","upload","folderupload","refresh","duration","unlimited","stop"])$(id).disabled=ended||!ready||(v&&!(uploading&&["duration","unlimited","stop","upload","folderupload"].includes(id)));$("cancelupload").hidden=!uploading;$("cancelupload").disabled=ended||uploadCancelled}
$("cancelupload").onclick=()=>{uploadCancelled=true;currentUploadAbort?.abort();if(currentXHR)try{currentXHR.abort()}catch{};setBusy(true)};
async function request(path,opts={}){const {timeoutMs=45000,signal:providedSignal,...fetchOpts}=opts;const headers={...fetchOpts.headers,Authorization:"Bearer "+key,"X-OCP-Device-ID":deviceID};const controller=new AbortController();const sourceSignal=providedSignal||((uploading&&currentUploadAbort&&!path.endsWith("/cancel"))?currentUploadAbort.signal:null);const relayAbort=()=>controller.abort();if(sourceSignal){if(sourceSignal.aborted)controller.abort();else sourceSignal.addEventListener("abort",relayAbort,{once:true})}const timeout=setTimeout(()=>controller.abort(),timeoutMs);let r,onAbort;const abortGuard=new Promise((_,reject)=>{onAbort=()=>{const err=Error(uploadCancelled||ended?tr("Đã hủy tải.","Upload cancelled."):tr("Hết thời gian kết nối.","Request timed out."));err.name="AbortError";err.retryable=!uploadCancelled&&!ended;reject(err)};if(controller.signal.aborted)onAbort();else controller.signal.addEventListener("abort",onAbort,{once:true})});try{const pendingFetch=fetch(path,{...fetchOpts,headers,cache:"no-store",signal:controller.signal});pendingFetch.catch(()=>{});r=await Promise.race([pendingFetch,abortGuard])}finally{clearTimeout(timeout);controller.signal.removeEventListener("abort",onAbort);sourceSignal?.removeEventListener("abort",relayAbort)};if(r.status===403||r.status===401){endSession();throw Error(tr("Phiên hết hạn hoặc mã QR không hợp lệ.","Session expired or invalid QR."))}if(!r.ok){let code="";if((r.headers.get("content-type")||"").includes("application/json")){try{code=(await r.json()).code}catch{}}const labels={history_unavailable:tr("Không đọc được lịch sử trên Windows.","Windows history is unavailable."),upload_busy:tr("Thiết bị khác đang giữ lượt tải.","Another device owns the upload."),invalid_file:tr("Thông tin tệp không hợp lệ.","Invalid file metadata."),incomplete_file:tr("Tệp chưa tải đủ.","File upload is incomplete."),invalid_offset:tr("Dữ liệu tải lên không đúng vị trí.","Incorrect upload offset."),invalid_text:tr("Nhập văn bản hợp lệ (tối đa 64 KiB UTF-8).","Enter valid text (up to 64 KiB UTF-8)."),stale_item:tr("Nội dung đã thay đổi trên Windows. Bấm Làm mới.","Item changed on Windows. Refresh."),save_failed:tr("Không lưu được văn bản trên Windows.","Could not save text on Windows."),invalid_framing:tr("Định dạng dữ liệu HTTP không hợp lệ.","Invalid HTTP upload framing.")};const error=Error(labels[code]||(r.status===507?tr("Không thể ghi tệp. Kiểm tra dung lượng đĩa.","Cannot write file. Check available disk space."):tr("Không thể truyền dữ liệu (HTTP "+r.status+").","Transfer failed (HTTP "+r.status+").")));error.code=code;error.http=r.status;error.retryable=r.status===408||r.status===429||r.status>=500;throw error}return r}
function sessionStatus(data){deadline=data.seconds==null?null:Date.now()+data.seconds*1000;if(document.activeElement!==$("minutes"))$("minutes").value=data.minutes;restoreDestination(data.destination);}
function update(data){theme(data.theme);ready=true;list=data.items;sessionStatus(data);render();msg(list.length+tr(" mục đã chia sẻ"," shared items"))}
function endSession(){clearSessionKey();ended=true;if(uploading){uploadCancelled=true;currentUploadAbort?.abort();if(currentXHR)currentXHR.abort();}ready=false;list=[];render();$("timer").textContent="—";msg(tr("Đã kết thúc phiên. Quét QR mới để kết nối.","Session ended. Scan a new QR."));setBusy(false)}
async function run(change){if(ended)return;if(uploading&&change&&["duration","stop"].includes(change.action)){try{const data=await (await request("/api",{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify(change)})).json();if(change.action==="stop"){uploadCancelled=true;if(currentXHR)currentXHR.abort();endSession()}else sessionStatus(data)}catch(e){msg(e.message,true)}return}if(busy)return;setBusy(true);msg(tr("Đang xử lý…","Working…"));try{const opts=change?{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify(change)}:{};const data=await (await request("/api",opts)).json();if(change&&change.action==="stop"){endSession();return}update(data);if(change&&change.action==="add")input.value="";if(change&&change.action==="duration"){$("minutes").blur();$("minutes").value=data.minutes}}catch(e){msg(e.message,true)}finally{setBusy(false)}}
async function transfer(item,asset,preview,container){if(busy)return;setBusy(true);msg(tr("Đang tải…","Downloading…"));try{const path="/asset/"+item.id+"/"+asset.index;if(preview){const r=await request(path);const u=URL.createObjectURL(new Blob([await r.arrayBuffer()],{type:asset.mime}));const im=node("img",undefined,"preview");im.alt=asset.name;im.src=u;container.replaceChildren(im);urls.push(u);msg(tr("Đã tải ảnh","Image loaded"))}else{const ticket=await (await request(path,{method:"POST"})).text();if(!/^[0-9a-f-]{36}$/i.test(ticket))throw Error("Invalid download ticket");const a=node("a");a.href="/download/"+ticket;a.download=asset.name;document.body.append(a);a.click();a.remove();msg(tr("Đã chuyển sang trình tải tệp","Download handed to browser"))}}catch(e){msg(e.message,true)}finally{setBusy(false)}}
function pumpPreviews(){if(uploading||ended)return;while(previewActive<1&&previewQueue.length){const job=previewQueue.shift();if(job.epoch!==previewEpoch||!job.target.isConnected)continue;previewActive++;loadPreview(job).finally(()=>{previewActive--;pumpPreviews()})}}
async function loadPreview(job){const {item,asset,target,epoch}=job;try{const r=await request("/thumbnail/"+item.id+"/"+asset.index);const blob=await r.blob();if(epoch!==previewEpoch||!target.isConnected||ended)return;const u=URL.createObjectURL(blob);urls.push(u);const im=node("img",undefined,"preview");im.alt=asset.name;im.decoding="async";im.src=u;const label=node("span",undefined,"media-label");if(asset.mediaKind==="video")setIconText(label,"play",tr("Video","Video"));else label.textContent=tr("Ảnh","Image");target.replaceChildren(im,label);target.onclick=()=>transfer(item,asset,false,null)}catch(e){if(epoch!==previewEpoch||!target.isConnected)return;target.replaceChildren(node("div",tr("Không có ảnh xem trước · tải tệp gốc","Preview unavailable · download original"),"media-placeholder"));target.onclick=()=>transfer(item,asset,false,null)}}
function autoPreview(item,asset){const target=node("div",undefined,"media-preview");target.append(node("div",asset.mediaKind==="video"?tr("Đang tạo thumbnail video…","Generating video thumbnail…"):tr("Đang tải ảnh…","Loading image…"),"media-placeholder"));target.onclick=()=>transfer(item,asset,false,null);const job={item,asset,target,epoch:previewEpoch};target._previewJob=job;if(previewObserver)previewObserver.observe(target);else{previewQueue.push(job);queueMicrotask(pumpPreviews)}return target}
function bytes(n){return n<1024?n+" B":n<1048576?(n/1024).toFixed(1)+" KB":(n/1048576).toFixed(1)+" MB"}
let toastTimer;
function toast(text){let t=$("toast");if(!t){t=node("div",undefined,"toast");t.id="toast";t.setAttribute("role","status");document.body.append(t)}t.textContent=text;t.hidden=false;clearTimeout(toastTimer);toastTimer=setTimeout(()=>t.hidden=true,2500)}
function selectText(element){const selection=window.getSelection(),range=document.createRange();range.selectNodeContents(element);selection.removeAllRanges();selection.addRange(range)}
async function copyText(text,element){
 selectText(element);let copied=false;
 if(navigator.clipboard&&window.isSecureContext){try{await navigator.clipboard.writeText(text);copied=true}catch{}}
 if(!copied){try{copied=document.execCommand("copy")}catch{}}
 if(copied){toast(tr("Đã sao chép","Copied"));msg(tr("Đã sao chép","Copied"))}
 else{toast(tr("Chọn Sao chép trong menu điện thoại","Choose Copy in your phone's menu"));msg(tr("Trình duyệt không cho sao chép tự động. Chọn Sao chép trên phần văn bản đã bôi đen.","Automatic copy is unavailable. Choose Copy on the selected text."),true)}
}
async function copyAsset(item,asset){
 if(busy)return;
 if(!window.isSecureContext||!navigator.clipboard||!navigator.clipboard.write||typeof ClipboardItem!=="function"){
  const hint=tr("Trình duyệt không hỗ trợ sao chép tệp tại địa chỉ này. Hãy dùng Tải xuống.","This browser cannot copy files on this address. Use Download.");toast(hint);msg(hint,true);return
 }
 setBusy(true);
 try{
  const isImage=asset.mediaKind==="image",mime=isImage?"image/png":asset.mime;
  if(!isImage&&typeof ClipboardItem.supports==="function"&&!ClipboardItem.supports(mime))throw Error("unsupported");
  const data=(async()=>{const r=await request("/asset/"+item.id+"/"+asset.index);const blob=await r.blob();if(!isImage)return new Blob([blob],{type:mime});
   if(asset.mime==="image/png")return new Blob([blob],{type:"image/png"});
   const url=URL.createObjectURL(blob);try{const img=new Image();img.src=url;await img.decode();const canvas=document.createElement("canvas");canvas.width=img.naturalWidth;canvas.height=img.naturalHeight;const context=canvas.getContext("2d");if(!context)throw Error("canvas");context.drawImage(img,0,0);return await new Promise((resolve,reject)=>canvas.toBlob(b=>b?resolve(b):reject(Error("image")),"image/png"))}finally{URL.revokeObjectURL(url)}})();
  data.catch(()=>{});await navigator.clipboard.write([new ClipboardItem({[mime]:data})]);toast(tr("Đã sao chép","Copied"));msg(tr("Đã sao chép","Copied"));
 }catch{const hint=tr("Không thể sao chép tệp này trên trình duyệt. Hãy dùng Tải xuống.","This browser cannot copy this file. Use Download.");toast(hint);msg(hint,true)}finally{setBusy(false)}
}
function editCard(card,item){const area=node("textarea");area.value=item.text;const row=node("div",undefined,"row");row.append(btn(tr("Lưu","Save"),()=>run({action:"edit",id:item.id,text:area.value,revision:item.revision}),"primary"),btn(tr("Hủy","Cancel"),()=>render()));card.replaceChildren(area,row);area.focus()}
function render(){previewEpoch++;previewQueue=[];if(previewObserver)previewObserver.disconnect();previewObserver=typeof IntersectionObserver==="function"?new IntersectionObserver(entries=>{for(const e of entries){if(!e.isIntersecting)continue;previewObserver.unobserve(e.target);const job=e.target._previewJob;if(job&&job.epoch===previewEpoch)previewQueue.push(job)}pumpPreviews()},{rootMargin:"300px"}):null;for(const u of urls)URL.revokeObjectURL(u);urls=[];items.replaceChildren();const query=$("search").value.toLowerCase();const shown=list.filter(x=>(x.title+" "+x.text+" "+x.app+" "+x.kind+" "+x.assets.map(a=>a.name).join(" ")).toLowerCase().includes(query));if(!shown.length){items.append(node("div",tr("Chưa có mục phù hợp","No matching items"),"empty"));return}
for(const x of shown){const card=node("article"),head=node("div",undefined,"head"),meta=node("div");
const files=x.assets.filter(a=>a.format==="file");
const firstFile=files[0]||null;
const ext=firstFile&&firstFile.name.includes(".")?firstFile.name.split(".").pop().toUpperCase().slice(0,4):"";
const glyphText=(x.kind==="Files"&&ext)?ext:({Text:"Aa","Rich text":"RT",Image:"IMG",Files:"FILE",Other:"•••"})[x.kind]||"•••";
const icon=node("span",glyphText,"glyph");
const isGenericFileTitle=!x.title||x.title==="Tệp / thư mục"||x.title==="Files / folders";
const displayTitle=(x.kind==="Files"&&firstFile&&isGenericFileTitle)?(firstFile.name+(files.length>1?" (+"+(files.length-1)+")":"")):x.title;
const subParts=[x.app||"OCP"];
if(x.kind==="Files"&&firstFile)subParts.push(files.length>1?(files.length+" "+tr("tệp","files")):bytes(firstFile.size));
const title=node("div",displayTitle,"title");meta.append(title,node("small",subParts.join(" · ")));
head.append(icon,meta,node("span",ext||x.kind,"pill"));card.append(head);
let snippet=null;if(x.text&&x.kind!=="Files"){snippet=node("div",x.text,"snippet");card.append(snippet)}
const seen=new Set();for(const a of x.assets.filter(a=>a.preview)){const group=a.format==="file"?"file:"+a.index:(a.name.match(/^clipboard-\d+-/)||[a.name])[0];if(seen.has(group))continue;seen.add(group);card.append(autoPreview(x,a))}
const imageAsset=x.kind==="Image"&&(x.assets.find(a=>a.mediaKind==="image"&&a.mime==="image/png")||x.assets.find(a=>a.mediaKind==="image"));
if(files.length>1){for(const a of files){const row=node("div",undefined,"row actions");row.append(node("small",a.name+" · "+bytes(a.size)),btn(tr("Tải xuống","Download"),()=>transfer(x,a,false,null)));card.append(row)}}
if(x.assets.length>1||(x.assets.length===1&&x.kind!=="Files"&&x.kind!=="Image")){const details=node("details"),summary=node("summary",tr("Định dạng và tệp gốc","Original formats and files")+" ("+x.assets.length+")");details.append(summary);for(const a of x.assets){const r=node("div",undefined,"asset"),d=node("div");d.append(node("div",a.name),node("small",a.format+" · "+bytes(a.size)));r.append(d,btn(tr("Tải","Download"),()=>transfer(x,a,false,null)));details.append(r)}card.append(details)}
if(x.omitted)card.append(node("div",tr("Một số tệp không truy cập được, là thư mục hoặc vượt số định dạng hỗ trợ.","Some files are unavailable, folders or exceed the supported format count."),"hint"));
const actions=node("div",undefined,"row actions");
if(x.kind==="Files"&&files.length===1){actions.append(btn(tr("Tải xuống","Download"),()=>transfer(x,firstFile,false,null),"primary"));if(firstFile.mediaKind==="image")actions.append(btn(tr("Sao chép","Copy"),()=>copyAsset(x,firstFile)))}
else if(imageAsset){actions.append(btn(tr("Sao chép","Copy"),()=>copyAsset(x,imageAsset),"primary"),btn(tr("Tải xuống","Download"),()=>transfer(x,imageAsset,false,null)))}
else if(x.text){actions.append(btn(tr("Sao chép","Copy"),()=>copyText(x.text,snippet),"primary"))}
if(x.editable)actions.append(btn(tr("Sửa","Edit"),()=>editCard(card,x)));
actions.append(btn(tr("Đổi tên","Rename"),()=>{const v=prompt(tr("Tên mới","New name"),displayTitle);if(v!==null)run({action:"rename",id:x.id,text:v,revision:x.revision})}),btn(tr("Xóa","Delete"),()=>{if(confirm(tr("Xóa mục này trên Windows?","Delete this item on Windows?")))run({action:"delete",id:x.id,revision:x.revision})},"danger"));
card.append(actions);items.append(card)}}
$("duration").onclick=()=>{const v=$("minutes").value.trim();if(!/^[0-9]+$/.test(v)||/^0+$/.test(v)){msg(tr("Nhập số phút lớn hơn 0.","Enter positive minutes."),true);return}run({action:"duration",text:v})};$("minutes").onkeydown=e=>{if(e.key==="Enter"){e.preventDefault();$("duration").click()}};$("unlimited").onclick=()=>run({action:"duration",text:"0"});$("stop").onclick=()=>{if(confirm(tr("Dừng chia sẻ trên Windows?","Stop sharing on Windows?")))run({action:"stop"})};
$("add").onclick=()=>{if(input.value.trim())run({action:"add",text:input.value})};$("refresh").onclick=()=>run();$("search").oninput=render;$("upload").onclick=()=>{$("files").value="";$("files").click()};$("folderupload").onclick=()=>$("folders").click();
const isFileDrag=e=>Array.from(e.dataTransfer?.types||[]).includes("Files");
let dragDepth=0;
document.addEventListener("dragover",e=>{if(isFileDrag(e)){e.preventDefault();e.dataTransfer.dropEffect=busy&&!uploading||!ready||ended?"none":"copy"}});
document.addEventListener("drop",e=>{if(isFileDrag(e))e.preventDefault()});
$("dropzone").addEventListener("dragenter",e=>{if(!isFileDrag(e))return;e.preventDefault();dragDepth++;if(!busy&&ready&&!ended)$("dropzone").classList.add("drag-over")});
$("dropzone").addEventListener("dragleave",e=>{if(!isFileDrag(e))return;if(--dragDepth<=0){dragDepth=0;$("dropzone").classList.remove("drag-over")}});
$("dropzone").addEventListener("drop",e=>{if(!isFileDrag(e))return;e.preventDefault();dragDepth=0;$("dropzone").classList.remove("drag-over");if((busy&&!uploading)||!ready||ended)return;const dt=e.dataTransfer,its=Array.from(dt.items||[]).filter(x=>x.kind==="file");const handles=its.map(x=>({entry:x.webkitGetAsEntry?.()||null,file:x.getAsFile()}));const fallback=Array.from(dt.files||[]);uploadFiles(async()=>{const files=[];if(!handles.length)return fallback;for(const h of handles){if(h.entry?.isDirectory){const entries=[];await walkDropEntry(h.entry,"",entries);files.push(await zipFolder(h.entry.name,entries))}else if(h.file)files.push(h.file);else if(h.entry?.isFile)files.push(await readDropFile(h.entry));else throw Error(tr("Không đọc được mục kéo thả.","Cannot read dropped item."))}return files})});
function uploadAck(value){const text=String(value).trim();if(!/^\d+$/.test(text)||!Number.isSafeInteger(Number(text))){const err=Error("Invalid upload acknowledgement");err.retryable=true;throw err}return Number(text)}
function readUploadSlice(file,offset,end,preferReader){const piece=file.slice(offset,end);const read=()=>new Promise((resolve,reject)=>{const reader=new FileReader();currentXHR=reader;const sig=currentUploadAbort?.signal;const abortRead=()=>{try{reader.abort()}catch{}};const done=()=>{clearTimeout(timer);sig?.removeEventListener("abort",abortRead);if(currentXHR===reader)currentXHR=null};const timer=setTimeout(()=>{abortRead();reject(Error(tr("Đọc tệp quá thời gian.","File read timed out.")))},60000);reader.onload=()=>{done();resolve(reader.result)};reader.onerror=()=>{done();reject(reader.error||Error("File read failed"))};reader.onabort=()=>{done();reject(Error(tr("Đã hủy hoặc gián đoạn đọc tệp.","File read cancelled or interrupted.")))};if(sig){if(sig.aborted){done();reject(Error(tr("Đã hủy tải.","Upload cancelled.")));return}sig.addEventListener("abort",abortRead,{once:true})}try{reader.readAsArrayBuffer(piece)}catch(e){done();reject(e)}});const direct=async()=>{let timer,onAbort;const sig=currentUploadAbort?.signal;try{const abortWait=new Promise((_,reject)=>{onAbort=()=>reject(Error(tr("Đã hủy tải.","Upload cancelled.")));if(sig){if(sig.aborted)onAbort();else sig.addEventListener("abort",onAbort,{once:true})}});return await Promise.race([piece.arrayBuffer(),abortWait,new Promise((_,reject)=>{timer=setTimeout(()=>reject(Error(tr("Đọc tệp quá thời gian.","File read timed out."))),60000)})])}finally{clearTimeout(timer);sig?.removeEventListener("abort",onAbort)}};return (async()=>{let buffer;try{buffer=preferReader&&typeof FileReader==="function"?await read():await direct()}catch(e){checkUploadCancelled();if(typeof FileReader!=="function"||typeof piece.arrayBuffer!=="function")throw e;buffer=preferReader?await direct():await read()}checkUploadCancelled();if(!buffer||buffer.byteLength!==end-offset)throw Error(tr("Không đọc đủ dữ liệu tệp. Chọn lại tệp gốc.","Could not read the complete file. Select the original file again."));return buffer})()}
function zipName(name){if(!name||name==="."||name===".."||/[\/\\\u0000]/.test(name))throw Error(tr("Tên tệp hoặc thư mục không hợp lệ.","Invalid file or folder name."));return name}
function checkUploadCancelled(){if(uploadCancelled||ended)throw Error(tr("Đã hủy tải.","Upload cancelled."))}
function readDropFile(entry){return new Promise((resolve,reject)=>entry.file(resolve,reject))}
async function walkDropEntry(entry,parent,entries){checkUploadCancelled();const path=parent+zipName(entry.name);if(entry.isFile){entries.push({path,file:await readDropFile(entry)});return}if(!entry.isDirectory)throw Error(tr("Không hỗ trợ mục này.","Unsupported dropped item."));entries.push({path:path+"/",file:null});const reader=entry.createReader();for(;;){const batch=await new Promise((resolve,reject)=>reader.readEntries(resolve,reject));if(!batch.length)break;for(const child of batch)await walkDropEntry(child,path+"/",entries)}}
const zipCRC=Array.from({length:256},(_,n)=>{let c=n;for(let k=0;k<8;k++)c=(c&1)?(0xedb88320^(c>>>1)):(c>>>1);return c>>>0});
async function zipCRC32(file){let crc=0xffffffff;for(let pos=0;pos<file.size;pos+=1024*1024){checkUploadCancelled();const bytes=new Uint8Array(await file.slice(pos,Math.min(file.size,pos+1024*1024)).arrayBuffer());for(const b of bytes)crc=zipCRC[(crc^b)&255]^(crc>>>8)}return (crc^0xffffffff)>>>0}
function zipHeader(n){const b=new Uint8Array(n),v=new DataView(b.buffer);return {b,u16:(o,x)=>v.setUint16(o,x,true),u32:(o,x)=>v.setUint32(o,x,true),u64:(o,x)=>v.setBigUint64(o,BigInt(x),true)}}
function zip64Extra(values){if(!values.length)return new Uint8Array(0);const h=zipHeader(4+8*values.length);h.u16(0,1);h.u16(2,8*values.length);values.forEach((v,i)=>h.u64(4+i*8,v));return h.b}
async function zipFolder(root,entries){zipName(root);checkUploadCancelled();const max=0xffffffff,parts=[],central=[],seen=new Set();let offset=0,centralSize=0;if(!entries.length)entries=[{path:root+"/",file:null}];for(const entry of entries){checkUploadCancelled();const path=entry.path,dir=entry.file===null,segments=path.replace(/\/$/,"").split("/");if(segments[0]!==root||seen.has(path))throw Error(tr("Cấu trúc thư mục không hợp lệ.","Invalid folder structure."));segments.forEach(zipName);seen.add(path);const name=new TextEncoder().encode(path),size=dir?0:entry.file.size;if(name.length>65535||!Number.isSafeInteger(size)||size<0)throw Error(tr("Tệp không hợp lệ hoặc tên quá dài.","Invalid file or path too long."));msg(tr("Đang đóng ZIP: ","Preparing ZIP: ")+path);const crc=dir?0:await zipCRC32(entry.file);const bigSize=size>=max,bigOffset=offset>=max,localExtra=zip64Extra(bigSize?[size,size]:[]),centralExtra=zip64Extra([...(bigSize?[size,size]:[]),...(bigOffset?[offset]:[])]);const local=zipHeader(30);local.u32(0,0x04034b50);local.u16(4,bigSize?45:20);local.u16(6,0x800);local.u16(12,0x21);local.u32(14,crc);local.u32(18,bigSize?max:size);local.u32(22,bigSize?max:size);local.u16(26,name.length);local.u16(28,localExtra.length);const c=zipHeader(46);c.u32(0,0x02014b50);c.u16(4,0x033f);c.u16(6,bigSize||bigOffset?45:20);c.u16(8,0x800);c.u16(14,0x21);c.u32(16,crc);c.u32(20,bigSize?max:size);c.u32(24,bigSize?max:size);c.u16(28,name.length);c.u16(30,centralExtra.length);c.u32(38,dir?0x41ed0010:0x81a40000);c.u32(42,bigOffset?max:offset);parts.push(local.b,name,localExtra);if(!dir)parts.push(entry.file);central.push(c.b,name,centralExtra);centralSize+=46+name.length+centralExtra.length;offset+=30+name.length+localExtra.length+size;if(!Number.isSafeInteger(offset))throw Error("ZIP exceeds browser size range")}for(const part of central)parts.push(part);const count=entries.length,needs64=count>=65535||centralSize>=max||offset>=max;if(needs64){const e=zipHeader(56);e.u32(0,0x06064b50);e.u64(4,44);e.u16(12,45);e.u16(14,45);e.u64(24,count);e.u64(32,count);e.u64(40,centralSize);e.u64(48,offset);const l=zipHeader(20);l.u32(0,0x07064b50);l.u64(8,offset+centralSize);l.u32(16,1);parts.push(e.b,l.b)}const end=zipHeader(22);end.u32(0,0x06054b50);end.u16(8,Math.min(count,65535));end.u16(10,Math.min(count,65535));end.u32(12,Math.min(centralSize,max));end.u32(16,Math.min(offset,max));parts.push(end.b);const blob=new Blob(parts,{type:"application/zip"});return {name:root+".zip",size:blob.size,slice:(a,b)=>blob.slice(a,b)}}
async function zipPickedFolders(files){const groups=new Map();for(const file of files){checkUploadCancelled();const path=file.webkitRelativePath;if(!path)throw Error(tr("Trình duyệt không cung cấp đường dẫn thư mục.","Browser did not provide a folder path."));const names=path.split("/");names.forEach(zipName);if(names.length<2)throw Error("Invalid folder path");const root=names[0];if(!groups.has(root))groups.set(root,[]);groups.get(root).push({path,file})}const result=[];for(const [root,entries] of groups)result.push(await zipFolder(root,entries));return result}
function recoverableTransportError(error){const s=error?.http,code=String(error?.code||""),m=String(error?.message||error);if(code==="stale_request"||s===401||s===403||s===422||/auth|session_conflict/i.test(code+" "+m))return false;if(s!=null)return [408,429,502,503,504].includes(s);return /network|fetch|timeout|timed out|disconnect|abort|stall|load failed|connection/i.test(m)}
function newUploadRequestID(){return Date.now().toString(36)+"-"+Math.random().toString(36).slice(2)+"-"+Math.random().toString(36).slice(2)}
let uploadSelectionGeneration=0;
function nextUploadSelection(){uploadSelectionGeneration=Math.max(Date.now()*1000,uploadSelectionGeneration+1);return uploadSelectionGeneration}
async function uploadFiles(prepare){
 if(!ready||ended)return;
 const selection=nextUploadSelection(),selectionID=newUploadRequestID();
 if(uploading){uploadCancelled=true;currentUploadAbort?.abort();if(currentXHR)try{currentXHR.abort()}catch{};while(uploading&&selection===uploadSelectionGeneration)await new Promise(r=>setTimeout(r,10))}
 if(selection!==uploadSelectionGeneration||busy||ended)return;
 uploading=true;uploadCancelled=false;$("cancelupload").textContent=tr("Hủy tải","Cancel upload");setBusy(true);let upload=null;
 const uploadAbortController=new AbortController();currentUploadAbort=uploadAbortController;
 try{
  const files=await prepare();checkUploadCancelled();
  const isIOS=/iPhone|iPad|iPod/i.test(navigator.userAgent)||(navigator.platform==="MacIntel"&&navigator.maxTouchPoints>1);
  const isSafari=/Safari/i.test(navigator.userAgent)&&!/Chrome|Chromium|CriOS|Edg|OPR|Android|Firefox|FxiOS/i.test(navigator.userAgent);
  for(const f of files){
   checkUploadCancelled();msg(tr("Đang chuẩn bị tệp: ","Preparing file: ")+f.name);
   let parallel=f.size>=16*1048576,lanes=8;
   if(parallel){try{const cap=await (await request("/upload/capabilities",{method:"POST",timeoutMs:8000})).json();parallel=cap.version===2&&cap.parallelSegments===true;lanes=Math.min(8,Number(cap.maxConnections)||8)}catch{parallel=false}}
   const dest=validDestination($("uploaddestination")?.value)?$("uploaddestination").value:"clipboard";
   const startHeaders={"X-OCP-Filename":encodeURIComponent(f.name),"X-OCP-Size":String(f.size),"X-OCP-Request-ID":newUploadRequestID(),"X-OCP-New-Selection":"1","X-OCP-Selection-Generation":String(selection),"X-OCP-Selection-ID":selectionID,"X-OCP-Destination":dest,...(parallel?{"X-OCP-Parallel":"2"}:{})};
   upload=await (await request("/upload/start",{method:"POST",headers:startHeaders})).text();
   const path="/upload/"+upload,chunk=4*1048576,started=Date.now();
   let committed=0,lastPaint=0;
   const paint=(n)=>{const now=Date.now();if(n>0&&n<f.size&&now-lastPaint<150)return;lastPaint=now;const mbps=(n/Math.max(1,now-started)/1000).toFixed(1);msg(tr("Đã nhận: ","Received: ")+f.name+" · "+bytes(n)+" / "+bytes(f.size)+" · "+(f.size?Math.floor(n/f.size*100):100)+"% · "+mbps+" MB/s")};
   paint(0);
   if(parallel){
    const offsets=[];for(let off=0;off<f.size;off+=chunk)offsets.push(off);
    let idx=0;
    const worker=async()=>{
     while(idx<offsets.length){
      checkUploadCancelled();
      const off=offsets[idx++],end=Math.min(f.size,off+chunk);
      const data=(isIOS||isSafari)?await readUploadSlice(f,off,end,isIOS):f.slice(off,end);
      for(let att=0;att<5;att++){
       checkUploadCancelled();
       try{const r=await request(path+"/"+off,{method:"POST",headers:{"Content-Type":"application/octet-stream"},body:data,timeoutMs:60000});if(uploadAck(await r.text())!==end)throw Error("Unexpected ack");committed+=end-off;paint(committed);break}
       catch(e){if(att===4||!recoverableTransportError(e))throw e;await new Promise(r=>setTimeout(r,300*(att+1)))}
      }
     }
    };
    const nWorkers=Math.min(lanes,offsets.length,isIOS?4:8);
    await Promise.all(Array.from({length:nWorkers},worker));
   }else{
    for(let off=0;off<f.size;off+=chunk){
     checkUploadCancelled();const end=Math.min(f.size,off+chunk);
     const buf=await readUploadSlice(f,off,end,isIOS);
     for(let att=0;att<5;att++){
      checkUploadCancelled();
      try{const r=await request(path+"/"+off,{method:"POST",headers:{"Content-Type":"application/octet-stream"},body:buf,timeoutMs:120000});if(uploadAck(await r.text())!==end)throw Error("Unexpected ack");committed=end;paint(committed);break}
      catch(e){if(att===4||!recoverableTransportError(e))throw e;await new Promise(r=>setTimeout(r,400*(att+1)))}
     }
    }
   }
   msg(tr("Đang lưu tệp trên Windows: ","Saving file on Windows: ")+f.name);
   const result=await (await request(path+"/finish",{method:"POST",timeoutMs:120000})).json();
   upload=null;update(result);toast(tr("Đã gửi xong: ","Uploaded: ")+f.name);
  }
 }catch(e){
  if(upload&&!ended){try{await request("/upload/"+upload+"/cancel",{method:"POST",timeoutMs:3000})}catch{}}
  if(!ended)msg(e.message,true);
 }finally{uploading=false;currentXHR=null;if(currentUploadAbort===uploadAbortController)currentUploadAbort=null;$("files").value="";$("folders").value="";setBusy(false);pumpPreviews()}
}
if($("uploaddestination")){$("uploaddestination").value=localDestination()||"clipboard";$("uploaddestination").addEventListener("change",()=>persistDestination($("uploaddestination").value))}
$("files").onchange=()=>{const files=Array.from($("files").files);return uploadFiles(async()=>files)};
$("folders").onchange=()=>{const files=Array.from($("folders").files);return uploadFiles(async()=>zipPickedFolders(files))};
setInterval(()=>{if(ended||!ready)return;if(deadline===null){$("timer").innerHTML=ICONS.infinity;return}const sec=Math.max(0,Math.ceil((deadline-Date.now())/1000));$("timer").textContent=String(Math.floor(sec/60)).padStart(2,"0")+":"+String(sec%60).padStart(2,"0")},1000);
setInterval(async()=>{if(!ready||ended||uploading)return;try{const r=await fetch("/session",{headers:{Authorization:"Bearer "+key,"X-OCP-Device-ID":deviceID},cache:"no-store"});if(ended)return;if(r.status===403||r.status===401){endSession();return}if(r.ok)sessionStatus(await r.json())}catch{}},5000);
setBusy(false);if(validKey(key))run();else endSession();
</script></body></html>)OCPWEB";

// Minimal JSON string field parser for /api POST payloads.
static bool jsonGetString(const std::string& json, const char* field, std::string& out) {
  std::string needle = std::string("\"") + field + "\"";
  size_t pos = json.find(needle);
  if (pos == std::string::npos) return false;
  pos = json.find(':', pos + needle.size());
  if (pos == std::string::npos) return false;
  pos++;
  while (pos < json.size() && (json[pos] == ' ' || json[pos] == '\t' || json[pos] == '\r' || json[pos] == '\n')) pos++;
  if (pos >= json.size() || json[pos] != '"') return false;
  pos++;
  out.clear();
  while (pos < json.size()) {
    char c = json[pos++];
    if (c == '"') return true;
    if (c == '\\' && pos < json.size()) {
      char e = json[pos++];
      if (e == '"' || e == '\\' || e == '/') out += e;
      else if (e == 'n') out += '\n';
      else if (e == 'r') out += '\r';
      else if (e == 't') out += '\t';
      else if (e == 'b') out += '\b';
      else if (e == 'f') out += '\f';
      else if (e == 'u' && pos + 4 <= json.size()) {
        unsigned cp = 0;
        for (int i = 0; i < 4; i++) {
          char h = json[pos++];
          cp <<= 4;
          if (h >= '0' && h <= '9') cp |= unsigned(h - '0');
          else if (h >= 'a' && h <= 'f') cp |= unsigned(h - 'a' + 10);
          else if (h >= 'A' && h <= 'F') cp |= unsigned(h - 'A' + 10);
        }
        // Handle UTF-16 surrogate pairs
        if (cp >= 0xD800 && cp <= 0xDBFF && pos + 6 <= json.size() && json[pos] == '\\' && json[pos + 1] == 'u') {
          pos += 2;
          unsigned lo = 0;
          for (int i = 0; i < 4; i++) {
            char h = json[pos++];
            lo <<= 4;
            if (h >= '0' && h <= '9') lo |= unsigned(h - '0');
            else if (h >= 'a' && h <= 'f') lo |= unsigned(h - 'a' + 10);
            else if (h >= 'A' && h <= 'F') lo |= unsigned(h - 'A' + 10);
          }
          if (lo >= 0xDC00 && lo <= 0xDFFF) cp = 0x10000 + (((cp - 0xD800) << 10) | (lo - 0xDC00));
        }
        if (cp < 0x80) out += (char)cp;
        else if (cp < 0x800) { out += (char)(0xC0 | (cp >> 6)); out += (char)(0x80 | (cp & 0x3F)); }
        else if (cp < 0x10000) { out += (char)(0xE0 | (cp >> 12)); out += (char)(0x80 | ((cp >> 6) & 0x3F)); out += (char)(0x80 | (cp & 0x3F)); }
        else { out += (char)(0xF0 | (cp >> 18)); out += (char)(0x80 | ((cp >> 12) & 0x3F)); out += (char)(0x80 | ((cp >> 6) & 0x3F)); out += (char)(0x80 | (cp & 0x3F)); }
      }
    } else {
      out += c;
    }
  }
  return false;
}

struct Session {
  std::mutex mutex;
  std::atomic<bool> stopFlag{false};
  std::atomic<bool> connected{false};
  std::string genID;
  std::string token;
  std::string localIP;
  std::string address;
  Mode effectiveMode = MODE_LOCAL;
  int durationMinutes = 5;
  bool unlimited = false;
  ULONGLONG expiresTick = 0;
  SOCKET listener = INVALID_SOCKET;
  uint16_t port = 0;

  // Tunnel state
  CloudStage cloudStage = STAGE_NONE;
  int64_t downloadedBytes = 0;
  int64_t downloadTotal = 0;
  ULONGLONG connectingSince = 0;
  double connectionBudget = kInternetTimeoutSec;
  bool allowLocalFallback = false;
  bool allowDownload = false;
  bool connectionFailed = false;
  std::wstring notice;
  HANDLE tunnelProc = nullptr;
  HANDLE tunnelJob = nullptr;
  std::wstring tunnelTempDir;

  // Shared clipboard snapshots & state
  std::vector<SharedClip> shared;
  std::map<std::string, std::string> deviceMap;
  std::map<std::string, ULONGLONG> deviceLastSeen;
  static constexpr ULONGLONG kConnectedDeviceTtlMs = 45000ULL;
  std::vector<std::string> connectedDevices;
  std::map<std::string, DownloadTicket> tickets;
  std::map<std::string, Bytes> thumbCache;
  size_t thumbCacheBytes = 0;
  std::shared_ptr<ActiveUpload> upload;
  std::set<std::string> completedUploads;

  bool active() const {
    if (stopFlag.load()) return false;
    if (!address.empty() && !unlimited && expiresTick > 0 && GetTickCount64() >= expiresTick) return false;
    return true;
  }

  double remainingSeconds() const {
    if (unlimited || durationMinutes == 0) return -1.0;
    ULONGLONG now = GetTickCount64();
    if (expiresTick <= now) return 0.0;
    return double(expiresTick - now) / 1000.0;
  }

  void applyDuration(int mins) {
    durationMinutes = max(0, mins);
    unlimited = (durationMinutes == 0);
    if (!address.empty()) {
      expiresTick = unlimited ? 0 : (GetTickCount64() + ULONGLONG(durationMinutes) * 60000ULL);
    }
    saveSavedDuration(durationMinutes);
  }

  void killTunnelLocked() {
    if (tunnelProc) {
      TerminateProcess(tunnelProc, 0);
      CloseHandle(tunnelProc);
      tunnelProc = nullptr;
    }
    if (tunnelJob) {
      CloseHandle(tunnelJob);
      tunnelJob = nullptr;
    }
    if (!tunnelTempDir.empty()) {
      WIN32_FIND_DATAW fd{};
      HANDLE h = FindFirstFileW((tunnelTempDir + L"\\*").c_str(), &fd);
      if (h != INVALID_HANDLE_VALUE) {
        do {
          if (wcscmp(fd.cFileName, L".") && wcscmp(fd.cFileName, L"..")) {
            DeleteFileW((tunnelTempDir + L"\\" + fd.cFileName).c_str());
          }
        } while (FindNextFileW(h, &fd));
        FindClose(h);
      }
      RemoveDirectoryW(tunnelTempDir.c_str());
      tunnelTempDir.clear();
    }
  }
};

// Persistent UI & Session state (session survives hiding the QR window, just like macOS!)
static std::shared_ptr<Session> gSession;
static ocpqr::Matrix gQR;
static std::string gQRUrl;
static HWND gDialog = nullptr;
static Mode gSelectedMode = MODE_AUTO;
static bool gConsent = false;
static bool gAllowFallback = false;
static bool gConnectionFailed = false;
static std::wstring gNotice;
static int gDurationMinutes = 5;
static int gTypeFilter = 0; // 0=All, 1=Text, 2=Rich text, 3=Image, 4=Files, 5=Other
static std::wstring gSearchText;
static std::set<std::wstring> gSelectedUIDs;
static std::vector<size_t> gVisibleClipIdx;
static int gHoverRow = -1;
static int gLinkCopyState = 0; // 0=idle, 1=copied, -1=failed
static int gFirewallState = 0; // 0=idle, 1=allowed, -1=cancelled
static bool gActiveLayout = false;
static int gLastLayoutDevCount = 0;
static std::string gCachedLocalIP;
static ULONGLONG gLastIPCheck = 0;
static std::atomic<unsigned> gActiveClients{0};
static HFONT gBoldFont = nullptr, gMonoFont = nullptr;

static void onThumbReady() {
  if (gDialog && IsWindow(gDialog)) {
    HWND lb = GetDlgItem(gDialog, ID_LIST);
    if (lb && IsWindowVisible(lb)) InvalidateRect(lb, nullptr, FALSE);
  }
}

static bool allowLanFirewallRule(HWND owner) {
  wchar_t exe[MAX_PATH]{};
  DWORD len = GetModuleFileNameW(nullptr, exe, MAX_PATH);
  if (!len || len >= MAX_PATH) return false;
  std::wstring p(exe, len);
  if (p.find(L'"') != std::wstring::npos) return false;
  std::wstring params =
      L"/c netsh advfirewall firewall delete rule name=\"Open Clipboard Pro (LAN)\" & "
      L"netsh advfirewall firewall delete rule name=\"OpenClipboardPro-Private-In-TCP\" & "
      L"netsh advfirewall firewall add rule name=\"Open Clipboard Pro (LAN)\" dir=in action=allow "
      L"program=\"" + p + L"\" protocol=TCP profile=private,public remoteip=localsubnet";
  SHELLEXECUTEINFOW sei{};
  sei.cbSize = sizeof(sei);
  sei.fMask = SEE_MASK_NOCLOSEPROCESS;
  sei.hwnd = owner;
  sei.lpVerb = L"runas";
  sei.lpFile = L"cmd.exe";
  sei.lpParameters = params.c_str();
  sei.nShow = SW_HIDE;
  if (!ShellExecuteExW(&sei)) return false;
  DWORD exitCode = 1;
  if (sei.hProcess) {
    WaitForSingleObject(sei.hProcess, 15000);
    GetExitCodeProcess(sei.hProcess, &exitCode);
    CloseHandle(sei.hProcess);
  }
  return exitCode == 0;
}

static std::string currentLocalIP(bool force = false) {
  ULONGLONG now = GetTickCount64();
  if (force || gLastIPCheck == 0 || now - gLastIPCheck > 4000) {
    gCachedLocalIP = detectLocalIP();
    gLastIPCheck = now;
  }
  return gCachedLocalIP;
}

static Mode suggestedMode() { return resolveMode(gSelectedMode, currentLocalIP()); }

static std::string buildItemsJSON(const Session& s) {
  std::string out = "[";
  for (size_t i = 0; i < s.shared.size(); i++) {
    const auto& x = s.shared[i];
    if (i) out += ',';
    out += "{\"id\":" + jsonEscape(x.id) +
           ",\"title\":" + jsonEscape(x.title) +
           ",\"kind\":" + jsonEscape(x.kind) +
           ",\"app\":" + jsonEscape(x.app) +
           ",\"text\":" + jsonEscape(x.text) +
           ",\"revision\":" + jsonEscape(x.revision) +
           ",\"editable\":" + (x.editable ? "true" : "false") +
           ",\"omitted\":" + std::to_string(x.omitted) +
           ",\"assets\":[";
    for (size_t j = 0; j < x.assets.size(); j++) {
      const auto& a = x.assets[j];
      if (j) out += ',';
      out += "{\"index\":" + std::to_string(j) +
             ",\"name\":" + jsonEscape(a.name) +
             ",\"mime\":" + jsonEscape(a.mime) +
             ",\"format\":" + jsonEscape(a.format) +
             ",\"size\":" + std::to_string(a.size) +
             ",\"preview\":" + (a.preview ? "true" : "false") +
             ",\"mediaKind\":" + (a.mediaKind.empty() ? "null" : jsonEscape(a.mediaKind)) + "}";
    }
    out += "]}";
  }
  out += "]";
  return out;
}

static std::string buildWebResponseJSON(const Session& s, const std::string& deviceID) {
  std::string lang = vietnamese ? "vi" : "en";
  std::string theme = "{\"canvas\":" + jsonEscape(hexColor(baseColor())) +
                      ",\"surface\":" + jsonEscape(hexColor(panelColor())) +
                      ",\"accent\":" + jsonEscape(hexColor(accent())) +
                      ",\"light\":" + (lightTheme() ? "true" : "false") +
                      ",\"language\":" + jsonEscape(lang) + "}";
  double rem = s.remainingSeconds();
  std::string secStr = (rem < 0) ? "null" : std::to_string((int64_t)ceil(rem));
  std::string dest = loadDestPref(deviceID);
  return "{\"items\":" + buildItemsJSON(s) +
         ",\"theme\":" + theme +
         ",\"seconds\":" + secStr +
         ",\"minutes\":" + jsonEscape(std::to_string(s.durationMinutes)) +
         ",\"destination\":" + (dest.empty() ? "null" : jsonEscape(dest)) + "}";
}

static std::string buildSessionStatusJSON(const Session& s, const std::string& deviceID) {
  double rem = s.remainingSeconds();
  std::string secStr = (rem < 0) ? "null" : std::to_string((int64_t)ceil(rem));
  std::string dest = loadDestPref(deviceID);
  return "{\"seconds\":" + secStr +
         ",\"minutes\":" + jsonEscape(std::to_string(s.durationMinutes)) +
         ",\"destination\":" + (dest.empty() ? "null" : jsonEscape(dest)) + "}";
}

// HTTP Socket helpers (support keep-alive, chunked, 100-continue, large streams)
static bool sockReady(SOCKET sock, bool writing, const Session& s, ULONGLONG deadline) {
  while (!s.stopFlag.load() && GetTickCount64() < deadline) {
    fd_set f;
    FD_ZERO(&f);
    FD_SET(sock, &f);
    timeval tv{0, 100000};
    int n = select(0, writing ? nullptr : &f, writing ? &f : nullptr, nullptr, &tv);
    if (n > 0) return true;
    if (n < 0) return false;
  }
  return false;
}

static bool sendAll(SOCKET sock, const Session& s, const char* data, size_t len, ULONGLONG timeoutMs = 15000) {
  size_t off = 0;
  ULONGLONG deadline = GetTickCount64() + timeoutMs;
  while (off < len) {
    if (!sockReady(sock, true, s, deadline)) return false;
    int chunk = (int)min(size_t(65536), len - off);
    int n = send(sock, data + off, chunk, 0);
    if (n <= 0) return false;
    off += (size_t)n;
    deadline = GetTickCount64() + timeoutMs;
  }
  return true;
}

static void sendReply(SOCKET sock, const Session& s, int status, const char* contentType,
                      const std::string& body, bool keepAlive = false, const std::string& extraHeaders = "") {
  const char* reason = (status == 200) ? "OK" : (status == 400) ? "Bad Request" :
                       (status == 401 || status == 403) ? "Forbidden" : (status == 404) ? "Not Found" :
                       (status == 409) ? "Conflict" : (status == 413) ? "Payload Too Large" : "Error";
  std::string head = "HTTP/1.1 " + std::to_string(status) + " " + reason +
                     "\r\nContent-Type: " + contentType +
                     "\r\nContent-Length: " + std::to_string(body.size()) +
                     "\r\nConnection: " + (keepAlive ? "keep-alive\r\nKeep-Alive: timeout=60, max=1000" : "close") +
                     "\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nX-Content-Type-Options: nosniff\r\nX-Frame-Options: DENY"
                     "\r\nContent-Security-Policy: default-src 'none'; script-src 'unsafe-inline'; worker-src blob:; style-src 'unsafe-inline'; img-src blob:; connect-src 'self'; base-uri 'none'; frame-ancestors 'none'\r\n" +
                     extraHeaders + "\r\n";
  if (sendAll(sock, s, head.data(), head.size())) {
    if (!body.empty()) sendAll(sock, s, body.data(), body.size());
  }
}

static void sendProblem(SOCKET sock, const Session& s, int status, const char* code) {
  sendReply(sock, s, status, "application/json; charset=utf-8", std::string("{\"code\":\"") + code + "\"}", false);
}

static void streamAsset(SOCKET sock, const Session& s, const Asset& a, bool attachment) {
  std::string disp;
  if (attachment) {
    disp = "Content-Disposition: attachment; filename=clipboard.bin; filename*=UTF-8''" + urlEncodeRFC(a.name) + "\r\n";
  }
  if (!a.filePath.empty()) {
    HANDLE f = CreateFileW(a.filePath.c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING, FILE_FLAG_SEQUENTIAL_SCAN, nullptr);
    if (f == INVALID_HANDLE_VALUE) { sendReply(sock, s, 409, "text/plain", ""); return; }
    LARGE_INTEGER sz{};
    if (!GetFileSizeEx(f, &sz) || sz.QuadPart < 0) { CloseHandle(f); sendReply(sock, s, 409, "text/plain", ""); return; }
    std::string head = "HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\nContent-Length: " +
                       std::to_string(sz.QuadPart) + "\r\n" + disp +
                       "Connection: close\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nX-Content-Type-Options: nosniff\r\nX-Frame-Options: DENY\r\n\r\n";
    if (sendAll(sock, s, head.data(), head.size())) {
      std::vector<char> buf(262144);
      int64_t left = sz.QuadPart;
      while (left > 0 && !s.stopFlag.load()) {
        DWORD toRead = (DWORD)min((int64_t)buf.size(), left);
        DWORD got = 0;
        if (!ReadFile(f, buf.data(), toRead, &got, nullptr) || got == 0) break;
        if (!sendAll(sock, s, buf.data(), got, 30000)) break;
        left -= got;
      }
    }
    CloseHandle(f);
  } else {
    std::string body((const char*)a.data.data(), a.data.size());
    sendReply(sock, s, 200, "application/octet-stream", body, false, disp);
  }
}

struct HttpReq {
  std::string method, path;
  std::map<std::string, std::string> headers;
  std::string body;
};

static bool parseHttpHead(const std::string& head, HttpReq& req, size_t& contentLen, bool& chunked) {
  req = HttpReq{};
  contentLen = 0;
  chunked = false;
  size_t eol = head.find("\r\n");
  if (eol == std::string::npos) return false;
  std::string line = head.substr(0, eol);
  size_t a = line.find(' '), b = (a == std::string::npos) ? a : line.find(' ', a + 1);
  if (a == std::string::npos || b == std::string::npos) return false;
  req.method = line.substr(0, a);
  req.path = line.substr(a + 1, b - a - 1);
  size_t qpos = req.path.find('?');
  if (qpos != std::string::npos) req.path.resize(qpos);
  std::string ver = line.substr(b + 1);
  if (ver != "HTTP/1.1" && ver != "HTTP/1.0") return false;
  if (req.method != "GET" && req.method != "POST" && req.method != "HEAD") return false;

  size_t p = eol + 2;
  while (p < head.size()) {
    eol = head.find("\r\n", p);
    if (eol == std::string::npos) eol = head.size();
    if (eol == p) break;
    std::string h = head.substr(p, eol - p);
    size_t colon = h.find(':');
    if (colon == std::string::npos || colon == 0) return false;
    std::string k = toLowerAscii(h.substr(0, colon));
    std::string v = trimAscii(h.substr(colon + 1));
    // Reject duplicate Content-Length/Host/Authorization headers
    if ((k == "content-length" || k == "host" || k == "authorization" || k == "transfer-encoding") && req.headers.count(k)) {
      return false;
    }
    req.headers[k] = v;
    p = eol + 2;
  }
  if (req.headers.count("transfer-encoding")) {
    if (req.headers.count("content-length")) return false;
    if (toLowerAscii(req.headers["transfer-encoding"]) != "chunked") return false;
    chunked = true;
  } else if (req.headers.count("content-length")) {
    const std::string& cl = req.headers["content-length"];
    if (cl.empty() || cl.size() > 10) return false;
    size_t n = 0;
    for (char c : cl) {
      if (c < '0' || c > '9') return false;
      n = n * 10 + size_t(c - '0');
      if (n > kChunkLimit) return false;
    }
    contentLen = n;
  }
  return true;
}

static bool readHttpRequest(SOCKET sock, const Session& s, std::string& leftover, HttpReq& req) {
  size_t boundary = std::string::npos;
  size_t contentLen = 0;
  bool chunked = false;
  ULONGLONG deadline = GetTickCount64() + 60000;
  std::vector<char> tmp(65536);

  for (;;) {
    if (boundary == std::string::npos) {
      size_t idx = leftover.find("\r\n\r\n");
      if (idx != std::string::npos) {
        if (idx > 16384 || !parseHttpHead(leftover.substr(0, idx), req, contentLen, chunked)) return false;
        boundary = idx + 4;
        auto exp = req.headers.find("expect");
        if (exp != req.headers.end() && toLowerAscii(exp->second) == "100-continue") {
          const char cont[] = "HTTP/1.1 100 Continue\r\n\r\n";
          sendAll(sock, s, cont, sizeof(cont) - 1, 5000);
        }
      } else if (leftover.size() > 16384) {
        return false;
      }
    }
    if (boundary != std::string::npos) {
      if (!chunked) {
        if (leftover.size() >= boundary + contentLen) {
          req.body.assign(leftover.data() + boundary, contentLen);
          leftover.erase(0, boundary + contentLen);
          return true;
        }
      } else {
        // Parse chunked encoding
        size_t pos = boundary;
        std::string decoded;
        bool complete = false;
        while (true) {
          size_t crlf = leftover.find("\r\n", pos);
          if (crlf == std::string::npos) break;
          std::string szStr = leftover.substr(pos, crlf - pos);
          size_t semi = szStr.find(';');
          if (semi != std::string::npos) szStr.resize(semi);
          szStr = trimAscii(szStr);
          if (szStr.empty() || szStr.size() > 8) return false;
          size_t csz = 0;
          for (char c : szStr) {
            csz <<= 4;
            if (c >= '0' && c <= '9') csz |= size_t(c - '0');
            else if (c >= 'a' && c <= 'f') csz |= size_t(c - 'a' + 10);
            else if (c >= 'A' && c <= 'F') csz |= size_t(c - 'A' + 10);
            else return false;
          }
          if (decoded.size() + csz > kChunkLimit) return false;
          pos = crlf + 2;
          if (csz == 0) {
            if (leftover.size() >= pos + 2 && leftover[pos] == '\r' && leftover[pos + 1] == '\n') {
              leftover.erase(0, pos + 2);
              req.body.swap(decoded);
              complete = true;
            }
            break;
          }
          if (leftover.size() < pos + csz + 2) break;
          decoded.append(leftover.data() + pos, csz);
          if (leftover[pos + csz] != '\r' || leftover[pos + csz + 1] != '\n') return false;
          pos += csz + 2;
        }
        if (complete) return true;
      }
    }
    if (!sockReady(sock, false, s, deadline)) return false;
    int n = recv(sock, tmp.data(), (int)tmp.size(), 0);
    if (n <= 0) return false;
    leftover.append(tmp.data(), (size_t)n);
    deadline = GetTickCount64() + 30000;
  }
}

static std::vector<std::string> splitPath(const std::string& p) {
  std::vector<std::string> out;
  size_t i = 0;
  while (i < p.size()) {
    while (i < p.size() && p[i] == '/') i++;
    if (i >= p.size()) break;
    size_t j = p.find('/', i);
    if (j == std::string::npos) { out.push_back(p.substr(i)); break; }
    out.push_back(p.substr(i, j - i));
    i = j + 1;
  }
  return out;
}

static void recordConnectedDevice(Session& s, const HttpReq& req) {
  auto itDev = req.headers.find("x-ocp-device-id");
  auto itUA = req.headers.find("user-agent");
  std::string key = (itDev != req.headers.end() && validDeviceID(itDev->second)) ? itDev->second :
                    (itUA != req.headers.end() ? itUA->second : "device");
  std::string label = deviceLabelFromUA(itUA != req.headers.end() ? itUA->second : "");
  s.deviceLastSeen[key] = GetTickCount64();
  if (s.deviceMap[key] != label) {
    s.deviceMap[key] = label;
    s.connectedDevices.clear();
    for (const auto& kv : s.deviceMap) s.connectedDevices.push_back(kv.second);
    std::sort(s.connectedDevices.begin(), s.connectedDevices.end());
  }
  s.connected = true;
}

static bool pruneConnectedDevicesLocked(Session& s, ULONGLONG now) {
  bool changed = false;
  for (auto it = s.deviceLastSeen.begin(); it != s.deviceLastSeen.end(); ) {
    if (now >= it->second && (now - it->second) >= Session::kConnectedDeviceTtlMs) {
      if (s.deviceMap.erase(it->first) > 0) changed = true;
      it = s.deviceLastSeen.erase(it);
    } else {
      ++it;
    }
  }
  for (auto it = s.deviceMap.begin(); it != s.deviceMap.end(); ) {
    if (s.deviceLastSeen.find(it->first) == s.deviceLastSeen.end()) {
      it = s.deviceMap.erase(it);
      changed = true;
    } else {
      ++it;
    }
  }
  if (changed) {
    s.connectedDevices.clear();
    for (const auto& kv : s.deviceMap) s.connectedDevices.push_back(kv.second);
    std::sort(s.connectedDevices.begin(), s.connectedDevices.end());
  }
  if (s.deviceMap.empty()) {
    s.connected = false;
  }
  return changed;
}

static void stop();
static void refreshDialogUI();

// Route an authenticated or public HTTP request. Returns true if connection may keep-alive.
static bool handleRequest(SOCKET sock, const std::shared_ptr<Session>& s, const HttpReq& req) {
  bool keepAlive = true;
  auto connIt = req.headers.find("connection");
  if (connIt != req.headers.end() && toLowerAscii(connIt->second) == "close") keepAlive = false;

  if (!s->active()) { sendReply(sock, *s, 403, "text/plain", ""); return false; }

  // 1. Health probe for Cloudflare Quick Tunnel (no secrets exposed)
  if (req.method == "GET" && req.path == "/ocp-health/" + s->genID) {
    sendReply(sock, *s, 200, "text/plain", "OCP ready " + s->genID, false);
    return false;
  }

  // 2. Public mobile web UI shell (token stays in URL hash, never sent in GET /)
  if (req.method == "GET" && (req.path == "/" || req.path == "/index.html")) {
    sendReply(sock, *s, 200, "text/html; charset=utf-8", std::string(kWebPage, sizeof(kWebPage) - 1), keepAlive);
    return keepAlive;
  }

  // 3. One-time download ticket (short-lived capability URL)
  if (req.method == "GET" && req.path.compare(0, 10, "/download/") == 0) {
    std::string tid = req.path.substr(10);
    Asset assetCopy;
    bool found = false;
    {
      std::lock_guard<std::mutex> lock(s->mutex);
      auto it = s->tickets.find(tid);
      if (it != s->tickets.end() && GetTickCount64() < it->second.expiresTick) {
        DownloadTicket tk = it->second;
        s->tickets.erase(it);
        for (const auto& c : s->shared) {
          if (c.id == tk.clipID && c.revision == tk.revision && tk.assetIndex < c.assets.size()) {
            assetCopy = c.assets[tk.assetIndex];
            found = true;
            break;
          }
        }
      } else if (it != s->tickets.end()) {
        s->tickets.erase(it);
      }
    }
    if (!found) { sendReply(sock, *s, 403, "text/plain", ""); return false; }
    streamAsset(sock, *s, assetCopy, true);
    return false;
  }

  // 4. Bearer token authentication for all API / media / upload endpoints
  auto authIt = req.headers.find("authorization");
  if (authIt == req.headers.end() || !constTimeEq(authIt->second, "Bearer " + s->token)) {
    sendReply(sock, *s, 403, "text/plain", "");
    return false;
  }

  std::string devID;
  auto devIt = req.headers.find("x-ocp-device-id");
  if (devIt != req.headers.end() && validDeviceID(devIt->second)) devID = devIt->second;

  {
    std::lock_guard<std::mutex> lock(s->mutex);
    if (!s->active()) { sendReply(sock, *s, 403, "text/plain", ""); return false; }
    s->connected = true;
    recordConnectedDevice(*s, req);
  }

  auto parts = splitPath(req.path);

  // GET /session
  if (req.method == "GET" && req.path == "/session") {
    std::string json;
    {
      std::lock_guard<std::mutex> lock(s->mutex);
      json = buildSessionStatusJSON(*s, devID);
    }
    sendReply(sock, *s, 200, "application/json; charset=utf-8", json, keepAlive);
    return keepAlive;
  }

  // GET /thumbnail/<clipID>/<index>
  if (req.method == "GET" && parts.size() == 3 && parts[0] == "thumbnail") {
    size_t idx = (size_t)strtoull(parts[2].c_str(), nullptr, 10);
    std::string cacheKey = parts[1] + ":" + parts[2];
    Asset assetCopy;
    Bytes cached;
    bool hasCached = false, hasAsset = false;
    {
      std::lock_guard<std::mutex> lock(s->mutex);
      auto ci = s->thumbCache.find(cacheKey);
      if (ci != s->thumbCache.end()) { cached = ci->second; hasCached = true; }
      else {
        for (const auto& c : s->shared) {
          if (c.id == parts[1] && idx < c.assets.size() && c.assets[idx].preview) {
            assetCopy = c.assets[idx];
            hasAsset = true;
            break;
          }
        }
      }
    }
    if (hasCached) {
      sendReply(sock, *s, 200, "image/png", std::string((const char*)cached.data(), cached.size()), keepAlive);
      return keepAlive;
    }
    if (!hasAsset) { sendReply(sock, *s, 404, "text/plain", ""); return false; }
    Bytes png;
    if (!makeThumbnailPNG(assetCopy, png) || png.empty()) { sendReply(sock, *s, 404, "text/plain", ""); return false; }
    {
      std::lock_guard<std::mutex> lock(s->mutex);
      if (s->thumbCacheBytes + png.size() <= 24 * 1024 * 1024) {
        s->thumbCache[cacheKey] = png;
        s->thumbCacheBytes += png.size();
      }
    }
    sendReply(sock, *s, 200, "image/png", std::string((const char*)png.data(), png.size()), keepAlive);
    return keepAlive;
  }

  // GET or POST /asset/<clipID>/<index>
  if ((req.method == "GET" || req.method == "POST") && parts.size() == 3 && parts[0] == "asset") {
    size_t idx = (size_t)strtoull(parts[2].c_str(), nullptr, 10);
    Asset assetCopy;
    std::string rev;
    bool found = false;
    {
      std::lock_guard<std::mutex> lock(s->mutex);
      for (const auto& c : s->shared) {
        if (c.id == parts[1] && idx < c.assets.size()) {
          assetCopy = c.assets[idx];
          rev = c.revision;
          found = true;
          break;
        }
      }
      if (found && req.method == "POST") {
        ULONGLONG now = GetTickCount64();
        for (auto it = s->tickets.begin(); it != s->tickets.end();) {
          if (now >= it->second.expiresTick) it = s->tickets.erase(it);
          else ++it;
        }
        if (s->tickets.size() >= 32) { sendReply(sock, *s, 409, "text/plain", ""); return false; }
        std::string tid = toUtf8(makeUUID());
        s->tickets[tid] = {parts[1], idx, rev, now + 120000ULL};
        sendReply(sock, *s, 200, "text/plain", tid, keepAlive);
        return keepAlive;
      }
    }
    if (!found) { sendReply(sock, *s, 404, "text/plain", ""); return false; }
    streamAsset(sock, *s, assetCopy, false);
    return false;
  }

  // Upload endpoints
  if (parts.size() >= 2 && parts[0] == "upload") {
    // POST /upload/preference
    if (req.method == "POST" && parts.size() == 2 && parts[1] == "preference") {
      auto destIt = req.headers.find("x-ocp-destination");
      if (devID.empty() || destIt == req.headers.end() || !validDestination(destIt->second)) {
        sendProblem(sock, *s, 400, "invalid_preference");
        return false;
      }
      saveDestPref(devID, destIt->second);
      sendReply(sock, *s, 200, "text/plain", destIt->second, keepAlive);
      return keepAlive;
    }

    // POST /upload/capabilities
    if (req.method == "POST" && parts.size() == 2 && parts[1] == "capabilities") {
      std::string cap = "{\"version\":2,\"parallelSegments\":true,\"streamingSegments\":false,"
                        "\"streamChunkBytes\":33554432,\"iosStreamChunkBytes\":16777216,"
                        "\"maxConnections\":8,\"chunkBytes\":4194304,\"receiverBufferBytes\":134217728,\"segmentIntegrity\":false}";
      sendReply(sock, *s, 200, "application/json; charset=utf-8", cap, keepAlive);
      return keepAlive;
    }

    // POST /upload/start
    if (req.method == "POST" && parts.size() == 2 && parts[1] == "start") {
      auto fnIt = req.headers.find("x-ocp-filename");
      auto szIt = req.headers.find("x-ocp-size");
      if (fnIt == req.headers.end() || szIt == req.headers.end() || fnIt->second.size() > 2048) {
        sendProblem(sock, *s, 400, "invalid_file");
        return false;
      }
      int64_t fsz = -1;
      try { fsz = std::stoll(szIt->second); } catch (...) { fsz = -1; }
      if (fsz < 0) { sendProblem(sock, *s, 400, "invalid_file"); return false; }
      std::string fname = safeFileName(urlDecode(fnIt->second));
      std::string dest = "clipboard";
      auto dIt = req.headers.find("x-ocp-destination");
      if (dIt != req.headers.end() && validDestination(dIt->second)) {
        dest = dIt->second;
        saveDestPref(devID, dest);
      } else {
        std::string saved = loadDestPref(devID);
        if (!saved.empty()) dest = saved;
      }

      std::wstring root = knownUploadDir(dest);
      std::string uid = toUtf8(makeUUID());
      std::wstring tdir = root + L"\\.ocp-upload-" + fromUtf8(uid);
      if (!CreateDirectoryW(tdir.c_str(), nullptr)) {
        sendReply(sock, *s, 507, "text/plain", "");
        return false;
      }
      std::wstring tfile = tdir + L"\\payload";
      HANDLE fh = CreateFileW(tfile.c_str(), GENERIC_READ | GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
      if (fh == INVALID_HANDLE_VALUE) {
        RemoveDirectoryW(tdir.c_str());
        sendReply(sock, *s, 507, "text/plain", "");
        return false;
      }
      // Pre-allocate file size for parallel positional writes
      if (fsz > 0) {
        LARGE_INTEGER li{};
        li.QuadPart = fsz;
        if (!SetFilePointerEx(fh, li, nullptr, FILE_BEGIN) || !SetEndOfFile(fh)) {
          CloseHandle(fh);
          DeleteFileW(tfile.c_str());
          RemoveDirectoryW(tdir.c_str());
          sendReply(sock, *s, 507, "text/plain", "");
          return false;
        }
      }
      auto up = std::make_shared<ActiveUpload>();
      up->id = uid;
      up->name = fname;
      up->size = fsz;
      up->ownerDevice = devID;
      up->saveDestination = dest;
      up->tempDir = tdir;
      up->tempFile = tfile;
      up->fileHandle = fh;
      up->startedTick = GetTickCount64();
      up->lastActivityTick = up->startedTick;
      auto parIt = req.headers.find("x-ocp-parallel");
      up->parallel = (parIt != req.headers.end() && (parIt->second == "2" || parIt->second == "3"));
      {
        std::lock_guard<std::mutex> lock(s->mutex);
        if (s->upload) s->upload->closeAndRemove();
        s->upload = up;
      }
      sendReply(sock, *s, 200, "text/plain", uid, keepAlive);
      return keepAlive;
    }

    // GET /upload/<id>/status or /metrics
    if (req.method == "GET" && parts.size() == 3 && (parts[2] == "status" || parts[2] == "metrics")) {
      std::shared_ptr<ActiveUpload> up;
      {
        std::lock_guard<std::mutex> lock(s->mutex);
        if (s->upload && s->upload->id == parts[1]) up = s->upload;
      }
      if (!up) { sendReply(sock, *s, 404, "text/plain", ""); return false; }
      std::lock_guard<std::mutex> io(up->ioMutex);
      up->lastActivityTick = GetTickCount64();
      if (parts[2] == "status") {
        sendReply(sock, *s, 200, "text/plain", std::to_string(up->received), keepAlive);
      } else {
        std::string m = "{\"transport\":\"" + std::string(up->parallel ? "http-parallel" : "legacy-compatibility") +
                        "\",\"active\":" + std::string(up->closed ? "false" : "true") +
                        ",\"receivedBytes\":" + std::to_string(up->received) +
                        ",\"writtenBytes\":" + std::to_string(up->received) +
                        ",\"acknowledgedBytes\":" + std::to_string(up->received) + "}";
        sendReply(sock, *s, 200, "application/json; charset=utf-8", m, keepAlive);
      }
      return keepAlive;
    }

    // POST /upload/<id>/cancel
    if (req.method == "POST" && parts.size() == 3 && parts[2] == "cancel") {
      std::shared_ptr<ActiveUpload> up;
      {
        std::lock_guard<std::mutex> lock(s->mutex);
        if (s->upload && s->upload->id == parts[1]) { up = s->upload; s->upload.reset(); }
      }
      if (up) up->closeAndRemove();
      sendReply(sock, *s, 200, "text/plain", "", keepAlive);
      return keepAlive;
    }

    // POST /upload/<id>/finish
    if (req.method == "POST" && parts.size() == 3 && parts[2] == "finish") {
      std::shared_ptr<ActiveUpload> up;
      bool alreadyDone = false;
      {
        std::lock_guard<std::mutex> lock(s->mutex);
        if (s->completedUploads.count(parts[1])) alreadyDone = true;
        else if (s->upload && s->upload->id == parts[1]) up = s->upload;
      }
      if (alreadyDone) {
        std::string json;
        { std::lock_guard<std::mutex> lock(s->mutex); json = buildWebResponseJSON(*s, devID); }
        sendReply(sock, *s, 200, "application/json; charset=utf-8", json, keepAlive);
        return keepAlive;
      }
      if (!up) { sendReply(sock, *s, 404, "text/plain", ""); return false; }
      {
        std::lock_guard<std::mutex> io(up->ioMutex);
        if (up->received != up->size) { sendProblem(sock, *s, 409, "incomplete_file"); return false; }
        FlushFileBuffers(up->fileHandle);
        CloseHandle(up->fileHandle);
        up->fileHandle = INVALID_HANDLE_VALUE;
        up->closed = true;
      }
      bool ok = false;
      SharedClip addedClip;
      bool addedToHistory = false;
      if (up->saveDestination != "clipboard") {
        std::wstring destDir = knownUploadDir(up->saveDestination);
        std::wstring wname = fromUtf8(up->name);
        std::wstring finalPath = destDir + L"\\" + wname;
        size_t dot = wname.find_last_of(L'.');
        std::wstring stem = (dot == std::wstring::npos) ? wname : wname.substr(0, dot);
        std::wstring ext = (dot == std::wstring::npos) ? L"" : wname.substr(dot);
        for (int n = 1; GetFileAttributesW(finalPath.c_str()) != INVALID_FILE_ATTRIBUTES && n < 10000; n++) {
          finalPath = destDir + L"\\" + stem + L" (" + std::to_wstring(n) + L")" + ext;
        }
        ok = MoveFileExW(up->tempFile.c_str(), finalPath.c_str(), MOVEFILE_WRITE_THROUGH) != FALSE;
        RemoveDirectoryW(up->tempDir.c_str());
        if (ok) {
          runOnUIThread([finalPath]() { copyFilesToClipboardTransient(finalPath); });
        }
      } else {
        std::wstring importRoot = knownUploadDir("clipboard");
        std::wstring slotDir = importRoot + L"\\" + fromUtf8(up->id);
        CreateDirectoryW(slotDir.c_str(), nullptr);
        std::wstring finalPath = slotDir + L"\\" + fromUtf8(up->name);
        ok = MoveFileExW(up->tempFile.c_str(), finalPath.c_str(), MOVEFILE_WRITE_THROUGH) != FALSE;
        RemoveDirectoryW(up->tempDir.c_str());
        if (ok) {
          runOnUIThread([finalPath, &addedClip, &addedToHistory, &ok]() {
            if (!historyReadable) { ok = false; return; }
            DROPFILES df{};
            df.pFiles = sizeof(df);
            df.fWide = TRUE;
            Bytes drop(sizeof(df));
            memcpy(drop.data(), &df, sizeof(df));
            for (wchar_t ch : finalPath) { drop.push_back((BYTE)ch); drop.push_back((BYTE)(ch >> 8)); }
            drop.push_back(0); drop.push_back(0); drop.push_back(0); drop.push_back(0);
            Clip c;
            c.uid = makeUUID();
            c.source = L"Open Clipboard Phone";
            size_t slash = finalPath.find_last_of(L"\\/");
            c.title = (slash != std::wstring::npos) ? finalPath.substr(slash + 1) : finalPath;
            c.captured = nowStamp();
            c.updated = c.captured;
            c.parts = {{L"files", std::move(drop)}};
            history.insert(history.begin(), c);
            pruneHistory();
            save();
            refresh();
            playCue(CueCopy);
            addedClip = snapshotClip(history.front());
            addedToHistory = true;
          });
        }
      }
      {
        std::lock_guard<std::mutex> lock(s->mutex);
        if (s->upload == up) s->upload.reset();
        if (ok) {
          s->completedUploads.insert(up->id);
          if (addedToHistory) s->shared.insert(s->shared.begin(), std::move(addedClip));
        }
      }
      if (!ok) { sendReply(sock, *s, 507, "text/plain", ""); return false; }
      std::string json;
      { std::lock_guard<std::mutex> lock(s->mutex); json = buildWebResponseJSON(*s, devID); }
      sendReply(sock, *s, 200, "application/json; charset=utf-8", json, keepAlive);
      return keepAlive;
    }

    // POST /upload/<id>/<offset>
    if (req.method == "POST" && parts.size() == 3) {
      int64_t offset = -1;
      try { offset = std::stoll(parts[2]); } catch (...) { offset = -1; }
      if (offset < 0) { sendProblem(sock, *s, 400, "invalid_offset"); return false; }
      std::shared_ptr<ActiveUpload> up;
      {
        std::lock_guard<std::mutex> lock(s->mutex);
        if (s->upload && s->upload->id == parts[1]) up = s->upload;
      }
      if (!up) { sendReply(sock, *s, 404, "text/plain", ""); return false; }
      bool writeOk = false;
      {
        std::lock_guard<std::mutex> io(up->ioMutex);
        if (!up->closed && up->fileHandle != INVALID_HANDLE_VALUE && offset + (int64_t)req.body.size() <= up->size) {
          LARGE_INTEGER pos{};
          pos.QuadPart = offset;
          DWORD written = 0;
          if (SetFilePointerEx(up->fileHandle, pos, nullptr, FILE_BEGIN) &&
              (req.body.empty() || (WriteFile(up->fileHandle, req.body.data(), (DWORD)req.body.size(), &written, nullptr) && written == req.body.size()))) {
            auto prev = up->committedSegments.find(offset);
            if (prev == up->committedSegments.end()) {
              up->committedSegments[offset] = req.body.size();
              up->received += (int64_t)req.body.size();
            }
            up->submitted += (int64_t)req.body.size();
            up->lastActivityTick = GetTickCount64();
            writeOk = true;
          }
        }
      }
      if (!writeOk) { sendProblem(sock, *s, 507, "segment_failed"); return false; }
      sendReply(sock, *s, 200, "text/plain", std::to_string(offset + (int64_t)req.body.size()), keepAlive);
      return keepAlive;
    }
    sendReply(sock, *s, 404, "text/plain", "");
    return false;
  }

  // /api GET & POST
  if (req.path == "/api") {
    if (req.method == "POST") {
      std::string action, idStr, textStr, revStr;
      if (!jsonGetString(req.body, "action", action)) {
        sendProblem(sock, *s, 400, "invalid_request");
        return false;
      }
      jsonGetString(req.body, "id", idStr);
      jsonGetString(req.body, "text", textStr);
      jsonGetString(req.body, "revision", revStr);

      if (action == "duration") {
        int mins = -1;
        try { mins = std::stoi(textStr); } catch (...) { mins = -1; }
        if (mins < 0) { sendReply(sock, *s, 400, "text/plain", ""); return false; }
        {
          std::lock_guard<std::mutex> lock(s->mutex);
          s->applyDuration(mins);
        }
        gDurationMinutes = mins;
        runOnUIThread([]() { refreshDialogUI(); });
      } else if (action == "stop") {
        sendReply(sock, *s, 200, "application/json; charset=utf-8", "{}", false);
        runOnUIThread([]() { stop(); refreshDialogUI(); });
        return false;
      } else if (action == "add") {
        if (trimAscii(textStr).empty() || textStr.size() > kMaxTextBytes) {
          sendProblem(sock, *s, 400, "invalid_text");
          return false;
        }
        std::wstring wt = fromUtf8(textStr);
        bool ok = false;
        SharedClip snap;
        runOnUIThread([wt, &ok, &snap]() {
          if (!historyReadable) return;
          Clip c;
          c.uid = makeUUID();
          c.source = L"Open Clipboard Phone";
          c.captured = nowStamp();
          c.updated = c.captured;
          c.parts = {textPart(wt)};
          auto existing = find_if(history.begin(), history.end(), [&](const Clip& x) { return equal(x, c); });
          if (existing != history.end()) {
            snap = snapshotClip(*existing);
            ok = true;
            return;
          }
          history.insert(history.begin(), c);
          pruneHistory();
          if (save()) {
            refresh();
            playCue(CueCopy);
            snap = snapshotClip(history.front());
            ok = true;
          } else {
            history.erase(history.begin());
          }
        });
        if (!ok) { sendProblem(sock, *s, 409, "save_failed"); return false; }
        {
          std::lock_guard<std::mutex> lock(s->mutex);
          bool exists = false;
          for (auto& x : s->shared) if (x.id == snap.id) { x = snap; exists = true; break; }
          if (!exists) s->shared.insert(s->shared.begin(), std::move(snap));
        }
      } else if (action == "edit" || action == "rename" || action == "delete") {
        bool inScope = false;
        {
          std::lock_guard<std::mutex> lock(s->mutex);
          for (const auto& x : s->shared) {
            if (x.id == idStr && (revStr.empty() || x.revision == revStr)) { inScope = true; break; }
          }
        }
        if (!inScope) { sendProblem(sock, *s, 409, "stale_item"); return false; }
        bool ok = false;
        SharedClip updatedSnap;
        std::wstring wUid = fromUtf8(idStr), wVal = fromUtf8(textStr);
        runOnUIThread([action, wUid, wVal, &ok, &updatedSnap]() {
          if (!historyReadable) return;
          auto it = find_if(history.begin(), history.end(), [&](const Clip& c) { return c.uid == wUid; });
          if (it == history.end()) return;
          if (action == "edit") {
            if (wVal.empty() || !canEdit(*it)) return;
            Clip rep = *it;
            rep.parts = {textPart(wVal)};
            rep.updated = nowStamp();
            for (auto j = history.begin(); j != history.end(); ++j) {
              if (j != it && equal(*j, rep)) return;
            }
            Clip backup = *it;
            *it = std::move(rep);
            if (!save()) { *it = std::move(backup); return; }
            updatedSnap = snapshotClip(*it);
            refresh();
            ok = true;
          } else if (action == "rename") {
            if (wVal.size() > 512) return;
            std::wstring oldTitle = it->title;
            uint64_t oldUpd = it->updated;
            it->title = wVal;
            it->updated = nowStamp();
            if (!save()) { it->title = oldTitle; it->updated = oldUpd; return; }
            updatedSnap = snapshotClip(*it);
            refresh();
            ok = true;
          } else if (action == "delete") {
            Clip target = *it;
            history.erase(it);
            serialQueue.erase(remove_if(serialQueue.begin(), serialQueue.end(), [&](const Clip& q) { return equal(q, target); }), serialQueue.end());
            save();
            cleanupOrphanedFiles();
            refresh();
            ok = true;
          }
        });
        if (!ok) { sendProblem(sock, *s, 409, "stale_item"); return false; }
        {
          std::lock_guard<std::mutex> lock(s->mutex);
          if (action == "delete") {
            s->shared.erase(std::remove_if(s->shared.begin(), s->shared.end(), [&](const SharedClip& x) { return x.id == idStr; }), s->shared.end());
          } else {
            for (auto& x : s->shared) if (x.id == idStr) { x = updatedSnap; break; }
          }
        }
      } else {
        sendProblem(sock, *s, 400, "invalid_request");
        return false;
      }
    } else if (req.method != "GET") {
      sendReply(sock, *s, 405, "text/plain", "");
      return false;
    }

    std::string json;
    {
      std::lock_guard<std::mutex> lock(s->mutex);
      json = buildWebResponseJSON(*s, devID);
    }
    sendReply(sock, *s, 200, "application/json; charset=utf-8", json, keepAlive);
    return keepAlive;
  }

  sendReply(sock, *s, 404, "text/plain", "");
  return false;
}

struct ClientWork {
  std::shared_ptr<Session> session;
  SOCKET sock;
};

static DWORD WINAPI clientWorker(void* ctx) {
  std::unique_ptr<ClientWork> work(static_cast<ClientWork*>(ctx));
  auto s = work->session;
  SOCKET sock = work->sock;
  std::string leftover;
  try {
    for (int reqCount = 0; reqCount < 1000 && !s->stopFlag.load(); reqCount++) {
      HttpReq req;
      if (!readHttpRequest(sock, *s, leftover, req)) break;
      if (!handleRequest(sock, s, req)) break;
    }
  } catch (...) {}
  closesocket(sock);
  WSACleanup();
  gActiveClients.fetch_sub(1);
  return 0;
}

static DWORD WINAPI serverLoop(void* ctx) {
  std::unique_ptr<std::shared_ptr<Session>> owner(static_cast<std::shared_ptr<Session>*>(ctx));
  auto s = *owner;
  while (!s->stopFlag.load()) {
    if (!s->active()) break;
    fd_set f;
    FD_ZERO(&f);
    FD_SET(s->listener, &f);
    timeval tv{0, 200000};
    int n = select(0, &f, nullptr, nullptr, &tv);
    if (n < 0) break;
    if (n == 0) continue;
    sockaddr_in peer{};
    int plen = sizeof(peer);
    SOCKET client = accept(s->listener, (sockaddr*)&peer, &plen);
    if (client == INVALID_SOCKET) continue;
    uint32_t peerIP = ntohl(peer.sin_addr.s_addr);
    bool isLoopback = ((peerIP >> 24) == 127);
    if (s->effectiveMode == MODE_INTERNET) {
      if (!isLoopback) { closesocket(client); continue; }
    } else {
      if (!isPrivateIPv4(peerIP) && !isLoopback) { closesocket(client); continue; }
    }
    if (gActiveClients.fetch_add(1) >= 40) {
      gActiveClients.fetch_sub(1);
      closesocket(client);
      continue;
    }
    BOOL nodelay = TRUE;
    setsockopt(client, IPPROTO_TCP, TCP_NODELAY, (const char*)&nodelay, sizeof(nodelay));
    u_long nb = 1;
    WSADATA wd{};
    if (ioctlsocket(client, FIONBIO, &nb) != 0 || WSAStartup(MAKEWORD(2, 2), &wd) != 0) {
      closesocket(client);
      gActiveClients.fetch_sub(1);
      continue;
    }
    auto* work = new (std::nothrow) ClientWork{s, client};
    if (!work || !QueueUserWorkItem(clientWorker, work, WT_EXECUTELONGFUNCTION)) {
      delete work;
      closesocket(client);
      WSACleanup();
      gActiveClients.fetch_sub(1);
    }
  }
  closesocket(s->listener);
  WSACleanup();
  s->stopFlag = true;
  return 0;
}

// WinHTTP helper for downloading Cloudflared, DoH lookup, and health probes.
static bool winHttpGet(const std::wstring& host, INTERNET_PORT port, bool https, const std::wstring& pathUrl,
                       const wchar_t* acceptHeader, int timeoutMs, std::string& bodyOut, int& statusOut) {
  bodyOut.clear();
  statusOut = 0;
  HINTERNET ses = WinHttpOpen(L"OpenClipboardPro/" OCP_VERSION, WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY,
                              WINHTTP_NO_PROXY_NAME, WINHTTP_NO_PROXY_BYPASS, 0);
  if (!ses) return false;
  WinHttpSetTimeouts(ses, timeoutMs, timeoutMs, timeoutMs, timeoutMs);
  HINTERNET conn = WinHttpConnect(ses, host.c_str(), port, 0);
  HINTERNET req = conn ? WinHttpOpenRequest(conn, L"GET", pathUrl.c_str(), nullptr, WINHTTP_NO_REFERER,
                                            WINHTTP_DEFAULT_ACCEPT_TYPES, https ? WINHTTP_FLAG_SECURE : 0) : nullptr;
  bool ok = false;
  if (req) {
    std::wstring hdr = L"Cache-Control: no-cache, no-store\r\n";
    if (acceptHeader) hdr += std::wstring(L"Accept: ") + acceptHeader + L"\r\n";
    WinHttpAddRequestHeaders(req, hdr.c_str(), -1, WINHTTP_ADDREQ_FLAG_ADD | WINHTTP_ADDREQ_FLAG_REPLACE);
    if (WinHttpSendRequest(req, WINHTTP_NO_ADDITIONAL_HEADERS, 0, WINHTTP_NO_REQUEST_DATA, 0, 0, 0) &&
        WinHttpReceiveResponse(req, nullptr)) {
      DWORD sc = 0, sz = sizeof(sc);
      if (WinHttpQueryHeaders(req, WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER,
                              WINHTTP_HEADER_NAME_BY_INDEX, &sc, &sz, WINHTTP_NO_HEADER_INDEX)) {
        statusOut = (int)sc;
        for (;;) {
          DWORD avail = 0;
          if (!WinHttpQueryDataAvailable(req, &avail) || avail == 0) break;
          size_t old = bodyOut.size();
          if (old + avail > 1024 * 1024) break;
          bodyOut.resize(old + avail);
          DWORD rd = 0;
          if (!WinHttpReadData(req, &bodyOut[old], avail, &rd) || rd == 0) { bodyOut.resize(old); break; }
          bodyOut.resize(old + rd);
        }
        ok = (statusOut == 200);
      }
    }
    WinHttpCloseHandle(req);
  }
  if (conn) WinHttpCloseHandle(conn);
  WinHttpCloseHandle(ses);
  return ok;
}

static bool downloadCloudflared(const std::shared_ptr<Session>& s, const std::wstring& destPath) {
  std::wstring tmpPath = destPath + L".part";
  DeleteFileW(tmpPath.c_str());
  HINTERNET ses = WinHttpOpen(L"OpenClipboardPro/" OCP_VERSION, WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY,
                              WINHTTP_NO_PROXY_NAME, WINHTTP_NO_PROXY_BYPASS, 0);
  if (!ses) return false;
  WinHttpSetTimeouts(ses, 20000, 20000, 30000, 60000);
  DWORD redir = WINHTTP_OPTION_REDIRECT_POLICY_ALWAYS;
  WinHttpSetOption(ses, WINHTTP_OPTION_REDIRECT_POLICY, &redir, sizeof(redir));
  HINTERNET conn = WinHttpConnect(ses, L"github.com", INTERNET_DEFAULT_HTTPS_PORT, 0);
  std::wstring urlPath = std::wstring(L"/cloudflare/cloudflared/releases/download/") + kCfVersion + L"/" + kCfFileName;
  HINTERNET req = conn ? WinHttpOpenRequest(conn, L"GET", urlPath.c_str(), nullptr, WINHTTP_NO_REFERER,
                                            WINHTTP_DEFAULT_ACCEPT_TYPES, WINHTTP_FLAG_SECURE) : nullptr;
  bool ok = false;
  if (req) {
    WinHttpAddRequestHeaders(req, L"Accept: application/octet-stream\r\n", -1, WINHTTP_ADDREQ_FLAG_ADD);
    if (WinHttpSendRequest(req, WINHTTP_NO_ADDITIONAL_HEADERS, 0, WINHTTP_NO_REQUEST_DATA, 0, 0, 0) &&
        WinHttpReceiveResponse(req, nullptr)) {
      DWORD sc = 0, sz = sizeof(sc);
      if (WinHttpQueryHeaders(req, WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER,
                              WINHTTP_HEADER_NAME_BY_INDEX, &sc, &sz, WINHTTP_NO_HEADER_INDEX) && sc == 200) {
        wchar_t clBuf[64]{};
        DWORD clLen = sizeof(clBuf);
        int64_t total = 0;
        if (WinHttpQueryHeaders(req, WINHTTP_QUERY_CONTENT_LENGTH, WINHTTP_HEADER_NAME_BY_INDEX, clBuf, &clLen, WINHTTP_NO_HEADER_INDEX)) {
          total = _wcstoi64(clBuf, nullptr, 10);
        }
        {
          std::lock_guard<std::mutex> lock(s->mutex);
          s->downloadTotal = total;
          s->downloadedBytes = 0;
        }
        HANDLE f = CreateFileW(tmpPath.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
        if (f != INVALID_HANDLE_VALUE) {
          std::vector<BYTE> buf(65536);
          int64_t gotTotal = 0;
          bool writeOk = true;
          while (!s->stopFlag.load()) {
            DWORD avail = 0;
            if (!WinHttpQueryDataAvailable(req, &avail)) { writeOk = false; break; }
            if (avail == 0) break;
            DWORD toRead = min((DWORD)buf.size(), avail);
            DWORD rd = 0;
            if (!WinHttpReadData(req, buf.data(), toRead, &rd) || rd == 0) { writeOk = false; break; }
            DWORD wr = 0;
            if (!WriteFile(f, buf.data(), rd, &wr, nullptr) || wr != rd) { writeOk = false; break; }
            gotTotal += rd;
            if (gotTotal > 100LL * 1024 * 1024) { writeOk = false; break; }
            {
              std::lock_guard<std::mutex> lock(s->mutex);
              s->downloadedBytes = gotTotal;
            }
          }
          FlushFileBuffers(f);
          CloseHandle(f);
          if (writeOk && !s->stopFlag.load() && gotTotal > 100000) {
            {
              std::lock_guard<std::mutex> lock(s->mutex);
              s->cloudStage = STAGE_VERIFYING;
            }
            std::string digest;
            if (fileSha256Hex(tmpPath, digest) && digest == kCfSha256) {
              ok = MoveFileExW(tmpPath.c_str(), destPath.c_str(), MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH) != FALSE;
            }
          }
        }
      }
    }
    WinHttpCloseHandle(req);
  }
  if (conn) WinHttpCloseHandle(conn);
  WinHttpCloseHandle(ses);
  if (!ok) DeleteFileW(tmpPath.c_str());
  return ok;
}

static std::string extractTryCloudflareHost(const std::string& log) {
  std::istringstream iss(log);
  std::string line, found;
  while (std::getline(iss, line)) {
    size_t pos = line.find("https://");
    if (pos == std::string::npos) continue;
    size_t end = line.find(".trycloudflare.com", pos);
    if (end == std::string::npos) continue;
    std::string host = line.substr(pos + 8, end + 18 - (pos + 8));
    if (host == "api.trycloudflare.com" || host == "www.trycloudflare.com") continue;
    bool valid = !host.empty() && host.size() <= 96;
    for (char c : host) {
      if (!((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '-' || c == '.')) { valid = false; break; }
    }
    if (valid) found = host;
  }
  return found;
}

static void startSession(bool allowDownload);

static DWORD WINAPI tunnelWorker(void* ctx) {
  std::unique_ptr<std::shared_ptr<Session>> owner(static_cast<std::shared_ptr<Session>*>(ctx));
  auto s = *owner;

  auto failTunnel = [&](const std::wstring& reason) {
    if (s->stopFlag.load()) return;
    bool fallback = false;
    {
      std::lock_guard<std::mutex> lock(s->mutex);
      fallback = s->allowLocalFallback && !currentLocalIP(true).empty();
      s->notice = reason;
      s->connectionFailed = true;
      s->killTunnelLocked();
    }
    s->stopFlag = true;
    runOnUIThread([reason, fallback]() {
      if (gSession && gSession->stopFlag.load()) {
        gSession.reset();
        gQR.clear();
        gQRUrl.clear();
      }
      if (fallback) {
        gSelectedMode = MODE_LOCAL;
        gConsent = true;
        gConnectionFailed = false;
        gNotice = reason + L" · " + local(L"Đang chuyển sang nội bộ.", L"Switching to local.");
        startSession(false);
      } else {
        gConnectionFailed = true;
        gNotice = reason;
        refreshDialogUI();
      }
    });
  };

  // Step 1: Verify / Download Cloudflared
  {
    std::lock_guard<std::mutex> lock(s->mutex);
    s->cloudStage = STAGE_CHECKING;
  }
  std::wstring cfExe = cachedCloudflaredPath();
  if (!hasVerifiedCloudflared()) {
    if (!s->allowDownload) {
      failTunnel(local(L"Cần tải Cloudflared để chia sẻ qua Internet.", L"Cloudflared download required for Internet sharing."));
      return 0;
    }
    {
      std::lock_guard<std::mutex> lock(s->mutex);
      s->cloudStage = STAGE_DOWNLOADING;
    }
    if (!downloadCloudflared(s, cfExe)) {
      failTunnel(local(L"Không tải hoặc xác minh SHA-256 được Cloudflared.", L"Could not download or verify Cloudflared SHA-256."));
      return 0;
    }
  }
  if (s->stopFlag.load()) return 0;

  // Step 2: Verify local origin health
  std::string originBody;
  int originStatus = 0;
  std::wstring healthPath = L"/ocp-health/" + fromUtf8(s->genID);
  std::string expectedHealth = "OCP ready " + s->genID;
  if (!winHttpGet(L"127.0.0.1", s->port, false, healthPath, nullptr, 3000, originBody, originStatus) ||
      originBody != expectedHealth) {
    failTunnel(local(L"Máy chủ nội bộ không phản hồi. Không mở đường hầm.", L"Local origin health check failed."));
    return 0;
  }

  // Step 3: Spawn cloudflared with Job Object (auto-killed if OCP exits)
  wchar_t tempRoot[MAX_PATH]{};
  GetTempPathW(MAX_PATH, tempRoot);
  std::wstring tdir = std::wstring(tempRoot) + L"ocp-tunnel-" + fromUtf8(s->genID);
  CreateDirectoryW(tdir.c_str(), nullptr);
  double budget = (s->allowLocalFallback && !currentLocalIP().empty()) ? kReadyTimeoutSec : kInternetTimeoutSec;
  ULONGLONG startTick = GetTickCount64();
  ULONGLONG deadlineTick = startTick + ULONGLONG(budget * 1000.0);
  {
    std::lock_guard<std::mutex> lock(s->mutex);
    s->tunnelTempDir = tdir;
    s->cloudStage = STAGE_CONNECTING;
    s->connectingSince = startTick;
    s->connectionBudget = budget;
  }

  std::string pref = loadPreferredTransport();
  std::vector<std::string> transports = (pref == "quic") ? std::vector<std::string>{"quic", "http2"} : std::vector<std::string>{"http2", "quic"};

  for (size_t ti = 0; ti < transports.size() && !s->stopFlag.load() && GetTickCount64() < deadlineTick; ti++) {
    const std::string& proto = transports[ti];
    std::wstring protoLabel = (proto == "http2") ? L"HTTP/2" : L"QUIC";
    {
      std::lock_guard<std::mutex> lock(s->mutex);
      s->notice = std::wstring(local(L"Đang tạo đường dẫn HTTPS…", L"Creating HTTPS link…")) + L" · " + protoLabel;
    }

    std::wstring logFile = tdir + L"\\tunnel-" + fromUtf8(proto) + L".log";
    SECURITY_ATTRIBUTES sa{sizeof(sa), nullptr, TRUE};
    HANDLE logHandle = CreateFileW(logFile.c_str(), GENERIC_WRITE | GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE,
                                   &sa, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (logHandle == INVALID_HANDLE_VALUE) continue;

    HANDLE job = CreateJobObjectW(nullptr, nullptr);
    if (job) {
      JOBOBJECT_EXTENDED_LIMIT_INFORMATION info{};
      info.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
      SetInformationJobObject(job, JobObjectExtendedLimitInformation, &info, sizeof(info));
    }

    std::wstring cmd = L"\"" + cfExe + L"\" tunnel --no-autoupdate --protocol " + fromUtf8(proto) +
                       L" --url http://127.0.0.1:" + std::to_wstring(s->port);
    std::vector<wchar_t> cmdBuf(cmd.begin(), cmd.end());
    cmdBuf.push_back(L'\0');

    STARTUPINFOW si{sizeof(si)};
    si.dwFlags = STARTF_USESTDHANDLES | STARTF_USESHOWWINDOW;
    si.wShowWindow = SW_HIDE;
    si.hStdOutput = logHandle;
    si.hStdError = logHandle;
    si.hStdInput = INVALID_HANDLE_VALUE;
    PROCESS_INFORMATION pi{};
    BOOL launched = CreateProcessW(cfExe.c_str(), cmdBuf.data(), nullptr, nullptr, TRUE,
                                   CREATE_NO_WINDOW | CREATE_SUSPENDED, nullptr, tdir.c_str(), &si, &pi);
    CloseHandle(logHandle);
    if (!launched) {
      if (job) CloseHandle(job);
      continue;
    }
    if (job) AssignProcessToJobObject(job, pi.hProcess);
    ResumeThread(pi.hThread);
    CloseHandle(pi.hThread);

    {
      std::lock_guard<std::mutex> lock(s->mutex);
      s->tunnelProc = pi.hProcess;
      s->tunnelJob = job;
    }

    ULONGLONG attemptStart = GetTickCount64();
    std::string discoveredHost;
    bool registered = false;
    ULONGLONG nextDnsCheck = 0;
    bool dohReady = false;

    while (!s->stopFlag.load() && GetTickCount64() < deadlineTick) {
      DWORD exitCode = STILL_ACTIVE;
      if (GetExitCodeProcess(pi.hProcess, &exitCode) && exitCode != STILL_ACTIVE) break;

      // Read tunnel log
      HANDLE rf = CreateFileW(logFile.c_str(), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr, OPEN_EXISTING, 0, nullptr);
      if (rf != INVALID_HANDLE_VALUE) {
        DWORD sz = GetFileSize(rf, nullptr);
        if (sz > 0 && sz < 1024 * 1024) {
          std::string text(sz, '\0');
          DWORD rd = 0;
          if (ReadFile(rf, &text[0], sz, &rd, nullptr)) {
            text.resize(rd);
            if (discoveredHost.empty()) discoveredHost = extractTryCloudflareHost(text);
            if (toLowerAscii(text).find("registered tunnel connection") != std::string::npos) registered = true;
          }
        }
        CloseHandle(rf);
      }

      double elapsed = double(GetTickCount64() - attemptStart) / 1000.0;
      if (!registered && ti + 1 < transports.size() && elapsed >= (discoveredHost.empty() ? kTransportGraceSec : kReadyTimeoutSec)) {
        break;
      }

      if (!discoveredHost.empty()) {
        // Optional DoH readiness hint
        if (!dohReady && GetTickCount64() >= nextDnsCheck) {
          std::string dohBody;
          int dohStatus = 0;
          std::wstring dohPath = L"/dns-query?name=" + fromUtf8(discoveredHost) + L"&type=A";
          if (winHttpGet(L"cloudflare-dns.com", INTERNET_DEFAULT_HTTPS_PORT, true, dohPath, L"application/dns-json", 2000, dohBody, dohStatus)) {
            if (dohBody.find("\"Status\":0") != std::string::npos && dohBody.find("\"Answer\"") != std::string::npos) {
              dohReady = true;
            }
          }
          nextDnsCheck = GetTickCount64() + 1200;
        }
        {
          std::lock_guard<std::mutex> lock(s->mutex);
          s->notice = std::wstring(dohReady ? local(L"Đang xác minh kết nối HTTPS…", L"Verifying HTTPS connection…")
                                            : local(L"Đang chờ DNS công cộng sẵn sàng…", L"Waiting for public DNS…")) + L" · " + protoLabel;
        }
        std::string probeBody;
        int probeStatus = 0;
        if (winHttpGet(fromUtf8(discoveredHost), INTERNET_DEFAULT_HTTPS_PORT, true, healthPath, nullptr, 3000, probeBody, probeStatus) &&
            probeBody == expectedHealth) {
          savePreferredTransport(proto);
          std::string finalUrl = "https://" + discoveredHost + "/#" + s->token;
          ocpqr::Matrix qrMat;
          bool qrOk = ocpqr::encode(finalUrl, qrMat);
          {
            std::lock_guard<std::mutex> lock(s->mutex);
            if (s->stopFlag.load()) return 0;
            s->address = finalUrl;
            s->cloudStage = STAGE_NONE;
            s->connectingSince = 0;
            s->notice.clear();
            s->expiresTick = s->unlimited ? 0 : (GetTickCount64() + ULONGLONG(s->durationMinutes) * 60000ULL);
          }
          if (qrOk) {
            runOnUIThread([qrMat, finalUrl]() {
              gQR = qrMat;
              gQRUrl = finalUrl;
              gNotice.clear();
              gConnectionFailed = false;
              refreshDialogUI();
            });
          }
          return 0;
        }
      }
      Sleep(350);
    }

    // Retire this transport before trying the next one
    {
      std::lock_guard<std::mutex> lock(s->mutex);
      if (s->tunnelProc == pi.hProcess) {
        TerminateProcess(s->tunnelProc, 0);
        CloseHandle(s->tunnelProc);
        s->tunnelProc = nullptr;
      }
      if (s->tunnelJob == job) {
        CloseHandle(s->tunnelJob);
        s->tunnelJob = nullptr;
      }
    }
  }

  failTunnel(local(L"HTTPS chưa sẵn sàng trong thời gian cho phép. Thử lại hoặc chọn Nội bộ.",
                   L"HTTPS did not become ready in time. Retry or switch to Local."));
  return 0;
}

static std::shared_ptr<Session> createLocalListener(const std::string& bindIP, bool allowLoopback) {
  WSADATA wd{};
  if (WSAStartup(MAKEWORD(2, 2), &wd) != 0) return {};
  SOCKET listener = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
  if (listener == INVALID_SOCKET) { WSACleanup(); return {}; }
  auto fail = [&]() -> std::shared_ptr<Session> { closesocket(listener); WSACleanup(); return {}; };
  sockaddr_in addr{};
  addr.sin_family = AF_INET;
  if (InetPtonA(AF_INET, bindIP.c_str(), &addr.sin_addr) != 1) return fail();
  if (!isPrivateIPv4(ntohl(addr.sin_addr.s_addr)) && !(allowLoopback && bindIP == "127.0.0.1")) return fail();
  if (!allowLoopback) addr.sin_addr.s_addr = htonl(INADDR_ANY);
  BOOL excl = TRUE;
  setsockopt(listener, SOL_SOCKET, SO_EXCLUSIVEADDRUSE, (const char*)&excl, sizeof(excl));
  if (bind(listener, (sockaddr*)&addr, sizeof(addr)) != 0 || listen(listener, 32) != 0) return fail();
  int alen = sizeof(addr);
  if (getsockname(listener, (sockaddr*)&addr, &alen) != 0) return fail();
  u_long nb = 1;
  if (ioctlsocket(listener, FIONBIO, &nb) != 0) return fail();

  auto s = std::make_shared<Session>();
  s->listener = listener;
  s->port = ntohs(addr.sin_port);
  s->localIP = bindIP;
  s->genID = toUtf8(makeUUID());
  uint8_t rnd[32]{};
  if (!ocp_crypto_random(rnd, 32)) return fail();
  const char* hex = "0123456789abcdef";
  for (uint8_t b : rnd) { s->token += hex[b >> 4]; s->token += hex[b & 15]; }
  SecureZeroMemory(rnd, sizeof(rnd));
  return s;
}

static void stop() {
  if (gSession) {
    gSession->stopFlag = true;
    {
      std::lock_guard<std::mutex> lock(gSession->mutex);
      if (gSession->upload) { gSession->upload->closeAndRemove(); gSession->upload.reset(); }
      gSession->deviceMap.clear();
      gSession->deviceLastSeen.clear();
      gSession->connectedDevices.clear();
      gSession->connected = false;
      gSession->killTunnelLocked();
    }
    gSession.reset();
  }
  gQR.clear();
  gQRUrl.clear();
  gLinkCopyState = 0;
  gFirewallState = 0;
  gConnectionFailed = false;
}

static void startSession(bool allowDownload) {
  if (!gConsent || gSession || !historyReadable) return;
  std::string lip = currentLocalIP(true);
  Mode resolved = resolveMode(gSelectedMode, lip);
  if (resolved == MODE_LOCAL && lip.empty()) {
    gNotice = local(L"Chưa có mạng nội bộ. Kết nối Wi-Fi/hotspot hoặc chọn Internet.",
                    L"No local network detected. Connect to Wi-Fi/hotspot or choose Internet.");
    refreshDialogUI();
    return;
  }
  std::string bindIP = (resolved == MODE_INTERNET) ? "127.0.0.1" : lip;
  auto s = createLocalListener(bindIP, resolved == MODE_INTERNET);
  if (!s) {
    gNotice = local(L"Không mở được cổng mạng. Kiểm tra tường lửa Windows.", L"Could not open network socket. Check Windows Firewall.");
    refreshDialogUI();
    return;
  }
  s->effectiveMode = resolved;
  s->durationMinutes = gDurationMinutes;
  s->unlimited = (gDurationMinutes == 0);
  s->allowLocalFallback = gAllowFallback;
  s->allowDownload = allowDownload;
  s->expiresTick = s->unlimited ? 0 : (GetTickCount64() + ULONGLONG(s->durationMinutes) * 60000ULL);

  for (const auto& c : history) {
    if (gSelectedUIDs.count(c.uid) && !c.parts.empty()) {
      s->shared.push_back(snapshotClip(c));
    }
  }

  gConnectionFailed = false;
  gNotice.clear();
  gLinkCopyState = 0;
  gFirewallState = 0;

  if (resolved == MODE_LOCAL) {
    s->address = "http://" + bindIP + ":" + std::to_string(s->port) + "/#" + s->token;
    if (!ocpqr::encode(s->address, gQR)) {
      closesocket(s->listener);
      WSACleanup();
      gNotice = local(L"Không tạo được mã QR.", L"Could not encode QR code.");
      refreshDialogUI();
      return;
    }
    gQRUrl = s->address;
  } else {
    gQR.clear();
    gQRUrl.clear();
    s->cloudStage = STAGE_CHECKING;
  }

  auto* srvCtx = new std::shared_ptr<Session>(s);
  if (!QueueUserWorkItem(serverLoop, srvCtx, WT_EXECUTELONGFUNCTION)) {
    delete srvCtx;
    closesocket(s->listener);
    WSACleanup();
    gQR.clear();
    gQRUrl.clear();
    gNotice = local(L"Không khởi chạy được máy chủ.", L"Could not start server thread.");
    refreshDialogUI();
    return;
  }
  gSession = s;

  if (resolved == MODE_INTERNET) {
    auto* tunCtx = new std::shared_ptr<Session>(s);
    if (!QueueUserWorkItem(tunnelWorker, tunCtx, WT_EXECUTELONGFUNCTION)) {
      delete tunCtx;
      stop();
      gConnectionFailed = true;
      gNotice = local(L"Không khởi chạy được đường hầm Internet.", L"Could not start Internet tunnel worker.");
    }
  }
  refreshDialogUI();
}

static ULONGLONG currentWallMs() {
  FILETIME ft{};
  GetSystemTimeAsFileTime(&ft);
  ULARGE_INTEGER uli{};
  uli.LowPart = ft.dwLowDateTime;
  uli.HighPart = ft.dwHighDateTime;
  return uli.QuadPart / 10000ULL;
}

static ULONGLONG gLastTimerWallMs = 0;
static LONG gWakeVerifyBusy = 0;

static DWORD WINAPI wakeVerifyWorker(void* param) {
  std::unique_ptr<std::shared_ptr<Session>> holder(reinterpret_cast<std::shared_ptr<Session>*>(param));
  auto s = *holder;
  if (!s || s->stopFlag.load()) {
    InterlockedExchange(&gWakeVerifyBusy, 0);
    return 0;
  }
  if (!s->active()) {
    if (window && IsWindow(window)) PostMessageW(window, WM_APP + 27, 0, 0);
    InterlockedExchange(&gWakeVerifyBusy, 0);
    return 0;
  }
  ULONGLONG deadline = GetTickCount64() + 10000ULL;
  while (GetTickCount64() < deadline) {
    if (s->stopFlag.load()) { InterlockedExchange(&gWakeVerifyBusy, 0); return 0; }
    if (!currentLocalIP(true).empty()) break;
    Sleep(500);
  }
  if (s->stopFlag.load()) { InterlockedExchange(&gWakeVerifyBusy, 0); return 0; }
  if (!s->active()) {
    if (window && IsWindow(window)) PostMessageW(window, WM_APP + 27, 0, 0);
    InterlockedExchange(&gWakeVerifyBusy, 0);
    return 0;
  }
  bool needsRestart = false;
  Mode em = s->effectiveMode;
  std::string addr, gen, lip;
  SOCKET lst = INVALID_SOCKET;
  bool tunnelAlive = false;
  {
    std::lock_guard<std::mutex> lock(s->mutex);
    addr = s->address;
    gen = s->genID;
    lip = s->localIP;
    lst = s->listener;
    if (s->tunnelProc) {
      tunnelAlive = (WaitForSingleObject(s->tunnelProc, 0) == WAIT_TIMEOUT);
    }
  }
  if (addr.empty()) {
    InterlockedExchange(&gWakeVerifyBusy, 0);
    return 0;
  }
  if (em == MODE_LOCAL) {
    std::string nowIP = currentLocalIP(true);
    if (nowIP.empty() || nowIP != lip || lst == INVALID_SOCKET) {
      needsRestart = true;
    }
  } else {
    if (!tunnelAlive) {
      needsRestart = true;
    } else {
      std::string host;
      size_t schemePos = addr.find("://");
      if (schemePos != std::string::npos) {
        size_t hostStart = schemePos + 3;
        size_t hostEnd = addr.find_first_of("/?#:", hostStart);
        host = (hostEnd == std::string::npos) ? addr.substr(hostStart) : addr.substr(hostStart, hostEnd - hostStart);
      }
      if (host.empty()) {
        needsRestart = true;
      } else {
        std::string body;
        int status = 0;
        std::wstring healthPath = L"/ocp-health/" + fromUtf8(gen);
        bool ok = winHttpGet(fromUtf8(host), INTERNET_DEFAULT_HTTPS_PORT, true, healthPath, nullptr, 3500, body, status);
        if (!ok || status != 200 || body != ("OCP ready " + gen)) {
          needsRestart = true;
        }
      }
    }
  }
  if (needsRestart && !s->stopFlag.load() && window && IsWindow(window)) {
    PostMessageW(window, WM_APP + 27, 1, 0);
  }
  InterlockedExchange(&gWakeVerifyBusy, 0);
  return 0;
}

static void verifyActiveSessionAfterWake() {
  if (!gSession) return;
  if (!gSession->active()) {
    stop();
    gNotice = local(L"Phiên đã hết hạn.", L"Session expired.");
    refreshDialogUI();
    return;
  }
  {
    std::lock_guard<std::mutex> lock(gSession->mutex);
    if (gSession->address.empty()) return;
  }
  if (InterlockedCompareExchange(&gWakeVerifyBusy, 1, 0) != 0) return;
  auto* ctx = new std::shared_ptr<Session>(gSession);
  if (!QueueUserWorkItem(wakeVerifyWorker, ctx, WT_EXECUTELONGFUNCTION)) {
    delete ctx;
    InterlockedExchange(&gWakeVerifyBusy, 0);
  }
}

static void onPowerResume() {
  if (!gSession) return;
  {
    std::lock_guard<std::mutex> lock(gSession->mutex);
    pruneConnectedDevicesLocked(*gSession, GetTickCount64());
  }
  verifyActiveSessionAfterWake();
  refreshDialogUI();
}

static void onWakeRestartRequested() {
  if (!gSession) return;
  if (!gSession->active()) {
    stop();
    gNotice = local(L"Phiên đã hết hạn.", L"Session expired.");
    refreshDialogUI();
    return;
  }
  Mode prevMode = gSession->effectiveMode;
  bool prevFallback = gSession->allowLocalFallback;
  bool prevDownload = gSession->allowDownload;
  stop();
  gSelectedMode = prevMode;
  gConsent = true;
  gAllowFallback = prevFallback;
  startSession(prevDownload);
  if (gSession) {
    gNotice = local(L"Đã tự động tạo lại mã QR sau khi máy thức dậy.", L"Automatically refreshed QR code after wake.");
    refreshDialogUI();
  }
}

// ---------- Native Win32 Mac-Parity UI (OCPPhoneManagerView) ----------

static void rebuildVisibleClips(HWND dlg = nullptr) {
  gVisibleClipIdx.clear();
  std::wstring q = searchNormalize(gSearchText);
  for (size_t i = 0; i < history.size(); i++) {
    const auto& c = history[i];
    if (c.parts.empty()) continue;
    if (gTypeFilter && kindOf(c) != gTypeFilter) continue;
    if (!q.empty()) {
      std::wstring hay = displayLabel(c) + L" " + label(c) + L" " + c.source;
      if (searchScore(q, hay) < 0) continue;
    }
    gVisibleClipIdx.push_back(i);
  }
  HWND host = dlg ? dlg : gDialog;
  if (host) {
    HWND lb = GetDlgItem(host, ID_LIST);
    if (lb) {
      SendMessageW(lb, WM_SETREDRAW, FALSE, 0);
      SendMessageW(lb, LB_RESETCONTENT, 0, 0);
      for (size_t idx : gVisibleClipIdx) {
        std::wstring s = displayLabelPreview(history[idx], 140);
        if (s.size() > 140) s.resize(140);
        SendMessageW(lb, LB_ADDSTRING, 0, (LPARAM)s.c_str());
      }
      SendMessageW(lb, WM_SETREDRAW, TRUE, 0);
      InvalidateRect(lb, nullptr, FALSE);
    }
  }
}

static bool hasUnselectedVisible() {
  for (size_t idx : gVisibleClipIdx) {
    if (idx < history.size() && !gSelectedUIDs.count(history[idx].uid)) return true;
  }
  return false;
}

static void layoutPhoneDialog(HWND h, bool resizeWindow = false) {
  bool activeView = (gSession != nullptr) || gConnectionFailed;
  Mode sm = suggestedMode();
  bool showFallback = (!activeView && sm == MODE_INTERNET);
  bool hasQR = gSession && !gQR.empty() && !gQRUrl.empty();
  int devCount = 0;
  if (gSession) {
    std::lock_guard<std::mutex> lock(gSession->mutex);
    devCount = (int)gSession->connectedDevices.size();
  }
  int shownDevs = min(devCount, 5);
  int devCardH = (devCount > 0) ? (34 + shownDevs * 20 + (devCount > shownDevs ? 18 : 0)) : 0;
  int durCardYCalc = (hasQR ? 462 : 244) + 10;
  int devYCalc = durCardYCalc + 98 + (gConnectionFailed ? 92 : 48);
  int activeBaseH = hasQR ? 660 : (455 + (gConnectionFailed ? 46 : 0));
  int activeTargetH = (devCount > 0) ? max(activeBaseH, devYCalc + devCardH + 16) : activeBaseH;

  RECT work{};
  SystemParametersInfoW(SPI_GETWORKAREA, 0, &work, 0);
  int maxWorkH = max(480, (int)(work.bottom - work.top) - 16);
  int targetW = activeView ? 460 : 560;
  int targetH = min(maxWorkH, activeView ? activeTargetH : (showFallback ? 692 : 654));

  bool devCountChanged = (devCount != gLastLayoutDevCount);
  if (resizeWindow || activeView != gActiveLayout || devCountChanged) {
    bool viewChanged = (activeView != gActiveLayout);
    gActiveLayout = activeView;
    gLastLayoutDevCount = devCount;
    RECT wr{};
    GetWindowRect(h, &wr);
    int nx, ny;
    if (!viewChanged && devCountChanged) {
      // Keep top-left anchored when growing/shrinking for connected devices, clamping to work area.
      nx = max((int)work.left + 8, min((int)work.right - targetW - 8, (int)wr.left));
      ny = max((int)work.top + 8, min((int)work.bottom - targetH - 8, (int)wr.top));
    } else {
      int cx = (wr.left + wr.right) / 2;
      int cy = (wr.top + wr.bottom) / 2;
      nx = max((int)work.left + 8, min((int)work.right - targetW - 8, cx - targetW / 2));
      ny = max((int)work.top + 8, min((int)work.bottom - targetH - 8, cy - targetH / 2));
    }
    SetWindowPos(h, nullptr, nx, ny, targetW, targetH, SWP_NOZORDER | SWP_NOACTIVATE);
  }

  RECT rc{};
  GetClientRect(h, &rc);
  int w = rc.right, pad = 16, innerW = w - pad * 2;

  auto place = [&](int id, int x, int y, int cw, int ch, bool vis) {
    HWND c = GetDlgItem(h, id);
    if (!c) return;
    MoveWindow(c, x, y, cw, ch, FALSE);
    ShowWindow(c, vis ? SW_SHOW : SW_HIDE);
  };

  // Header Hide button
  place(ID_HIDE, w - pad - 76, 18, 76, 34, true);

  // Setup controls
  int modeY = 82, modeBtnW = (innerW - 24 - 12) / 3;
  place(ID_MODE_AUTO,     pad + 12,                     modeY, modeBtnW, 36, !activeView);
  place(ID_MODE_LOCAL,    pad + 12 + (modeBtnW + 6),    modeY, modeBtnW, 36, !activeView);
  place(ID_MODE_INTERNET, pad + 12 + (modeBtnW + 6) * 2, modeY, modeBtnW, 36, !activeView);

  // Selection panel controls (card y=166..482)
  int selY = 200;
  int typeW = 122;
  place(ID_SEARCH, pad + 40, selY + 6, innerW - 24 - typeW - 42, 22, !activeView);
  place(ID_TYPE, w - pad - 12 - typeW, selY, typeW, 34, !activeView);
  place(ID_LIST, pad + 12, selY + 42, innerW - 24, 198, !activeView && !gVisibleClipIdx.empty());
  place(ID_SEL_ALL, w - pad - 12 - 196, 448, 102, 26, !activeView);
  place(ID_SEL_CLEAR, w - pad - 12 - 88, 448, 88, 26, !activeView);

  // Consent card controls (y=494..targetH-16)
  int cy = 506;
  place(ID_CONSENT, pad + 12, cy, innerW - 24, 42, !activeView);
  int nextY = cy + 46;
  place(ID_FALLBACK, pad + 12, nextY, innerW - 24, 34, showFallback);
  if (showFallback) nextY += 38;
  // Caption occupies ~26px, Start button below it
  place(ID_START, pad + 12, nextY + 28, innerW - 24, 38, !activeView);

  // Active controls
  int qrBottom = hasQR ? 462 : 244;
  int halfW = (innerW - 8) / 2;
  bool isLocalQR = activeView && hasQR && gSession && gSession->effectiveMode == MODE_LOCAL;
  place(ID_COPY_LINK, pad, 420, isLocalQR ? halfW : innerW, 36, activeView && hasQR);
  place(ID_FIREWALL, pad + halfW + 8, 420, halfW, 36, isLocalQR);

  int durCardY = qrBottom + 10;
  place(ID_MINUTES, pad + 20, durCardY + 44, 58, 28, activeView);
  place(ID_APPLY_DUR, pad + 124, durCardY + 40, 128, 36, activeView);
  place(ID_UNLIMITED, pad + 260, durCardY + 40, innerW - 272, 36, activeView);

  int actY = durCardY + 98;
  place(ID_SWITCH_MODE, pad, actY, halfW, 38, activeView);
  place(ID_STOP, pad + halfW + 8, actY, halfW, 38, activeView);
  place(ID_RETRY, pad, actY + 46, innerW, 36, activeView && gConnectionFailed);

  // Enable/disable states
  EnableWindow(GetDlgItem(h, ID_START), gConsent && historyReadable);
  EnableWindow(GetDlgItem(h, ID_FALLBACK), gConsent);
  EnableWindow(GetDlgItem(h, ID_SEL_ALL), hasUnselectedVisible());
  EnableWindow(GetDlgItem(h, ID_SEL_CLEAR), !gSelectedUIDs.empty());
  EnableWindow(GetDlgItem(h, ID_COPY_LINK), hasQR);
  EnableWindow(GetDlgItem(h, ID_FIREWALL), isLocalQR);

  InvalidateRect(h, nullptr, FALSE);
}

static void refreshDialogUI() {
  if (!gDialog || !IsWindow(gDialog)) return;
  layoutPhoneDialog(gDialog, true);
  RedrawWindow(gDialog, nullptr, nullptr, RDW_INVALIDATE | RDW_ALLCHILDREN);
}

static void paintQRCode(HDC dc, const RECT& card) {
  // White rounded card with crisp pixel-exact QR modules + 4-module quiet zone
  alphaRect(dc, card, RGB(255, 255, 255), 255, 14);
  if (gQR.empty()) return;
  int pad = 12;
  int avail = min((int)(card.right - card.left) - pad * 2, (int)(card.bottom - card.top) - pad * 2);
  int totalMods = gQR.size + 8; // 4-module quiet zone on every side
  int cell = max(1, avail / totalMods);
  int qrPx = cell * totalMods;
  int ox = card.left + ((card.right - card.left) - qrPx) / 2;
  int oy = card.top + ((card.bottom - card.top) - qrPx) / 2;
  HBRUSH black = CreateSolidBrush(RGB(0, 0, 0));
  for (int y = 0; y < gQR.size; y++) {
    for (int x = 0; x < gQR.size; x++) {
      if (gQR.at(x, y)) {
        RECT cellRect{ox + (x + 4) * cell, oy + (y + 4) * cell, ox + (x + 5) * cell, oy + (y + 5) * cell};
        FillRect(dc, &cellRect, black);
      }
    }
  }
  DeleteObject(black);
}

static void paintPhoneDialog(HWND h, HDC screenDC, RECT r) {
  DoubleBuf db(screenDC, r);
  HDC dc = db.dc();
  solid(dc, r, baseColor());
  int w = r.right, pad = 16, innerW = w - pad * 2;
  bool activeView = (gSession != nullptr) || gConnectionFailed;

  // Header
  RECT iconBox{pad, 14, pad + 44, 58};
  alphaRect(dc, iconBox, panelColor(), 255, 12);
  glyph(dc, pad + 22, 36, 17, accent());
  textAt(dc, {pad + 54, 14, w - 104, 38}, local(L"Quản lý trên điện thoại", L"Manage on phone"), gBoldFont ? gBoldFont : titleFont, inkColor());
  textAt(dc, {pad + 54, 38, w - 104, 56}, L"Open Clipboard Pro", smallFont, muted());

  if (!activeView) {
    Mode sm = suggestedMode();
    std::string lip = currentLocalIP();

    // 1. Mode Picker Card
    RECT modeCard{pad, 70, w - pad, 154};
    alphaRect(dc, modeCard, panelColor(), 255, 14);
    int descIcon = (sm == MODE_LOCAL) ? 22 : 23;
    glyph(dc, pad + 20, 134, descIcon, muted(), false, 0.72f);
    std::wstring modeDesc = (sm == MODE_LOCAL)
        ? (std::wstring(local(L"Cùng Wi-Fi / hotspot, không cần Internet.", L"Same Wi-Fi / hotspot, works offline.")) +
           (lip.empty() ? L"" : (L"  (" + fromUtf8(lip) + L")")))
        : std::wstring(local(L"Kết nối từ xa qua HTTPS bằng mã QR riêng.", L"Remote HTTPS connection using your private QR."));
    textAt(dc, {pad + 34, 124, w - pad - 12, 146}, modeDesc, smallFont, muted());

    // 2. Shared Content Card
    RECT selCard{pad, 166, w - pad, 482};
    alphaRect(dc, selCard, panelColor(), 255, 14);
    textAt(dc, {pad + 12, 174, w - pad - 110, 196}, local(L"Chọn nội dung chia sẻ", L"Shared content"), titleFont, inkColor());
    std::wstring selCount = local(L"Đã chọn ", L"Selected: ") + std::to_wstring(gSelectedUIDs.size());
    textAt(dc, {w - pad - 120, 176, w - pad - 12, 196}, selCount, smallFont, accent(), DT_RIGHT | DT_VCENTER | DT_SINGLELINE | DT_NOPREFIX);

    // Search input pill background
    int typeW = 122;
    RECT searchBg{pad + 12, 200, w - pad - 12 - typeW - 8, 234};
    alphaRect(dc, searchBg, inkColor(), lightTheme() ? 16 : 18, 9);
    glyph(dc, pad + 26, 217, 16, muted(), false, 0.78f);

    if (gVisibleClipIdx.empty()) {
      textAt(dc, {pad + 12, 242, w - pad - 12, 440}, local(L"Không có mục phù hợp", L"No matching items"), uiFont, muted(), DT_CENTER | DT_VCENTER | DT_SINGLELINE | DT_NOPREFIX);
    }

    textAt(dc, {pad + 12, 450, w - pad - 210, 472}, local(L"Chỉ chia sẻ các mục đã chọn.", L"Only selected items are shared."), smallFont, muted());

    // 3. Consent Card
    bool showFallback = (sm == MODE_INTERNET);
    RECT consentCard{pad, 494, w - pad, showFallback ? 668 : 630};
    alphaRect(dc, consentCard, panelColor(), 255, 14);
    int capY = showFallback ? 592 : 554;
    textAt(dc, {pad + 14, capY, w - pad - 14, capY + 26},
           local(L"Không giới hạn số mục và dung lượng tệp. Kéo thả thư mục trên web tự đóng ZIP.",
                 L"No item or file size limit. Drop folders on the web page to auto-ZIP."),
           smallFont, muted(), DT_LEFT | DT_WORDBREAK | DT_NOPREFIX);

    if (!gNotice.empty()) {
      int ny = consentCard.bottom + 10;
      alphaCircle(dc, pad + 6, ny + 8, 3, accent(), 255);
      textAt(dc, {pad + 16, ny, w - pad, ny + 26}, gNotice, smallFont, muted(), DT_LEFT | DT_WORDBREAK | DT_NOPREFIX);
    }
  } else {
    // Active / Connecting / Failed view
    bool hasQR = gSession && !gQR.empty() && !gQRUrl.empty();
    Mode em = gSession ? gSession->effectiveMode : MODE_INTERNET;
    bool conn = gSession && gSession->connected.load();
    CloudStage stage = STAGE_NONE;
    int64_t dlBytes = 0, dlTotal = 0;
    ULONGLONG connSince = 0;
    double budget = kInternetTimeoutSec;
    double remSec = -1.0;
    bool unlim = (gDurationMinutes == 0);
    std::wstring sesNotice = gNotice;
    std::vector<std::string> devs;
    if (gSession) {
      std::lock_guard<std::mutex> lock(gSession->mutex);
      stage = gSession->cloudStage;
      dlBytes = gSession->downloadedBytes;
      dlTotal = gSession->downloadTotal;
      connSince = gSession->connectingSince;
      budget = gSession->connectionBudget;
      remSec = gSession->remainingSeconds();
      unlim = gSession->unlimited;
      if (!gSession->notice.empty()) sesNotice = gSession->notice;
      devs = gSession->connectedDevices;
    }

    if (hasQR) {
      // 300x300 crisp QR card centered
      int cardSz = 300;
      int cx = (w - cardSz) / 2;
      paintQRCode(dc, {cx, 70, cx + cardSz, 70 + cardSz});

      // Mode + status line below QR
      int infoY = 378;
      glyph(dc, pad + 10, infoY + 10, em == MODE_INTERNET ? 23 : 22, accent(), false, 0.78f);
      textAt(dc, {pad + 24, infoY, pad + 110, infoY + 20},
             em == MODE_INTERNET ? L"Internet" : local(L"Nội bộ", L"Local"), titleFont, accent());
      std::wstring statusStr;
      if (conn) statusStr = std::wstring(local(L"Điện thoại đã kết nối · ", L"Phone connected · "));
      if (unlim) statusStr += local(L"Không giới hạn thời gian", L"Unlimited duration");
      else {
        int sec = max(0, (int)ceil(remSec));
        wchar_t tbuf[32];
        swprintf(tbuf, 32, L"%d:%02d", sec / 60, sec % 60);
        statusStr += std::wstring(local(L"Còn lại ", L"Remaining ")) + tbuf;
      }
      textAt(dc, {pad + 108, infoY + 2, w - pad, infoY + 20}, statusStr, smallFont, conn ? RGB(86, 204, 126) : muted(), DT_RIGHT | DT_VCENTER | DT_SINGLELINE | DT_NOPREFIX);
      textAt(dc, {pad, infoY + 21, w - pad, infoY + 38},
             em == MODE_INTERNET ? local(L"Quét mã QR để kết nối ngay qua Cloudflare HTTPS.", L"Scan QR to connect directly over Cloudflare HTTPS.")
                                 : local(L"Cùng Wi-Fi rồi quét QR · Nếu bị chặn, nhấn Mở tường lửa LAN.", L"Same Wi-Fi then scan QR · If blocked, click Allow LAN firewall."),
             smallFont, muted(), DT_CENTER | DT_VCENTER | DT_SINGLELINE | DT_NOPREFIX);
    } else {
      // Cloudflared / Connecting / Failed progress card
      RECT progCard{pad, 72, w - pad, 238};
      alphaRect(dc, progCard, panelColor(), 255, 14);
      std::wstring head, sub;
      double frac = -1.0;
      if (gConnectionFailed) {
        head = local(L"Chưa kết nối được Internet", L"Internet connection unavailable");
        sub = sesNotice.empty() ? local(L"Thử lại hoặc chuyển sang nội bộ.", L"Retry or switch to local.") : sesNotice;
      } else if (stage == STAGE_DOWNLOADING) {
        head = local(L"Đang tải Cloudflared…", L"Downloading Cloudflared…");
        if (dlTotal > 0) {
          frac = min(1.0, max(0.0, double(dlBytes) / double(dlTotal)));
          wchar_t b[96];
          swprintf(b, 96, L"%d%% · %.1f MB / %.1f MB", int(frac * 100), dlBytes / 1048576.0, dlTotal / 1048576.0);
          sub = b;
        } else {
          wchar_t b[64];
          swprintf(b, 64, L"%.1f MB", dlBytes / 1048576.0);
          sub = b;
        }
      } else if (stage == STAGE_VERIFYING) {
        head = local(L"Đang xác minh SHA-256…", L"Verifying SHA-256…");
        sub = local(L"Kiểm tra toàn vẹn tệp tải xuống.", L"Verifying downloaded binary integrity.");
      } else if (stage == STAGE_CONNECTING) {
        head = local(L"Đang kết nối Internet…", L"Connecting to Internet…");
        double el = connSince ? double(GetTickCount64() - connSince) / 1000.0 : 0.0;
        frac = min(1.0, max(0.0, el / max(1.0, budget)));
        int rem = max(0, (int)ceil(budget - el));
        sub = std::wstring(local(L"Đã chờ ", L"Elapsed ")) + std::to_wstring((int)el) + local(L" giây · Còn ", L"s · Timeout ") + std::to_wstring(rem) + local(L" giây", L"s");
      } else {
        head = local(L"Đang kiểm tra Cloudflared…", L"Checking Cloudflared…");
        sub = local(L"Chuẩn bị đường hầm HTTPS an toàn.", L"Preparing secure HTTPS tunnel.");
      }
      glyph(dc, pad + 26, 108, gConnectionFailed ? 8 : 23, gConnectionFailed ? RGB(240, 165, 65) : accent());
      textAt(dc, {pad + 48, 92, w - pad - 14, 118}, head, titleFont, inkColor());
      textAt(dc, {pad + 48, 120, w - pad - 14, 166}, sub, smallFont, muted(), DT_LEFT | DT_WORDBREAK | DT_NOPREFIX);
      if (frac >= 0.0) {
        RECT barBg{pad + 16, 182, w - pad - 16, 190};
        alphaRect(dc, barBg, inkColor(), 24, 4);
        int fillW = max(8, (int)((barBg.right - barBg.left) * frac));
        alphaRect(dc, {barBg.left, barBg.top, barBg.left + fillW, barBg.bottom}, accent(), 255, 4);
      }
      if (!sesNotice.empty() && !gConnectionFailed) {
        textAt(dc, {pad + 16, 202, w - pad - 16, 228}, sesNotice, smallFont, muted());
      }
    }

    // Duration card
    int durCardY = (hasQR ? 462 : 244) + 10;
    RECT durCard{pad, durCardY, w - pad, durCardY + 86};
    alphaRect(dc, durCard, panelColor(), 255, 14);
    glyph(dc, pad + 22, durCardY + 20, 25, accent(), false, 0.78f);
    textAt(dc, {pad + 36, durCardY + 10, w - pad - 12, durCardY + 30}, local(L"Thời gian chia sẻ", L"Sharing duration"), uiFont, inkColor());
    RECT minPill{pad + 14, durCardY + 40, pad + 116, durCardY + 76};
    alphaRect(dc, minPill, baseColor(), 255, 10);
    textAt(dc, {pad + 82, durCardY + 40, pad + 112, durCardY + 76}, local(L"phút", L"min"), smallFont, muted(), DT_LEFT | DT_VCENTER | DT_SINGLELINE | DT_NOPREFIX);

    // Connected devices card
    if (!devs.empty()) {
      int devY = durCardY + 98 + (gConnectionFailed ? 92 : 48);
      int shown = min((int)devs.size(), 5);
      int extra = (int)devs.size() - shown;
      RECT devCard{pad, devY, w - pad, devY + 34 + shown * 20 + (extra > 0 ? 18 : 0)};
      alphaRect(dc, devCard, panelColor(), 255, 12);
      glyph(dc, pad + 20, devY + 16, 36, muted(), false, 0.72f);
      std::wstring devHead = std::wstring(local(L"Thiết bị đã kết nối", L"Connected devices")) + L" (" + std::to_wstring(devs.size()) + L")";
      textAt(dc, {pad + 34, devY + 6, w - pad - 12, devY + 26}, devHead, smallFont, muted());
      for (int i = 0; i < shown; i++) {
        int dy = devY + 30 + i * 20;
        alphaCircle(dc, pad + 18, dy + 8, 3, RGB(86, 204, 126), 255);
        textAt(dc, {pad + 28, dy, w - pad - 12, dy + 18}, fromUtf8(devs[i]), smallFont, inkColor());
      }
      if (extra > 0) {
        int dy = devY + 30 + shown * 20;
        std::wstring moreStr = L"+" + std::to_wstring(extra) + local(L" thiết bị khác", L" more devices");
        textAt(dc, {pad + 28, dy, w - pad - 12, dy + 18}, moreStr, smallFont, muted());
      }
    }
  }
}

static LRESULT CALLBACK phoneListSubclass(HWND h, UINT m, WPARAM w, LPARAM l, UINT_PTR, DWORD_PTR) {
  static int wheelCarry = 0;
  if (m == WM_ERASEBKGND) {
    HDC dc = (HDC)w;
    RECT rc{};
    GetClientRect(h, &rc);
    int cnt = (int)SendMessageW(h, LB_GETCOUNT, 0, 0);
    int top = (int)SendMessageW(h, LB_GETTOPINDEX, 0, 0);
    int itemH = (int)SendMessageW(h, LB_GETITEMHEIGHT, 0, 0);
    int usedBottom = (cnt > top && itemH > 0) ? (cnt - top) * itemH : 0;
    if (usedBottom < rc.bottom) {
      RECT rem{0, usedBottom, rc.right, rc.bottom};
      solid(dc, rem, panelColor());
    }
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
    if (row != gHoverRow) {
      int old = gHoverRow;
      gHoverRow = row;
      RECT rr{};
      if (old >= 0 && SendMessageW(h, LB_GETITEMRECT, old, (LPARAM)&rr) != LB_ERR) InvalidateRect(h, &rr, FALSE);
      if (row >= 0 && SendMessageW(h, LB_GETITEMRECT, row, (LPARAM)&rr) != LB_ERR) InvalidateRect(h, &rr, FALSE);
    }
  }
  if (m == WM_MOUSELEAVE) {
    int old = gHoverRow;
    gHoverRow = -1;
    RECT rr{};
    if (old >= 0 && SendMessageW(h, LB_GETITEMRECT, old, (LPARAM)&rr) != LB_ERR) InvalidateRect(h, &rr, FALSE);
  }
  if (m == WM_LBUTTONDOWN || m == WM_LBUTTONDBLCLK) {
    LRESULT hit = SendMessageW(h, LB_ITEMFROMPOINT, 0, l);
    if (!HIWORD(hit) && LOWORD(hit) < gVisibleClipIdx.size()) {
      size_t idx = gVisibleClipIdx[LOWORD(hit)];
      if (idx < history.size()) {
        const std::wstring& uid = history[idx].uid;
        if (gSelectedUIDs.count(uid)) gSelectedUIDs.erase(uid);
        else gSelectedUIDs.insert(uid);
        RECT rr{};
        if (SendMessageW(h, LB_GETITEMRECT, LOWORD(hit), (LPARAM)&rr) != LB_ERR) InvalidateRect(h, &rr, FALSE);
        if (gDialog) {
          EnableWindow(GetDlgItem(gDialog, ID_SEL_ALL), hasUnselectedVisible());
          EnableWindow(GetDlgItem(gDialog, ID_SEL_CLEAR), !gSelectedUIDs.empty());
          InvalidateRect(gDialog, nullptr, FALSE);
        }
      }
    }
    return 0;
  }
  if (m == WM_NCDESTROY) {
    wheelCarry = 0;
    RemoveWindowSubclass(h, phoneListSubclass, 71);
  }
  return DefSubclassProc(h, m, w, l);
}

static LRESULT CALLBACK phoneSearchSubclass(HWND h, UINT m, WPARAM w, LPARAM l, UINT_PTR, DWORD_PTR) {
  if (m == WM_PAINT || m == WM_PRINTCLIENT) {
    auto res = DefSubclassProc(h, m, w, l);
    if (GetWindowTextLengthW(h) == 0) {
      HDC dc = (m == WM_PRINTCLIENT) ? (HDC)w : GetDC(h);
      if (dc) {
        RECT r{};
        GetClientRect(h, &r);
        r.left += 2;
        textAt(dc, r, local(L"Tìm nội dung…", L"Search clipboard…"), uiFont, muted());
        if (m == WM_PAINT) ReleaseDC(h, dc);
      }
    }
    return res;
  }
  if (m == WM_NCDESTROY) RemoveWindowSubclass(h, phoneSearchSubclass, 72);
  return DefSubclassProc(h, m, w, l);
}

static void drawPhoneButton(DRAWITEMSTRUCT* d) {
  int id = d->CtlID;
  RECT r = d->rcItem;
  DoubleBuf db(d->hDC, r);
  HDC dc = db.dc();
  RECT lr{0, 0, r.right - r.left, r.bottom - r.top};

  bool inCard = (id == ID_MODE_AUTO || id == ID_MODE_LOCAL || id == ID_MODE_INTERNET ||
                 id == ID_TYPE || id == ID_SEL_ALL || id == ID_SEL_CLEAR ||
                 id == ID_CONSENT || id == ID_FALLBACK || id == ID_START ||
                 id == ID_APPLY_DUR || id == ID_UNLIMITED);
  COLORREF parentBg = inCard ? panelColor() : baseColor();
  solid(dc, lr, parentBg);

  bool disabled = (d->itemState & ODS_DISABLED) != 0;
  bool hover = !disabled && (hoveredButton == d->hwndItem);
  bool pressed = !disabled && ((d->itemState & ODS_SELECTED) != 0);

  // Custom macOS checkbox toggles for Consent & Fallback
  if (id == ID_CONSENT || id == ID_FALLBACK) {
    bool checked = (id == ID_CONSENT) ? gConsent : gAllowFallback;
    RECT box{2, 4, 20, 22};
    if (checked) {
      alphaRect(dc, box, blendColor(panelColor(), inkColor(), lightTheme() ? 0.14 : 0.22), disabled ? 130 : 255, 5);
      glyph(dc, 11, 13, 28, disabled ? muted() : accent(), false, 0.55f);
    } else {
      alphaRect(dc, box, inkColor(), hover ? 34 : 20, 5);
    }
    std::wstring labelTxt;
    if (id == ID_CONSENT) {
      labelTxt = (suggestedMode() == MODE_INTERNET)
                     ? local(L"Cho phép thiết bị có mã QR riêng truy cập qua Cloudflare HTTPS (thêm, sửa, xóa). Không chia sẻ QR.",
                             L"Allow devices with this private QR via Cloudflare HTTPS (add/edit/delete). Never share QR.")
                     : local(L"Tôi tin cậy mạng này và cho phép thêm, sửa, xóa nội dung. Kết nối nội bộ không được mã hóa.",
                             L"I trust this network and allow add/edit/delete. Local HTTP is not encrypted.");
    } else {
      labelTxt = local(L"Tự chuyển sang nội bộ nếu Internet quá 15 giây (mạng tin cậy, HTTP không mã hóa).",
                       L"Auto-switch to local if Internet takes over 15s (trusted network, unencrypted HTTP).");
    }
    textAt(dc, {28, 2, lr.right - 2, lr.bottom}, labelTxt, smallFont, disabled ? muted() : inkColor(), DT_LEFT | DT_WORDBREAK | DT_NOPREFIX);
    return;
  }

  // Plain link buttons (Select all / Clear all)
  if (id == ID_SEL_ALL || id == ID_SEL_CLEAR) {
    std::wstring t = (id == ID_SEL_ALL)
                         ? ((gSearchText.empty() && gTypeFilter == 0) ? local(L"Chọn tất cả", L"Select all") : local(L"Chọn kết quả", L"Select results"))
                         : local(L"Bỏ chọn hết", L"Clear all");
    if (hover) alphaRect(dc, lr, accent(), 22, 6);
    textAt(dc, lr, t, smallFont, disabled ? muted() : accent(), DT_CENTER | DT_VCENTER | DT_SINGLELINE | DT_NOPREFIX);
    return;
  }

  // Mode segmented buttons
  if (id == ID_MODE_AUTO || id == ID_MODE_LOCAL || id == ID_MODE_INTERNET) {
    Mode m = (id == ID_MODE_AUTO) ? MODE_AUTO : (id == ID_MODE_LOCAL) ? MODE_LOCAL : MODE_INTERNET;
    bool active = (gSelectedMode == m);
    if (active) alphaRect(dc, lr, blendColor(panelColor(), inkColor(), lightTheme() ? 0.08 : 0.14), 255, 9);
    else alphaRect(dc, lr, inkColor(), hover ? 26 : 14, 9);
    int icon = (m == MODE_AUTO) ? 21 : (m == MODE_LOCAL) ? 22 : 23;
    std::wstring t = (m == MODE_AUTO) ? local(L"Tự động", L"Auto") : (m == MODE_LOCAL) ? local(L"Nội bộ", L"Local") : L"Internet";
    COLORREF fg = active ? accent() : muted();
    auto old = SelectObject(dc, uiFont);
    SIZE sz{};
    GetTextExtentPoint32W(dc, t.c_str(), (int)t.size(), &sz);
    SelectObject(dc, old);
    int totalW = 20 + sz.cx;
    int sx = max(6, ((int)lr.right - totalW) / 2);
    glyph(dc, sx + 8, lr.bottom / 2, icon, fg, false, 0.78f);
    textAt(dc, {sx + 20, 0, lr.right - 4, lr.bottom}, t, uiFont, fg, DT_LEFT | DT_VCENTER | DT_SINGLELINE | DT_NOPREFIX);
    return;
  }

  // Type filter dropdown
  if (id == ID_TYPE) {
    alphaRect(dc, lr, inkColor(), hover ? 28 : 16, 9);
    textAt(dc, {10, 0, lr.right - 22, lr.bottom}, typeLabel(gTypeFilter), smallFont, inkColor(), DT_LEFT | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS | DT_NOPREFIX);
    glyph(dc, lr.right - 13, lr.bottom / 2, 19, muted(), false, 0.62f);
    return;
  }

  // Standard Mac OCPPhoneButton (primary or secondary surface)
  bool primary = (id == ID_START || id == ID_APPLY_DUR || id == ID_SWITCH_MODE ||
                  (id == ID_UNLIMITED && gDurationMinutes == 0));
  int icon = 0;
  std::wstring labelTxt;
  if (id == ID_HIDE) { icon = 11; labelTxt = local(L"Ẩn", L"Hide"); }
  else if (id == ID_START) { icon = 17; labelTxt = local(L"Tạo mã QR", L"Create QR"); }
  else if (id == ID_COPY_LINK) {
    icon = (gLinkCopyState == 1) ? 28 : 24;
    labelTxt = (gLinkCopyState == 1) ? local(L"Đã sao chép link", L"Link copied") : local(L"Sao chép link", L"Copy link");
  } else if (id == ID_FIREWALL) {
    icon = (gFirewallState == 1) ? 28 : 40;
    labelTxt = (gFirewallState == 1) ? local(L"Đã mở tường lửa LAN", L"LAN firewall allowed")
                                     : local(L"Mở tường lửa LAN", L"Allow LAN firewall");
  } else if (id == ID_APPLY_DUR) { icon = 28; labelTxt = local(L"Áp dụng", L"Apply"); }
  else if (id == ID_UNLIMITED) { icon = 32; labelTxt = local(L"Không giới hạn", L"Unlimited"); }
  else if (id == ID_SWITCH_MODE) {
    icon = 26;
    Mode em = gSession ? gSession->effectiveMode : MODE_INTERNET;
    labelTxt = (em == MODE_LOCAL) ? local(L"Chuyển sang Internet", L"Switch to Internet") : local(L"Chuyển sang nội bộ", L"Switch to local");
  } else if (id == ID_STOP) { icon = 27; labelTxt = local(L"Dừng chia sẻ", L"Stop sharing"); }
  else if (id == ID_RETRY) { icon = 31; labelTxt = local(L"Thử lại", L"Retry"); }

  if (primary) {
    alphaRect(dc, lr, blendColor(panelColor(), inkColor(), lightTheme() ? 0.08 : 0.14), disabled ? 120 : 255, 9);
  } else {
    if (inCard) alphaRect(dc, lr, baseColor(), disabled ? 160 : 255, 9);
    else alphaRect(dc, lr, panelColor(), disabled ? 140 : 255, 9);
    if (hover || pressed) alphaRect(dc, lr, inkColor(), pressed ? 28 : 16, 9);
  }
  COLORREF fg = disabled ? muted() : (primary ? accent() : inkColor());
  auto old = SelectObject(dc, uiFont);
  SIZE sz{};
  GetTextExtentPoint32W(dc, labelTxt.c_str(), (int)labelTxt.size(), &sz);
  SelectObject(dc, old);
  int totalW = (icon ? 20 : 0) + sz.cx;
  int sx = max(8, ((int)lr.right - totalW) / 2);
  if (icon) {
    glyph(dc, sx + 8, lr.bottom / 2, icon, fg, false, 0.78f);
    textAt(dc, {sx + 20, 0, lr.right - 6, lr.bottom}, labelTxt, uiFont, fg, DT_LEFT | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS | DT_NOPREFIX);
  } else {
    textAt(dc, lr, labelTxt, uiFont, fg, DT_CENTER | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS | DT_NOPREFIX);
  }
}

static void drawPhoneClipRow(DRAWITEMSTRUCT* d) {
  RECT r = d->rcItem;
  DoubleBuf db(d->hDC, r);
  HDC dc = db.dc();
  RECT lr{0, 0, r.right - r.left, r.bottom - r.top};
  solid(dc, lr, panelColor());
  if (d->itemID == (UINT)-1 || d->itemID >= gVisibleClipIdx.size()) return;
  size_t idx = gVisibleClipIdx[d->itemID];
  if (idx >= history.size()) return;
  const Clip& c = history[idx];
  bool sel = gSelectedUIDs.count(c.uid) != 0;
  bool hov = ((int)d->itemID == gHoverRow);

  RECT card{0, 2, lr.right - 2, lr.bottom - 3};
  if (sel) alphaRect(dc, card, blendColor(panelColor(), inkColor(), lightTheme() ? 0.08 : 0.12), 255, 10);
  else alphaRect(dc, card, inkColor(), hov ? 22 : 12, 10);

  int mid = (card.top + card.bottom) / 2;
  RECT thumb{card.left + 8, mid - 18, card.left + 44, mid + 18};
  alphaRect(dc, thumb, inkColor(), lightTheme() ? 12 : 18, 9);
  int k = kindOf(c);
  if ((k == 3 && imagePart(c)) || k == 4) {
    RECT inner = thumb;
    InflateRect(&inner, -2, -2);
    if (!drawThumb(dc, inner, c)) glyph(dc, (thumb.left + thumb.right) / 2, mid, (k == 4) ? 35 : 33, accent(), false, 0.8f);
  } else {
    int ic = (k == 3) ? 33 : (k == 1) ? 34 : 2;
    glyph(dc, (thumb.left + thumb.right) / 2, mid, ic, accent(), false, 0.8f);
  }

  std::wstring title = displayLabelPreview(c, 180);
  for (auto& ch : title) if (ch == L'\r' || ch == L'\n' || ch == L'\t') ch = L' ';
  textAt(dc, {card.left + 54, card.top + 6, card.right - 38, mid + 3}, title, uiFont, inkColor());
  std::wstring sub = std::wstring(typeLabel(k)) + L" · " + (c.source.empty() ? L"OCP" : c.source);
  textAt(dc, {card.left + 54, mid + 3, card.right - 38, card.bottom - 5}, sub, smallFont, muted());

  // Right-side circular checkmark indicator (exact macOS OCPPhoneManagerView)
  int cx = card.right - 19;
  if (sel) {
    alphaCircle(dc, cx, mid, 10, accent(), 255);
    glyph(dc, cx, mid, 28, lightTheme() ? RGB(255, 255, 255) : baseColor(), false, 0.56f);
  } else {
    strokeRounded(dc, {cx - 9, mid - 9, cx + 9, mid + 9}, muted(), 160, 1.5f, 9);
  }
}

static LRESULT CALLBACK proc(HWND h, UINT m, WPARAM w, LPARAM l) {
  switch (m) {
    case WM_CREATE: {
      gDialog = h;
      applyBorderless(h);
      applyWindowChrome(h);
      if (!gBoldFont) {
        gBoldFont = CreateFontW(-18, 0, 0, 0, FW_BOLD, FALSE, FALSE, FALSE, DEFAULT_CHARSET,
                                OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, ANTIALIASED_QUALITY, DEFAULT_PITCH, L"Segoe UI");
      }
      if (!gMonoFont) {
        gMonoFont = CreateFontW(-12, 0, 0, 0, FW_SEMIBOLD, FALSE, FALSE, FALSE, DEFAULT_CHARSET,
                                OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, ANTIALIASED_QUALITY, FIXED_PITCH, L"Consolas");
      }
      gDurationMinutes = loadSavedDuration();
      currentLocalIP(true);

      sb(h, ID_HIDE, local(L"Ẩn", L"Hide"), 0, 0, 76, 34);
      sb(h, ID_MODE_AUTO, local(L"Tự động", L"Auto"), 0, 0, 100, 36);
      sb(h, ID_MODE_LOCAL, local(L"Nội bộ", L"Local"), 0, 0, 100, 36);
      sb(h, ID_MODE_INTERNET, L"Internet", 0, 0, 100, 36);

      HWND search = themedChild(h, L"EDIT", gSearchText, ES_AUTOHSCROLL | WS_TABSTOP, ID_SEARCH, 0, 0, 200, 22);
      SetWindowSubclass(search, phoneSearchSubclass, 72, 0);
      sb(h, ID_TYPE, typeLabel(gTypeFilter), 0, 0, 120, 34);

      HWND lb = themedChild(h, L"LISTBOX", L"", LBS_OWNERDRAWFIXED | LBS_HASSTRINGS | LBS_NOINTEGRALHEIGHT | WS_VSCROLL | WS_TABSTOP, ID_LIST, 0, 0, 400, 200);
      SendMessageW(lb, LB_SETITEMHEIGHT, 0, 54);
      SetWindowSubclass(lb, phoneListSubclass, 71, 0);
      applyDarkScrollbar(lb);

      sb(h, ID_SEL_ALL, local(L"Chọn tất cả", L"Select all"), 0, 0, 100, 26);
      sb(h, ID_SEL_CLEAR, local(L"Bỏ chọn hết", L"Clear all"), 0, 0, 88, 26);
      sb(h, ID_CONSENT, L"", 0, 0, 400, 42);
      sb(h, ID_FALLBACK, L"", 0, 0, 400, 34);
      sb(h, ID_START, local(L"Tạo mã QR", L"Create QR"), 0, 0, 400, 38);

      // Active controls
      sb(h, ID_COPY_LINK, local(L"Sao chép link", L"Copy link"), 0, 0, 400, 36);
      sb(h, ID_FIREWALL, local(L"Mở tường lửa LAN", L"Allow LAN firewall"), 0, 0, 200, 36);
      HWND minEdit = themedChild(h, L"EDIT", std::to_wstring(gDurationMinutes), ES_NUMBER | ES_CENTER | WS_TABSTOP, ID_MINUTES, 0, 0, 58, 28);
      SendMessageW(minEdit, EM_SETLIMITTEXT, 4, 0);
      sb(h, ID_APPLY_DUR, local(L"Áp dụng", L"Apply"), 0, 0, 120, 36);
      sb(h, ID_UNLIMITED, local(L"Không giới hạn", L"Unlimited"), 0, 0, 140, 36);
      sb(h, ID_SWITCH_MODE, local(L"Chuyển chế độ", L"Switch mode"), 0, 0, 200, 38);
      sb(h, ID_STOP, local(L"Dừng chia sẻ", L"Stop sharing"), 0, 0, 200, 38);
      sb(h, ID_RETRY, local(L"Thử lại", L"Retry"), 0, 0, 400, 36);

      // Prune stale selected UIDs
      std::set<std::wstring> valid;
      for (const auto& c : history) if (gSelectedUIDs.count(c.uid)) valid.insert(c.uid);
      gSelectedUIDs.swap(valid);

      rebuildVisibleClips(h);
      layoutPhoneDialog(h, true);
      SetTimer(h, 1, 500, nullptr);
      return 0;
    }
    case WM_NCCALCSIZE:
    case WM_NCPAINT: return 0;
    case WM_NCACTIVATE: return TRUE;
    case WM_NCHITTEST: return borderHit(h, l, 62);
    case WM_ERASEBKGND: return 1;
    case WM_PAINT: {
      PAINTSTRUCT ps;
      HDC dc = BeginPaint(h, &ps);
      RECT r{};
      GetClientRect(h, &r);
      paintPhoneDialog(h, dc, r);
      EndPaint(h, &ps);
      return 0;
    }
    case WM_DRAWITEM: {
      auto* d = (DRAWITEMSTRUCT*)l;
      if (d->CtlID == ID_LIST) drawPhoneClipRow(d);
      else drawPhoneButton(d);
      return TRUE;
    }
    case WM_CTLCOLOREDIT: {
      HDC dc = (HDC)w;
      bool isMin = ((HWND)l == GetDlgItem(h, ID_MINUTES));
      SetTextColor(dc, inkColor());
      COLORREF bg = isMin ? baseColor() : blendColor(panelColor(), inkColor(), lightTheme() ? 0.06 : 0.07);
      SetBkColor(dc, bg);
      static HBRUSH searchBr = nullptr;
      static COLORREF lastBg = 0xFFFFFFFF;
      if (lastBg != bg) {
        if (searchBr) DeleteObject(searchBr);
        searchBr = CreateSolidBrush(bg);
        lastBg = bg;
      }
      return (LRESULT)(isMin ? baseBrush : searchBr);
    }
    case WM_CTLCOLORLISTBOX: {
      SetTextColor((HDC)w, inkColor());
      SetBkColor((HDC)w, panelColor());
      return (LRESULT)panelBrush;
    }
    case WM_TIMER: {
      ULONGLONG nowWall = currentWallMs();
      bool wokeFromGap = (gLastTimerWallMs > 0 && nowWall > gLastTimerWallMs && (nowWall - gLastTimerWallMs) >= 60000ULL);
      gLastTimerWallMs = nowWall;
      if (gSession && !gSession->active()) {
        stop();
        gNotice = local(L"Phiên đã hết hạn.", L"Session expired.");
        refreshDialogUI();
        return 0;
      }
      if (gSession) {
        int devCount = 0;
        {
          std::lock_guard<std::mutex> lock(gSession->mutex);
          pruneConnectedDevicesLocked(*gSession, GetTickCount64());
          devCount = (int)gSession->connectedDevices.size();
        }
        if (wokeFromGap) {
          verifyActiveSessionAfterWake();
        }
        if (devCount != gLastLayoutDevCount) {
          layoutPhoneDialog(h, true);
        }
        InvalidateRect(h, nullptr, FALSE);
      }
      return 0;
    }
    case WM_COMMAND: {
      int id = LOWORD(w), code = HIWORD(w);
      if (id == ID_HIDE) {
        DestroyWindow(h);
        return 0;
      }
      if (id == ID_SEARCH && code == EN_CHANGE) {
        gSearchText = input(GetDlgItem(h, ID_SEARCH));
        rebuildVisibleClips();
        layoutPhoneDialog(h, false);
        return 0;
      }
      if (id == ID_TYPE) {
        std::vector<std::wstring> opts;
        for (int i = 0; i < 6; i++) opts.push_back(typeLabel(i));
        int n = choice(h, GetDlgItem(h, ID_TYPE), opts, gTypeFilter);
        if (n >= 0 && n != gTypeFilter) {
          gTypeFilter = n;
          rebuildVisibleClips();
          layoutPhoneDialog(h, false);
        }
        return 0;
      }
      if (id == ID_MODE_AUTO || id == ID_MODE_LOCAL || id == ID_MODE_INTERNET) {
        Mode next = (id == ID_MODE_AUTO) ? MODE_AUTO : (id == ID_MODE_LOCAL) ? MODE_LOCAL : MODE_INTERNET;
        if (gSelectedMode != next) {
          gSelectedMode = next;
          gConsent = false;
          gAllowFallback = false;
          gNotice.clear();
          layoutPhoneDialog(h, true);
          RedrawWindow(h, nullptr, nullptr, RDW_INVALIDATE | RDW_ALLCHILDREN);
        }
        return 0;
      }
      if (id == ID_SEL_ALL) {
        for (size_t idx : gVisibleClipIdx) {
          if (idx < history.size()) gSelectedUIDs.insert(history[idx].uid);
        }
        layoutPhoneDialog(h, false);
        InvalidateRect(GetDlgItem(h, ID_LIST), nullptr, FALSE);
        return 0;
      }
      if (id == ID_SEL_CLEAR) {
        gSelectedUIDs.clear();
        layoutPhoneDialog(h, false);
        InvalidateRect(GetDlgItem(h, ID_LIST), nullptr, FALSE);
        return 0;
      }
      if (id == ID_CONSENT) {
        gConsent = !gConsent;
        if (!gConsent) gAllowFallback = false;
        layoutPhoneDialog(h, false);
        RedrawWindow(h, nullptr, nullptr, RDW_INVALIDATE | RDW_ALLCHILDREN);
        return 0;
      }
      if (id == ID_FALLBACK && gConsent) {
        gAllowFallback = !gAllowFallback;
        InvalidateRect(GetDlgItem(h, ID_FALLBACK), nullptr, FALSE);
        return 0;
      }
      if (id == ID_START && gConsent && !gSession) {
        Mode sm = suggestedMode();
        if (sm == MODE_INTERNET && !hasVerifiedCloudflared()) {
          std::wstring msg = std::wstring(local(L"Chia sẻ Internet cần Cloudflared (khoảng ", L"Internet sharing requires Cloudflared (about ")) +
                             kCfSizeLabel +
                             local(L"). Chỉ tải khi bạn đồng ý, xác minh SHA-256 và lưu bộ nhớ đệm để dùng lại. Không cần quyền quản trị.",
                                   L"). Downloads only with your approval, verifies SHA-256 and caches it for reuse. No administrator access required.");
          if (MessageBoxW(h, msg.c_str(), local(L"Tải và cài Cloudflared?", L"Download and install Cloudflared?"),
                          MB_YESNO | MB_ICONQUESTION) == IDYES) {
            startSession(true);
          }
        } else {
          startSession(false);
        }
        return 0;
      }
      if (id == ID_COPY_LINK && gSession && !gQRUrl.empty()) {
        bool ok = copyTextTransient(fromUtf8(gQRUrl));
        gLinkCopyState = ok ? 1 : -1;
        InvalidateRect(GetDlgItem(h, ID_COPY_LINK), nullptr, FALSE);
        return 0;
      }
      if (id == ID_FIREWALL && gSession && gSession->effectiveMode == MODE_LOCAL) {
        bool ok = allowLanFirewallRule(h);
        gFirewallState = ok ? 1 : -1;
        InvalidateRect(GetDlgItem(h, ID_FIREWALL), nullptr, FALSE);
        if (!ok) {
          MessageBoxW(h,
                      local(L"Chưa cấp quyền tường lửa LAN. Hãy chọn Có (Yes) ở hộp thoại UAC hoặc chuyển sang chế độ Internet.",
                            L"LAN firewall rule was not added. Accept the UAC prompt or switch to Internet mode."),
                      L"Open Clipboard Pro", MB_OK | MB_ICONWARNING);
        }
        return 0;
      }
      if (id == ID_APPLY_DUR) {
        std::wstring s = input(GetDlgItem(h, ID_MINUTES));
        int mins = _wtoi(s.c_str());
        if (mins > 0 && mins <= 10080) {
          gDurationMinutes = mins;
          if (gSession) {
            std::lock_guard<std::mutex> lock(gSession->mutex);
            gSession->applyDuration(mins);
          } else {
            saveSavedDuration(mins);
          }
          InvalidateRect(h, nullptr, FALSE);
          InvalidateRect(GetDlgItem(h, ID_UNLIMITED), nullptr, FALSE);
        }
        return 0;
      }
      if (id == ID_UNLIMITED) {
        gDurationMinutes = 0;
        SetDlgItemTextW(h, ID_MINUTES, L"0");
        if (gSession) {
          std::lock_guard<std::mutex> lock(gSession->mutex);
          gSession->applyDuration(0);
        } else {
          saveSavedDuration(0);
        }
        InvalidateRect(h, nullptr, FALSE);
        InvalidateRect(GetDlgItem(h, ID_UNLIMITED), nullptr, FALSE);
        return 0;
      }
      if (id == ID_SWITCH_MODE) {
        Mode cur = gSession ? gSession->effectiveMode : MODE_INTERNET;
        Mode next = (cur == MODE_LOCAL) ? MODE_INTERNET : MODE_LOCAL;
        stop();
        gSelectedMode = next;
        gConsent = false;
        gAllowFallback = false;
        gNotice.clear();
        rebuildVisibleClips(h);
        refreshDialogUI();
        return 0;
      }
      if (id == ID_STOP) {
        stop();
        gNotice.clear();
        rebuildVisibleClips(h);
        refreshDialogUI();
        return 0;
      }
      if (id == ID_RETRY && gConnectionFailed && !gSession) {
        gConnectionFailed = false;
        gConsent = true;
        startSession(true);
        return 0;
      }
      break;
    }
    case WM_CLOSE:
      DestroyWindow(h);
      return 0;
    case WM_DESTROY:
      KillTimer(h, 1);
      gDialog = nullptr;
      gHoverRow = -1;
      return 0;
  }
  return DefWindowProcW(h, m, w, l);
}

static void open() {
  if (gSession) {
    {
      std::lock_guard<std::mutex> lock(gSession->mutex);
      pruneConnectedDevicesLocked(*gSession, GetTickCount64());
    }
    verifyActiveSessionAfterWake();
  }
  if (gDialog && IsWindow(gDialog)) {
    if (!gSession) rebuildVisibleClips(gDialog);
    layoutPhoneDialog(gDialog, true);
    ShowWindow(gDialog, SW_SHOW);
    SetForegroundWindow(gDialog);
    return;
  }
  WNDCLASSW wc{};
  wc.lpfnWndProc = proc;
  wc.hInstance = GetModuleHandleW(nullptr);
  wc.lpszClassName = L"OCPPhoneManager";
  wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
  wc.hIcon = loadAppIcon(false);
  RegisterClassW(&wc);

  bool activeView = (gSession != nullptr) || gConnectionFailed;
  gActiveLayout = activeView;
  int w = activeView ? 460 : 560;
  int h = activeView ? 660 : 654;
  RECT mr{}, work{};
  GetWindowRect(window, &mr);
  SystemParametersInfoW(SPI_GETWORKAREA, 0, &work, 0);
  int x = max((int)work.left + 8, min((int)work.right - w - 8, (int)(mr.left + mr.right - w) / 2));
  int y = max((int)work.top + 8, min((int)work.bottom - h - 8, (int)(mr.top + mr.bottom - h) / 2));

  gDialog = CreateWindowExW(WS_EX_TOOLWINDOW, wc.lpszClassName, local(L"Quản lý trên điện thoại", L"Manage on phone"),
                            WS_POPUP | WS_SYSMENU | WS_CLIPCHILDREN, x, y, w, h, window, nullptr, wc.hInstance, nullptr);
  if (gDialog) {
    applyWindowIcon(gDialog);
    layoutPhoneDialog(gDialog, true);
    ShowWindow(gDialog, SW_SHOW);
    SetForegroundWindow(gDialog);
  }
}

static bool selfTest() {
  // 1. Verify full multi-version QR encoder on both local LAN and long Cloudflare HTTPS URLs.
  std::string token(64, 'a');
  ocpqr::Matrix qr1, qr2;
  if (!ocpqr::encode("http://192.168.1.42:54321/#" + token, qr1) || qr1.empty()) return false;
  if (!ocpqr::encode("https://cool-random-quick-tunnel-1234.trycloudflare.com/#" + token, qr2) || qr2.empty()) return false;
  if (ocpqr::encode(std::string(500, 'x'), qr1)) return false;

  // 2. Verify HTTP parser rejects smuggling / duplicate Content-Length.
  HttpReq parsed;
  size_t cl = 0;
  bool chunked = false;
  if (parseHttpHead("POST /api HTTP/1.1\r\nHost: h\r\nContent-Length: 1\r\nContent-Length: 2", parsed, cl, chunked)) return false;
  if (parseHttpHead("POST /api HTTP/1.1\r\nHost: h\r\nContent-Length: 1\r\nTransfer-Encoding: chunked", parsed, cl, chunked)) return false;
  if (!parseHttpHead("GET /api HTTP/1.1\r\nHost: h\r\nAuthorization: Bearer abc", parsed, cl, chunked) || cl != 0 || chunked) return false;

  // 3. Verify tunnel log URL extraction rejects api.trycloudflare.com and accepts real subdomain.
  if (!extractTryCloudflareHost("failed POST https://api.trycloudflare.com/tunnel").empty()) return false;
  if (extractTryCloudflareHost("INF | https://example-test-123.trycloudflare.com |") != "example-test-123.trycloudflare.com") return false;

  // 4. Verify live loopback HTTP listener + Bearer auth + /session + /ocp-health.
  auto s = createLocalListener("127.0.0.1", true);
  if (!s) return false;
  s->effectiveMode = MODE_LOCAL;
  s->durationMinutes = 5;
  s->expiresTick = GetTickCount64() + 60000ULL;
  auto* ctx = new std::shared_ptr<Session>(s);
  if (!QueueUserWorkItem(serverLoop, ctx, WT_EXECUTELONGFUNCTION)) { delete ctx; closesocket(s->listener); WSACleanup(); return false; }

  auto sendReq = [&](const std::string& method, const std::string& p, const std::string& auth) {
    std::string out;
    SOCKET c = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    if (c == INVALID_SOCKET) return out;
    DWORD to = 3000;
    setsockopt(c, SOL_SOCKET, SO_RCVTIMEO, (char*)&to, sizeof(to));
    setsockopt(c, SOL_SOCKET, SO_SNDTIMEO, (char*)&to, sizeof(to));
    sockaddr_in a{};
    a.sin_family = AF_INET;
    a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    a.sin_port = htons(s->port);
    if (connect(c, (sockaddr*)&a, sizeof(a)) == 0) {
      std::string r = method + " " + p + " HTTP/1.1\r\nHost: 127.0.0.1:" + std::to_string(s->port) +
                      (auth.empty() ? "" : ("\r\nAuthorization: " + auth)) + "\r\nConnection: close\r\n\r\n";
      send(c, r.data(), (int)r.size(), 0);
      char buf[4096];
      int n;
      while ((n = recv(c, buf, sizeof(buf), 0)) > 0) out.append(buf, (size_t)n);
    }
    closesocket(c);
    return out;
  };
  std::string unauth = sendReq("GET", "/session", "Bearer wrong");
  std::string authOk = sendReq("GET", "/session", "Bearer " + s->token);
  std::string health = sendReq("GET", "/ocp-health/" + s->genID, "");
  s->stopFlag = true;
  return unauth.find("HTTP/1.1 403") == 0 &&
         authOk.find("HTTP/1.1 200") == 0 && authOk.find("\"minutes\":\"5\"") != std::string::npos &&
         health.find("OCP ready " + s->genID) != std::string::npos;
}

}  // namespace ocpphone
