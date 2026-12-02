#define UNICODE
#define _UNICODE
#define WINVER 0x0601
#define _WIN32_WINNT 0x0601
#define NOMINMAX
#include <windows.h>
#include <commctrl.h>
#include <shellapi.h>
#include <shlobj.h>
#include <wincrypt.h>
#include <algorithm>
#include <cstdint>
#include <cstring>
#include <cwchar>
#include <string>
#include <vector>
#include <map>
#include <gdiplus.h>
#include <commdlg.h>
using namespace std;
#ifndef OCP_BUILD
#define OCP_BUILD L"local"
#endif
#define OCP_VERSION L"0.2.6"
static const wchar_t* buildTitle=L"Open Clipboard Pro v" OCP_VERSION L" - build " OCP_BUILD;
using Bytes=vector<BYTE>;
struct Part{wstring name;Bytes data;};
struct Clip{bool fav=false;uint32_t pin=0;wstring source;vector<Part> parts;};
static uint32_t pinCounter=0;
static int hoverRow=-1;
static vector<Clip> serialQueue;
struct Note{uint32_t id=0;bool floating=true,visible=true;uint32_t color=0;wstring title;Clip content;RECT rect{};};
static vector<Note> notes;
static map<uint32_t,HWND> noteWindows;
static uint32_t noteCounter=0;
static bool notesReadable=true,historyReadable=true,quitting=false;
static Note* noteById(uint32_t id){for(auto& n:notes)if(n.id==id)return &n;return nullptr;}
static HWND queueWindow=nullptr,queueList=nullptr;
static void refreshQueue();
static vector<Clip> history;
static vector<size_t> filtered;
static const size_t cap=128*1024*1024,partCap=24*1024*1024;
static HWND window,searchBox,listbox,preview,status,previous=nullptr,target=nullptr;
static bool paused=false,favorites=false,plain=false, vietnamese=true;
struct Shortcut{UINT id,mods,key; bool enabled;};
static vector<Shortcut> shortcuts;
static HWND shortcutWindow=nullptr;
static bool recordingShortcut=false;
static int theme=1;
static HBRUSH baseBrush=nullptr, panelBrush=nullptr;
static const wchar_t* tr(const wchar_t* key){
 if(!vietnamese)return key;
 if(wcscmp(key,L"Search clipboard...")==0)return L"Tìm clipboard...";
 if(wcscmp(key,L"Queue")==0)return L"Hàng đợi";
 if(wcscmp(key,L"Move up")==0)return L"Lên";
 if(wcscmp(key,L"Move down")==0)return L"Xuống";
 if(wcscmp(key,L"Remove")==0)return L"Bỏ mục";
 if(wcscmp(key,L"Close")==0)return L"Đóng";
 if(wcscmp(key,L"Export backup")==0)return L"Xuất sao lưu";
 if(wcscmp(key,L"Import backup")==0)return L"Nhập sao lưu";
 if(wcscmp(key,L"New note")==0)return L"Ghi chú mới";
 if(wcscmp(key,L"Notes")==0)return L"Ghi chú";
 if(wcscmp(key,L"Delete note")==0)return L"Xóa ghi chú";
 if(wcscmp(key,L"Delete this note?")==0)return L"Xóa ghi chú này?";
 if(wcscmp(key,L"Note title")==0)return L"Tiêu đề ghi chú";
 if(wcscmp(key,L"Could not save notes")==0)return L"Không lưu được ghi chú";
 if(wcscmp(key,L"Shortcuts")==0)return L"Phím tắt";
 if(wcscmp(key,L"Add to queue")==0)return L"Thêm vào hàng đợi";
 if(wcscmp(key,L"Paste next")==0)return L"Dán mục tiếp theo";
 if(wcscmp(key,L"Clear queue")==0)return L"Xóa hàng đợi";
 if(wcscmp(key,L"Pin to top")==0)return L"Ghim lên đầu";
 if(wcscmp(key,L"Unpin")==0)return L"Bỏ ghim";
 if(wcscmp(key,L"Edit content")==0)return L"Sửa nội dung";
 if(wcscmp(key,L"Open floating window")==0)return L"Mở trong cửa sổ nổi";
 if(wcscmp(key,L"Save")==0)return L"Lưu";
 if(wcscmp(key,L"Cancel")==0)return L"Hủy";
 if(wcscmp(key,L"Always on top")==0)return L"Luôn nổi";
 if(wcscmp(key,L"Text only for editing")==0)return L"Chỉ hỗ trợ sửa văn bản";
 if(wcscmp(key,L"Duplicate or missing item")==0)return L"Nội dung trùng hoặc mục không còn tồn tại";
 if(wcscmp(key,L"Copy")==0)return L"Sao chép";
 if(wcscmp(key,L"Direct paste")==0)return L"Dán trực tiếp";
 if(wcscmp(key,L"Favorite")==0)return L"Yêu thích";
 if(wcscmp(key,L"Delete")==0)return L"Xóa";
 if(wcscmp(key,L"Favorites")==0)return L"Yêu thích";
 if(wcscmp(key,L"Pause")==0)return L"Tạm dừng";
 if(wcscmp(key,L"Plain text")==0)return L"Văn bản thuần";
 if(wcscmp(key,L"Clear history")==0)return L"Xóa lịch sử";
 if(wcscmp(key,L"Open clipboard")==0)return L"Mở clipboard";
 if(wcscmp(key,L"Quit")==0)return L"Thoát";
 if(wcscmp(key,L"Paused")==0)return L"Tạm dừng";
 if(wcscmp(key,L"Recording")==0)return L"Đang ghi";
 if(wcscmp(key,L"Copied")==0)return L"Đã sao chép";
 if(wcscmp(key,L"Could not save history")==0)return L"Không lưu được lịch sử";
 if(wcscmp(key,L"Clear non-favorite clips?")==0)return L"Xóa các mục không yêu thích?";
 if(wcscmp(key,L"Copied. Press Ctrl+V in the target app.")==0)return L"Đã sao chép. Nhấn Ctrl+V tại ứng dụng đích.";
 if(wcscmp(key,L"Image")==0)return L"Hình ảnh";
 if(wcscmp(key,L"Files / folders")==0)return L"Tệp / thư mục";
 if(wcscmp(key,L"Rich content")==0)return L"Nội dung định dạng";
 return key;
}
static COLORREF baseColor(){return theme==0?RGB(239,245,251):theme==2?RGB(0,0,0):RGB(8,14,21);}
static COLORREF panelColor(){return theme==0?RGB(255,255,255):theme==2?RGB(15,15,15):RGB(16,25,35);}
static COLORREF inkColor(){return theme==0?RGB(27,45,64):RGB(234,242,247);}
static void readPrefs(){HKEY k;if(RegOpenKeyExW(HKEY_CURRENT_USER,L"Software\\OpenClipboardPro",0,KEY_READ,&k)==ERROR_SUCCESS){DWORD n=4,v=1;if(RegQueryValueExW(k,L"Language",nullptr,nullptr,(BYTE*)&v,&n)==ERROR_SUCCESS)vietnamese=v!=0;n=4;if(RegQueryValueExW(k,L"Theme",nullptr,nullptr,(BYTE*)&v,&n)==ERROR_SUCCESS&&v<=2)theme=v;RegCloseKey(k);}}
static vector<Shortcut> defaultShortcuts(){vector<Shortcut> v={{1,MOD_CONTROL|MOD_ALT,'V',true},{2,MOD_CONTROL|MOD_ALT,'T',true},{3,MOD_CONTROL|MOD_ALT,'N',true}};for(UINT i=0;i<10;i++){UINT key=i==9?'0':'1'+i;v.push_back({10+i,MOD_CONTROL|MOD_ALT,key,true});v.push_back({20+i,MOD_CONTROL|MOD_ALT|MOD_SHIFT,key,true});}return v;}
static wstring keyName(UINT k){if(k>='A'&&k<='Z'||k>='0'&&k<='9')return wstring(1,(wchar_t)k);if(k>=VK_F1&&k<=VK_F24)return L"F"+to_wstring(k-VK_F1+1);switch(k){case VK_SPACE:return L"Space";case VK_RETURN:return L"Enter";case VK_TAB:return L"Tab";case VK_ESCAPE:return L"Esc";case VK_BACK:return L"Backspace";case VK_DELETE:return L"Delete";case VK_INSERT:return L"Insert";case VK_HOME:return L"Home";case VK_END:return L"End";case VK_PRIOR:return L"Page Up";case VK_NEXT:return L"Page Down";case VK_LEFT:return L"Left";case VK_RIGHT:return L"Right";case VK_UP:return L"Up";case VK_DOWN:return L"Down";case VK_OEM_MINUS:return L"-";case VK_OEM_PLUS:return L"=";case VK_OEM_COMMA:return L",";case VK_OEM_PERIOD:return L".";case VK_OEM_1:return L";";case VK_OEM_2:return L"/";case VK_OEM_3:return L"`";case VK_OEM_4:return L"[";case VK_OEM_5:return L"Backslash";case VK_OEM_6:return L"]";case VK_OEM_7:return L"'";}if(k>=VK_NUMPAD0&&k<=VK_NUMPAD9)return L"Numpad "+to_wstring(k-VK_NUMPAD0);return L"Key "+to_wstring(k);}
static bool validShortcut(const Shortcut& s){return s.key&&((s.mods&(MOD_CONTROL|MOD_ALT|MOD_WIN))||(s.key>=VK_F1&&s.key<=VK_F24));}
static wstring shortcutLabel(const Shortcut& s){if(!s.enabled)return L"—";wstring t;if(s.mods&MOD_CONTROL)t+=L"Ctrl+";if(s.mods&MOD_ALT)t+=L"Alt+";if(s.mods&MOD_SHIFT)t+=L"Shift+";if(s.mods&MOD_WIN)t+=L"Win+";return t+keyName(s.key);}
static void loadShortcuts(){shortcuts=defaultShortcuts();HKEY k;if(RegOpenKeyExW(HKEY_CURRENT_USER,L"Software\\OpenClipboardPro",0,KEY_READ,&k)==ERROR_SUCCESS){for(auto& s:shortcuts){DWORD v[3]={},n=sizeof(v),type=0;wstring name=L"Shortcut"+to_wstring(s.id);if(RegQueryValueExW(k,name.c_str(),nullptr,&type,(BYTE*)v,&n)==ERROR_SUCCESS&&type==REG_BINARY&&n==sizeof(v)){Shortcut a{s.id,v[0]&15,v[1],v[2]!=0};if(validShortcut(a)&&a.key<=255)s=a;}}RegCloseKey(k);}}
static void saveShortcuts(){HKEY k;if(RegCreateKeyExW(HKEY_CURRENT_USER,L"Software\\OpenClipboardPro",0,nullptr,0,KEY_SET_VALUE,nullptr,&k,nullptr)==ERROR_SUCCESS){for(const auto& s:shortcuts){DWORD v[3]={s.mods,s.key,s.enabled?1u:0u};wstring name=L"Shortcut"+to_wstring(s.id);RegSetValueExW(k,name.c_str(),0,REG_BINARY,(BYTE*)v,sizeof(v));}RegCloseKey(k);}}
static void suspendShortcuts(){for(const auto& s:shortcuts)UnregisterHotKey(window,s.id);}
static bool registerShortcuts(){suspendShortcuts();bool ok=true;for(const auto& s:shortcuts)if(s.enabled&&!RegisterHotKey(window,s.id,s.mods|MOD_NOREPEAT,s.key))ok=false;return ok;}
static bool applyShortcut(size_t n,Shortcut next){if(n>=shortcuts.size()||!validShortcut(next))return false;for(size_t i=0;i<shortcuts.size();i++)if(i!=n&&next.enabled&&shortcuts[i].enabled&&next.mods==shortcuts[i].mods&&next.key==shortcuts[i].key)return false;auto old=shortcuts[n];UnregisterHotKey(window,old.id);if(next.enabled&&!RegisterHotKey(window,next.id,next.mods|MOD_NOREPEAT,next.key)){if(old.enabled)RegisterHotKey(window,old.id,old.mods|MOD_NOREPEAT,old.key);return false;}shortcuts[n]=next;saveShortcuts();return true;}
static void writePrefs(){HKEY k;if(RegCreateKeyExW(HKEY_CURRENT_USER,L"Software\\OpenClipboardPro",0,nullptr,0,KEY_SET_VALUE,nullptr,&k,nullptr)==ERROR_SUCCESS){DWORD v=vietnamese?1:0;RegSetValueExW(k,L"Language",0,REG_DWORD,(BYTE*)&v,4);v=theme;RegSetValueExW(k,L"Theme",0,REG_DWORD,(BYTE*)&v,4);RegCloseKey(k);}}
static DWORD sequence=0;
static wstring path;
static const wchar_t* cls=L"OpenClipboardProWin32";
static const vector<wstring> formats={L"text",L"files",L"dibv5",L"dib",L"HTML Format",L"Rich Text Format",L"PNG"};
static UINT format(const wstring& n){if(n==L"text")return CF_UNICODETEXT;if(n==L"files")return CF_HDROP;if(n==L"dibv5")return CF_DIBV5;if(n==L"dib")return CF_DIB;return RegisterClipboardFormatW(n.c_str());}
static wstring asText(const Bytes& b){wstring s;for(size_t i=0;i+1<b.size();i+=2){wchar_t c=wchar_t(b[i]|(b[i+1]<<8));if(!c)break;s+=c;}return s;}
static wstring label(const Clip& c){for(auto& p:c.parts)if(p.name==L"text"&&!asText(p.data).empty())return asText(p.data);for(auto& p:c.parts)if(p.name==L"files")return tr(L"Files / folders");for(auto& p:c.parts)if(p.name==L"dib"||p.name==L"dibv5"||p.name==L"PNG")return tr(L"Image");return tr(L"Rich content");}
static wstring lower(wstring s){if(!s.empty())CharLowerBuffW(&s[0],(DWORD)s.size());return s;}
static void put(Bytes& b,uint32_t n){for(int i=0;i<4;i++)b.push_back((BYTE)(n>>(8*i)));}
static void putBytes(Bytes& b,const Bytes& d){put(b,(uint32_t)d.size());b.insert(b.end(),d.begin(),d.end());}
static void putText(Bytes& b,const wstring& s){Bytes d;for(auto c:s){d.push_back((BYTE)c);d.push_back((BYTE)(c>>8));}putBytes(b,d);}
struct Reader{const Bytes& b;size_t i=0;bool ok=true;uint32_t num(){if(i>b.size()||b.size()-i<4){ok=false;return 0;}uint32_t n=0;for(int j=0;j<4;j++)n|=uint32_t(b[i++])<<(j*8);return n;}Bytes data(size_t max){size_t n=num();if(!ok||n>max||i>b.size()||n>b.size()-i){ok=false;return {};}Bytes d(b.begin()+i,b.begin()+i+n);i+=n;return d;}wstring text(){return asText(data(65536));}};
static Bytes encode(const vector<Clip>& h){Bytes b;put(b,0x3243504f);put(b,(uint32_t)h.size());for(auto& c:h){put(b,c.fav);put(b,c.pin);putText(b,c.source);put(b,(uint32_t)c.parts.size());for(auto& p:c.parts){putText(b,p.name);putBytes(b,p.data);}}return b;}
static bool decode(const Bytes& b,vector<Clip>& h){Reader r{b};uint32_t magic=r.num();if(magic!=0x3143504f&&magic!=0x3243504f)return false;size_t n=r.num();if(!r.ok||n>10000)return false;vector<Clip> tmp;for(size_t i=0;i<n;i++){Clip c;c.fav=r.num()!=0;if(magic==0x3243504f)c.pin=r.num();c.source=r.text();size_t k=r.num();if(!r.ok||!k||k>formats.size())return false;for(size_t j=0;j<k;j++){Part p;p.name=r.text();if(find(formats.begin(),formats.end(),p.name)==formats.end())return false;p.data=r.data(partCap);if(!r.ok||p.data.empty())return false;c.parts.push_back(move(p));}tmp.push_back(move(c));}if(!r.ok||r.i!=b.size())return false;h.swap(tmp);return true;}
static bool crypt(const Bytes& b,Bytes& out,bool enc){DATA_BLOB a{(DWORD)b.size(),const_cast<BYTE*>(b.data())},z{};BOOL ok=enc?CryptProtectData(&a,L"Open Clipboard Pro",nullptr,nullptr,nullptr,CRYPTPROTECT_UI_FORBIDDEN,&z):CryptUnprotectData(&a,nullptr,nullptr,nullptr,nullptr,CRYPTPROTECT_UI_FORBIDDEN,&z);if(!ok)return false;out.assign(z.pbData,z.pbData+z.cbData);LocalFree(z.pbData);return true;}
static bool writeEncrypted(const wstring& dest,const Bytes& b){if(dest.empty())return false;Bytes cipher;if(b.size()>cap||!crypt(b,cipher,true))return false;wstring tmp=dest+L".tmp";HANDLE h=CreateFileW(tmp.c_str(),GENERIC_WRITE,0,nullptr,CREATE_ALWAYS,FILE_ATTRIBUTE_NORMAL,nullptr);if(h==INVALID_HANDLE_VALUE)return false;DWORD n=0;BOOL ok=WriteFile(h,cipher.data(),(DWORD)cipher.size(),&n,nullptr)&&n==cipher.size()&&FlushFileBuffers(h);CloseHandle(h);if(ok)ok=MoveFileExW(tmp.c_str(),dest.c_str(),MOVEFILE_REPLACE_EXISTING|MOVEFILE_WRITE_THROUGH);if(!ok)DeleteFileW(tmp.c_str());return ok;}
static bool save(){return historyReadable&&writeEncrypted(path,encode(history));}
static wstring notesPath(){return path.empty()?L"":path.substr(0,path.find_last_of(L"\\")+1)+L"notes.dat";}
static Bytes encodeNotes(const vector<Note>& items){Bytes b;put(b,0x314e434f);put(b,(uint32_t)items.size());for(const auto& n:items){put(b,n.id);put(b,n.floating);put(b,n.visible);put(b,n.color);put(b,(uint32_t)n.rect.left);put(b,(uint32_t)n.rect.top);put(b,(uint32_t)n.rect.right);put(b,(uint32_t)n.rect.bottom);putText(b,n.title);putBytes(b,encode({n.content}));}return b;}
static bool decodeNotes(const Bytes& b,vector<Note>& out){Reader r{b};if(r.num()!=0x314e434f)return false;size_t count=r.num();if(!r.ok||count>200)return false;vector<Note> temp;for(size_t i=0;i<count;i++){Note n;n.id=r.num();n.floating=r.num()!=0;n.visible=r.num()!=0;n.color=r.num();n.rect.left=(LONG)r.num();n.rect.top=(LONG)r.num();n.rect.right=(LONG)r.num();n.rect.bottom=(LONG)r.num();n.title=r.text();auto d=r.data(cap);vector<Clip> v;if(!r.ok||!n.id||n.color>5||any_of(temp.begin(),temp.end(),[&](const Note& old){return old.id==n.id;})||!decode(d,v)||v.size()!=1)return false;n.content=move(v[0]);temp.push_back(move(n));}if(!r.ok||r.i!=b.size())return false;out.swap(temp);return true;}
static bool saveNotes(){if(!notesReadable)return false;bool ok=writeEncrypted(notesPath(),encodeNotes(notes));if(!ok&&status)SetWindowTextW(status,tr(L"Could not save notes"));return ok;}
static void loadNotes(){auto p=notesPath();if(p.empty())return;HANDLE h=CreateFileW(p.c_str(),GENERIC_READ,FILE_SHARE_READ,nullptr,OPEN_EXISTING,FILE_ATTRIBUTE_NORMAL,nullptr);if(h==INVALID_HANDLE_VALUE){if(GetLastError()!=ERROR_FILE_NOT_FOUND)notesReadable=false;return;}DWORD n=GetFileSize(h,nullptr);if(!n||n>cap+1024*1024){CloseHandle(h);notesReadable=false;return;}Bytes b(n),d;DWORD actual=0;BOOL ok=ReadFile(h,b.data(),n,&actual,nullptr);CloseHandle(h);notesReadable=ok&&actual==n&&crypt(b,d,false)&&decodeNotes(d,notes);for(const auto& note:notes)noteCounter=max(noteCounter,note.id);}
static void load(){
 wchar_t p[MAX_PATH];if(FAILED(SHGetFolderPathW(nullptr,CSIDL_LOCAL_APPDATA|CSIDL_FLAG_CREATE,nullptr,SHGFP_TYPE_CURRENT,p))){historyReadable=false;return;}
 wstring dir=wstring(p)+L"\\OpenClipboardPro";
 wchar_t ci[16]{},testDir[32768]{};DWORD nci=GetEnvironmentVariableW(L"GITHUB_ACTIONS",ci,16);
 if(nci==4&&wcscmp(ci,L"true")==0){DWORD nd=GetEnvironmentVariableW(L"OCP_CI_DATA_DIR",testDir,32768);if(nd>0&&nd<32768)dir=testDir;}
 if(!CreateDirectoryW(dir.c_str(),nullptr)&&GetLastError()!=ERROR_ALREADY_EXISTS){historyReadable=false;return;}
 path=dir+L"\\history.dat";
 HANDLE h=CreateFileW(path.c_str(),GENERIC_READ,FILE_SHARE_READ,nullptr,OPEN_EXISTING,FILE_ATTRIBUTE_NORMAL,nullptr);
 if(h==INVALID_HANDLE_VALUE){if(GetLastError()!=ERROR_FILE_NOT_FOUND)historyReadable=false;return;}
 DWORD n=GetFileSize(h,nullptr);if(!n||n>cap+1024*1024){CloseHandle(h);historyReadable=false;return;}
 Bytes b(n),d;DWORD actual=0;BOOL ok=ReadFile(h,b.data(),n,&actual,nullptr);CloseHandle(h);
 historyReadable=ok&&actual==n&&crypt(b,d,false)&&decode(d,history);
 if(historyReadable){for(const auto& c:history)pinCounter=max(pinCounter,c.pin);}
}
static bool equal(const Clip& a,const Clip& b){if(a.parts.size()!=b.parts.size())return false;for(size_t i=0;i<a.parts.size();i++)if(a.parts[i].name!=b.parts[i].name||a.parts[i].data!=b.parts[i].data)return false;return true;}
static wstring input(HWND h){int n=GetWindowTextLengthW(h);wstring s(n+1,0);GetWindowTextW(h,&s[0],n+1);s.resize(n);return s;}
static int selected(){LRESULT i=SendMessageW(listbox,LB_GETCURSEL,0,0);return i!=LB_ERR&&(size_t)i<filtered.size()?(int)filtered[i]:-1;}
static void details(){int i=selected();if(i<0){SetWindowTextW(preview,L"");return;}auto& c=history[i];wstring s=label(c);if(s.size()>20000)s.resize(20000);s+=L"\r\n\r\nSource: "+c.source+L"\r\nFormats: ";for(auto& p:c.parts)s+=p.name+L"  ";SetWindowTextW(preview,s.c_str());}
static void refresh(){if(!listbox)return;refreshQueue();hoverRow=-1;wstring q=lower(input(searchBox));SendMessageW(listbox,WM_SETREDRAW,FALSE,0);SendMessageW(listbox,LB_RESETCONTENT,0,0);filtered.clear();vector<size_t> order;for(size_t i=0;i<history.size();i++)order.push_back(i);stable_sort(order.begin(),order.end(),[](size_t a,size_t b){return history[a].pin>history[b].pin;});for(size_t i:order){auto& c=history[i];if(favorites&&!c.fav)continue;wstring s=label(c);if(!q.empty()&&lower(s+L" "+c.source).find(q)==wstring::npos)continue;for(auto& x:s)if(x==L'\r'||x==L'\n'||x==L'\t')x=L' ';if(s.size()>180)s.resize(180);if(c.fav)s=L"\u2605 "+s;filtered.push_back(i);SendMessageW(listbox,LB_ADDSTRING,0,(LPARAM)s.c_str());}if(!filtered.empty())SendMessageW(listbox,LB_SETCURSEL,0,0);SendMessageW(listbox,WM_SETREDRAW,TRUE,0);InvalidateRect(listbox,nullptr,TRUE);wstring t=to_wstring(history.size())+L" clips | "+tr(paused?L"Paused":L"Recording")+L" | "+(shortcuts.empty()?wstring(L"Ctrl+Alt+V"):shortcutLabel(shortcuts[0]))+L" | Queue: "+to_wstring(serialQueue.size());if(!historyReadable)t=vietnamese?L"Không đọc được lịch sử; giữ nguyên file gốc":L"History unreadable; original file preserved";SetWindowTextW(status,t.c_str());details();}
static wstring source(){HWND h=GetClipboardOwner();DWORD pid=0;GetWindowThreadProcessId(h,&pid);HANDLE p=OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION,FALSE,pid);if(!p)return L"Unknown";wchar_t s[2048];DWORD n=2048;BOOL ok=QueryFullProcessImageNameW(p,0,s,&n);CloseHandle(p);if(!ok)return L"Unknown";wstring t(s,n);size_t k=t.find_last_of(L"\\/");return k==wstring::npos?t:t.substr(k+1);}
static bool sensitive(){if(IsClipboardFormatAvailable(RegisterClipboardFormatW(L"ExcludeClipboardContentFromMonitorProcessing")))return true;HANDLE h=GetClipboardData(RegisterClipboardFormatW(L"CanIncludeInClipboardHistory"));if(h&&GlobalSize(h)>=sizeof(DWORD)){auto p=(DWORD*)GlobalLock(h);if(p){bool no=*p==0;GlobalUnlock(h);if(no)return true;}}return false;}
static void capture(){if(!historyReadable)return;DWORD seq=GetClipboardSequenceNumber();if(seq==sequence||paused||!OpenClipboard(window))return;sequence=seq;Clip c;c.source=source();wstring s=lower(c.source);if(sensitive()||s.find(L"keepass")!=wstring::npos||s.find(L"1password")!=wstring::npos||s.find(L"bitwarden")!=wstring::npos){CloseClipboard();return;}size_t total=0;for(auto& name:formats){HANDLE h=GetClipboardData(format(name));if(!h)continue;SIZE_T n=GlobalSize(h);if(!n||n>partCap||total+n>partCap*2)continue;auto p=(BYTE*)GlobalLock(h);if(!p)continue;c.parts.push_back({name,Bytes(p,p+n)});GlobalUnlock(h);total+=n;}CloseClipboard();if(c.parts.empty())return;auto it=find_if(history.begin(),history.end(),[&](const Clip& x){return equal(x,c);});if(it!=history.end()){c.fav=it->fav;c.pin=it->pin;history.erase(it);}history.insert(history.begin(),move(c));while(history.size()>10000||encode(history).size()>cap){auto x=find_if(history.rbegin(),history.rend(),[](const Clip& a){return !a.fav&&!a.pin;});if(x==history.rend())break;history.erase(next(x).base());}bool ok=save();refresh();if(!ok)SetWindowTextW(status,tr(L"Could not save history"));}
static bool openClipboardForCopy(){
 for(int attempt=0;attempt<20;attempt++){if(OpenClipboard(window))return true;Sleep(10);}return false;
}
static bool copyPayload(const Clip& clip,bool respectPlain=true){
 bool usePlain=plain&&respectPlain;
 if(usePlain&&none_of(clip.parts.begin(),clip.parts.end(),[](const Part& p){return p.name==L"text";}))return false;
 // Prepare all memory before opening and replacing the clipboard.
 vector<pair<UINT,HGLOBAL>> ready;
 for(const auto& p:clip.parts){
  if(usePlain&&p.name!=L"text")continue;
  UINT f=format(p.name);HGLOBAL h=f?GlobalAlloc(GMEM_MOVEABLE,p.data.size()):nullptr;
  if(h){void* b=GlobalLock(h);if(b){memcpy(b,p.data.data(),p.data.size());GlobalUnlock(h);ready.push_back({f,h});continue;}GlobalFree(h);}
  for(auto& x:ready)GlobalFree(x.second);return false;
 }
 if(ready.empty())return false;
 if(!openClipboardForCopy()){for(auto& x:ready)GlobalFree(x.second);return false;}
 if(!EmptyClipboard()){CloseClipboard();for(auto& x:ready)GlobalFree(x.second);return false;}
 bool ok=true;
 for(auto& x:ready){if(!SetClipboardData(x.first,x.second)){GlobalFree(x.second);ok=false;}}
 CloseClipboard();sequence=GetClipboardSequenceNumber();return ok;
}
static bool copyClip(int i){return i>=0&&(size_t)i<history.size()&&copyPayload(history[i]);}
static bool externalWindow(HWND h){DWORD pid=0;if(!h||!IsWindow(h)||!IsWindowVisible(h))return false;GetWindowThreadProcessId(h,&pid);return pid!=0&&pid!=GetCurrentProcessId();}
static DWORD pasteSequence=0;
static bool pastePayload(const Clip& c){if(!copyPayload(c))return false;if(!externalWindow(previous)){SetWindowTextW(status,tr(L"Copied. Press Ctrl+V in the target app."));return true;}target=previous;pasteSequence=GetClipboardSequenceNumber();ShowWindow(window,SW_HIDE);SetForegroundWindow(target);SetTimer(window,2,200,nullptr);return true;}
static void paste(int i){if(i>=0&&(size_t)i<history.size())pastePayload(history[i]);}
static void pasteNext(){if(serialQueue.empty())return;Clip c=serialQueue.front();if(pastePayload(c)){serialQueue.erase(serialQueue.begin());refresh();}}
static void pasteKeys(){KillTimer(window,2);if(!externalWindow(target)||GetForegroundWindow()!=target||GetClipboardSequenceNumber()!=pasteSequence){SetWindowTextW(status,tr(L"Copied. Press Ctrl+V in the target app."));return;}INPUT k[4]{};for(auto& x:k)x.type=INPUT_KEYBOARD;k[0].ki.wVk=VK_CONTROL;k[1].ki.wVk='V';k[2].ki.wVk='V';k[2].ki.dwFlags=KEYEVENTF_KEYUP;k[3].ki.wVk=VK_CONTROL;k[3].ki.dwFlags=KEYEVENTF_KEYUP;SendInput(4,k,sizeof(INPUT));}
static void show(){HWND h=GetForegroundWindow();if(externalWindow(h))previous=h;ShowWindow(window,SW_RESTORE);SetForegroundWindow(window);SetFocus(searchBox);refresh();}
enum{SEARCH=100,LIST,PREVIEW,COPY,PASTE,FAV,DEL,FAVS,PAUSE,PLAIN,CLEAR,PIN,EDIT_CONTENT,FLOAT_NOTE,SHORTCUT_SETTINGS,QUEUE_ADD,QUEUE_NEXT,QUEUE_CLEAR,NOTES_MENU,QUEUE_VIEW,BACKUP_EXPORT,BACKUP_IMPORT,LANG_VI=400,LANG_EN,THEME_LIGHT,THEME_DARK,THEME_AMOLED,QUIT=500};
static bool canEdit(const Clip& c){return any_of(c.parts.begin(),c.parts.end(),[](const Part& p){return p.name==L"text";})&&none_of(c.parts.begin(),c.parts.end(),[](const Part& p){return p.name==L"files"||p.name==L"dib"||p.name==L"dibv5"||p.name==L"PNG";});}
static Part textPart(const wstring& t){Part p;p.name=L"text";for(auto c:t){p.data.push_back((BYTE)c);p.data.push_back((BYTE)(c>>8));}p.data.push_back(0);p.data.push_back(0);return p;}
static bool editClip(const Clip& original,const wstring& value){if(!historyReadable||value.empty()||value.size()>(partCap-2)/2)return false;auto it=find_if(history.begin(),history.end(),[&](const Clip& x){return equal(x,original);});if(it==history.end()||!canEdit(*it))return false;for(const auto& p:it->parts)if(p.name==L"text"&&asText(p.data)==value)return true;Clip replacement=*it;replacement.parts={textPart(value)};for(auto i=history.begin();i!=history.end();++i)if(i!=it&&equal(*i,replacement))return false;Clip before=*it;*it=move(replacement);if(!save()){*it=move(before);return false;}refresh();return true;}
static void togglePin(int i){if(!historyReadable||i<0||(size_t)i>=history.size())return;uint32_t prev=history[i].pin;history[i].pin=prev?0:++pinCounter;if(!save()){history[i].pin=prev;SetWindowTextW(status,tr(L"Could not save history"));return;}refresh();}
static wstring clipText(const Clip& c){for(const auto& p:c.parts)if(p.name==L"text")return asText(p.data);for(const auto& p:c.parts)if(p.name==L"files"&&p.data.size()>=sizeof(DROPFILES)){DROPFILES f{};memcpy(&f,p.data.data(),sizeof(f));if(f.pFiles>=p.data.size())continue;wstring out;if(f.fWide){size_t pos=f.pFiles;while(pos+1<p.data.size()){wstring part;while(pos+1<p.data.size()){wchar_t x=(wchar_t)(p.data[pos]|(p.data[pos+1]<<8));pos+=2;if(!x)break;part+=x;}if(part.empty())break;if(!out.empty())out+=L"\r\n";out+=part;}}else{size_t pos=f.pFiles;while(pos<p.data.size()&&p.data[pos]){size_t end=pos;while(end<p.data.size()&&p.data[end])end++;int len=MultiByteToWideChar(CP_ACP,0,(const char*)p.data.data()+pos,(int)(end-pos),nullptr,0);if(len>0){wstring part(len,0);MultiByteToWideChar(CP_ACP,0,(const char*)p.data.data()+pos,(int)(end-pos),&part[0],len);if(!out.empty())out+=L"\r\n";out+=part;}pos=end+1;}}return out;}return L"";}
static const Part* imagePart(const Clip& c){for(const auto& name:{L"PNG",L"dibv5",L"dib"})for(const auto& p:c.parts)if(p.name==name&&p.data.size()<=10*1024*1024)return &p;return nullptr;}
static bool drawImage(HDC dc,RECT rect,const Part& p){
 Bytes bmp;const Bytes* bytes=&p.data;
 if(p.name!=L"PNG"){
  if(p.data.size()<sizeof(BITMAPINFOHEADER))return false;BITMAPINFOHEADER h{};memcpy(&h,p.data.data(),sizeof(h));
  if(h.biSize<sizeof(h)||h.biSize>p.data.size()||h.biWidth<=0||h.biHeight==0||h.biPlanes!=1)return false;
  size_t colors=h.biClrUsed?h.biClrUsed:(h.biBitCount<=8?(1u<<h.biBitCount):0u);
  size_t off=h.biSize+colors*4+(h.biSize==40&&h.biCompression==BI_BITFIELDS?12:0);
  if(off>=p.data.size())return false;BITMAPFILEHEADER f{};f.bfType=0x4d42;f.bfSize=(DWORD)(sizeof(f)+p.data.size());f.bfOffBits=(DWORD)(sizeof(f)+off);
  bmp.resize(sizeof(f));memcpy(bmp.data(),&f,sizeof(f));bmp.insert(bmp.end(),p.data.begin(),p.data.end());bytes=&bmp;
 }
 HGLOBAL h=GlobalAlloc(GMEM_MOVEABLE,bytes->size());if(!h)return false;void* q=GlobalLock(h);if(!q){GlobalFree(h);return false;}memcpy(q,bytes->data(),bytes->size());GlobalUnlock(h);
 IStream* stream=nullptr;if(FAILED(CreateStreamOnHGlobal(h,TRUE,&stream))){GlobalFree(h);return false;}
 bool ok=false;{Gdiplus::Bitmap img(stream);UINT iw=img.GetWidth(),ih=img.GetHeight();int w=rect.right-rect.left,height=rect.bottom-rect.top;if(img.GetLastStatus()==Gdiplus::Ok&&iw&&ih&&w>0&&height>0){double scale=min((double)w/iw,(double)height/ih);int dw=max(1,(int)(iw*scale)),dh=max(1,(int)(ih*scale));Gdiplus::Graphics g(dc);g.SetInterpolationMode(Gdiplus::InterpolationModeHighQualityBicubic);ok=g.DrawImage(&img,rect.left+(w-dw)/2,rect.top+(height-dh)/2,dw,dh)==Gdiplus::Ok;}}stream->Release();return ok;
}
static COLORREF noteColor(uint32_t c){const COLORREF colors[]={RGB(255,240,179),RGB(196,239,214),RGB(199,224,255),RGB(255,206,221),RGB(225,206,252),RGB(247,247,247)};return colors[min(c,5u)];}
struct Editor { Clip original; HWND field=nullptr,title=nullptr,image=nullptr; HBRUSH paper=nullptr;uint32_t id=0; bool floating=false,done=false,ready=false; };
static const wchar_t* editorClass=L"OpenClipboardProEditor";
static void syncEditor(HWND h,Editor* e,bool persist=true){if(!e||!e->floating||!e->ready)return;auto n=noteById(e->id);if(!n)return;wstring value=input(e->field);if(value.size()>(partCap-2)/2)return;n->title=input(e->title);n->content.parts.erase(remove_if(n->content.parts.begin(),n->content.parts.end(),[](const Part& p){return p.name==L"text";}),n->content.parts.end());n->content.parts.insert(n->content.parts.begin(),textPart(value));GetWindowRect(h,&n->rect);if(persist)saveNotes();}
static LRESULT CALLBACK noteImageProc(HWND h,UINT m,WPARAM w,LPARAM l,UINT_PTR,DWORD_PTR data){if(m==WM_PAINT){auto e=(Editor*)data;PAINTSTRUCT ps;HDC dc=BeginPaint(h,&ps);RECT r;GetClientRect(h,&r);FillRect(dc,&r,e->paper?e->paper:GetSysColorBrush(COLOR_WINDOW));auto n=noteById(e->id);if(n){const Part* p=imagePart(n->content);if(p)drawImage(dc,r,*p);}EndPaint(h,&ps);return 0;}if(m==WM_NCDESTROY)RemoveWindowSubclass(h,noteImageProc,1);return DefSubclassProc(h,m,w,l);}
static LRESULT CALLBACK editProc(HWND h,UINT m,WPARAM w,LPARAM l){
 auto e=(Editor*)GetWindowLongPtrW(h,GWLP_USERDATA);
 switch(m){
 case WM_NCCREATE:{auto cs=(CREATESTRUCTW*)l;SetWindowLongPtrW(h,GWLP_USERDATA,(LONG_PTR)cs->lpCreateParams);return TRUE;}
 case WM_CREATE:{
 auto n=e->floating?noteById(e->id):nullptr;if(e->floating&&!n)return -1;
 wstring value=n?clipText(n->content):clipText(e->original);
 if(n){e->paper=CreateSolidBrush(noteColor(n->color));e->title=CreateWindowExW(0,L"EDIT",n->title.c_str(),WS_CHILD|WS_VISIBLE|ES_AUTOHSCROLL,8,8,240,24,h,(HMENU)4,GetModuleHandleW(nullptr),nullptr);SendMessageW(e->title,EM_SETCUEBANNER,TRUE,(LPARAM)tr(L"Note title"));SendMessageW(e->title,EM_LIMITTEXT,1000,0);if(imagePart(n->content)){e->image=CreateWindowW(L"STATIC",L"",WS_CHILD|WS_VISIBLE,8,36,240,100,h,nullptr,GetModuleHandleW(nullptr),nullptr);SetWindowSubclass(e->image,noteImageProc,1,(DWORD_PTR)e);}}
 e->field=CreateWindowExW(WS_EX_CLIENTEDGE,L"EDIT",value.c_str(),WS_CHILD|WS_VISIBLE|ES_MULTILINE|ES_AUTOVSCROLL|ES_WANTRETURN|WS_VSCROLL,8,8,280,160,h,(HMENU)1,GetModuleHandleW(nullptr),nullptr);
 SendMessageW(e->field,EM_SETLIMITTEXT,(partCap-2)/2,0);SendMessageW(e->field,WM_SETFONT,(WPARAM)GetStockObject(DEFAULT_GUI_FONT),TRUE);if(e->title)SendMessageW(e->title,WM_SETFONT,(WPARAM)GetStockObject(DEFAULT_GUI_FONT),TRUE);
 CreateWindowW(L"BUTTON",tr(e->floating?L"Copy":L"Save"),WS_CHILD|WS_VISIBLE|BS_PUSHBUTTON,8,180,90,28,h,(HMENU)2,GetModuleHandleW(nullptr),nullptr);
 CreateWindowW(L"BUTTON",tr(e->floating?L"Always on top":L"Cancel"),WS_CHILD|WS_VISIBLE|(e->floating?BS_AUTOCHECKBOX:BS_PUSHBUTTON),106,180,120,28,h,(HMENU)3,GetModuleHandleW(nullptr),nullptr);
 if(n){CheckDlgButton(h,3,n->floating?BST_CHECKED:BST_UNCHECKED);CreateWindowW(L"BUTTON",L"●",WS_CHILD|WS_VISIBLE|BS_PUSHBUTTON,232,180,34,28,h,(HMENU)5,GetModuleHandleW(nullptr),nullptr);CreateWindowW(L"BUTTON",L"×",WS_CHILD|WS_VISIBLE|BS_PUSHBUTTON,270,180,34,28,h,(HMENU)6,GetModuleHandleW(nullptr),nullptr);}
 e->ready=true;return 0;}
 case WM_GETMINMAXINFO:((MINMAXINFO*)l)->ptMinTrackSize={335,220};return 0;
 case WM_SIZE:if(e&&e->field){int x=LOWORD(l),y=HIWORD(l),top=8;if(e->title){MoveWindow(e->title,8,8,max(80,x-16),25,TRUE);top=39;}if(e->image){int imageH=max(40,min(140,(y-100)/2));MoveWindow(e->image,8,top,max(80,x-16),imageH,TRUE);top+=imageH+5;}MoveWindow(e->field,8,top,max(80,x-16),max(30,y-top-48),TRUE);MoveWindow(GetDlgItem(h,2),8,max(8,y-36),90,28,TRUE);MoveWindow(GetDlgItem(h,3),106,max(8,y-36),120,28,TRUE);if(e->floating){MoveWindow(GetDlgItem(h,5),232,max(8,y-36),34,28,TRUE);MoveWindow(GetDlgItem(h,6),270,max(8,y-36),34,28,TRUE);}}return 0;
 case WM_ERASEBKGND:if(e&&e->paper){RECT r;GetClientRect(h,&r);FillRect((HDC)w,&r,e->paper);return 1;}break;
 case WM_CTLCOLOREDIT:case WM_CTLCOLORSTATIC:if(e&&e->paper){auto n=noteById(e->id);SetTextColor((HDC)w,RGB(25,25,25));SetBkColor((HDC)w,noteColor(n?n->color:0));return (LRESULT)e->paper;}break;
 case WM_EXITSIZEMOVE:syncEditor(h,e);return 0;
 case WM_TIMER:if(w==1){KillTimer(h,1);syncEditor(h,e);}return 0;
 case WM_COMMAND:if(!e)break;
 if(e->floating&&e->ready&&(LOWORD(w)==1||LOWORD(w)==4)&&HIWORD(w)==EN_CHANGE){SetTimer(h,1,350,nullptr);return 0;}
 if(LOWORD(w)==2){wstring v=input(e->field);if(e->floating){syncEditor(h,e);auto n=noteById(e->id);if(n){Clip c=n->content;if(!v.empty())c.parts={textPart(v)};else if(auto p=imagePart(c)){Part img=*p;c.parts={move(img)};}copyPayload(c,false);}}else{if(editClip(e->original,v))DestroyWindow(h);else MessageBoxW(h,tr(L"Duplicate or missing item"),L"Open Clipboard Pro",MB_OK|MB_ICONWARNING);}return 0;}
 if(LOWORD(w)==3){if(e->floating){bool on=IsDlgButtonChecked(h,3)==BST_CHECKED;if(auto n=noteById(e->id))n->floating=on;SetWindowPos(h,on?HWND_TOPMOST:HWND_NOTOPMOST,0,0,0,0,SWP_NOMOVE|SWP_NOSIZE|SWP_NOACTIVATE);syncEditor(h,e);}else DestroyWindow(h);return 0;}
 if(e->floating&&LOWORD(w)==5){auto n=noteById(e->id);if(n){HMENU menu=CreatePopupMenu();const wchar_t* namesVI[]={L"Vàng",L"Xanh bạc hà",L"Xanh dương",L"Hồng",L"Tím",L"Trắng"};const wchar_t* namesEN[]={L"Yellow",L"Mint",L"Blue",L"Pink",L"Purple",L"White"};for(UINT i=0;i<6;i++)AppendMenuW(menu,MF_STRING|(i==n->color?MF_CHECKED:0),i+1,vietnamese?namesVI[i]:namesEN[i]);RECT r;GetWindowRect(GetDlgItem(h,5),&r);UINT id=TrackPopupMenu(menu,TPM_RETURNCMD|TPM_RIGHTBUTTON,r.left,r.bottom,0,h,nullptr);DestroyMenu(menu);if(id){n->color=id-1;auto old=e->paper;e->paper=CreateSolidBrush(noteColor(n->color));if(old)DeleteObject(old);RedrawWindow(h,nullptr,nullptr,RDW_INVALIDATE|RDW_ERASE|RDW_ALLCHILDREN);saveNotes();}}return 0;}
 if(e->floating&&LOWORD(w)==6){if(MessageBoxW(h,tr(L"Delete this note?"),tr(L"Delete note"),MB_YESNO|MB_ICONQUESTION)==IDYES){uint32_t id=e->id;notes.erase(remove_if(notes.begin(),notes.end(),[&](const Note& n){return n.id==id;}),notes.end());saveNotes();DestroyWindow(h);}return 0;}break;
 case WM_CLOSE:if(e&&e->floating){KillTimer(h,1);syncEditor(h,e,false);if(auto n=noteById(e->id))n->visible=false;saveNotes();}DestroyWindow(h);return 0;
 case WM_NCDESTROY:if(e){e->done=true;if(e->paper)DeleteObject(e->paper);if(e->floating){noteWindows.erase(e->id);delete e;}SetWindowLongPtrW(h,GWLP_USERDATA,0);}break;
 }
 return DefWindowProcW(h,m,w,l);
}
static void registerEditor(){WNDCLASSW wc{};wc.lpfnWndProc=editProc;wc.hInstance=GetModuleHandleW(nullptr);wc.lpszClassName=editorClass;wc.hCursor=LoadCursorW(nullptr,IDC_ARROW);wc.hbrBackground=(HBRUSH)(COLOR_WINDOW+1);RegisterClassW(&wc);}
static void showNote(uint32_t id,bool activate=true){auto n=noteById(id);if(!n)return;auto found=noteWindows.find(id);if(found!=noteWindows.end()){ShowWindow(found->second,SW_SHOW);if(activate)SetForegroundWindow(found->second);return;}registerEditor();Editor* e=new Editor;e->floating=true;e->id=id;
 RECT r=n->rect;bool saved=r.right-r.left>=335&&r.bottom-r.top>=220&&MonitorFromRect(&r,MONITOR_DEFAULTTONULL)!=nullptr;
 HWND h=CreateWindowExW((n->floating?WS_EX_TOPMOST:0)|WS_EX_TOOLWINDOW,editorClass,tr(L"Notes"),WS_OVERLAPPED|WS_CAPTION|WS_SYSMENU|WS_THICKFRAME,saved?r.left:CW_USEDEFAULT,saved?r.top:CW_USEDEFAULT,saved?r.right-r.left:350,saved?r.bottom-r.top:290,nullptr,nullptr,GetModuleHandleW(nullptr),e);if(!h)return;noteWindows[id]=h;n=noteById(id);if(n)n->visible=true;ShowWindow(h,activate?SW_SHOW:SW_SHOWNOACTIVATE);if(activate)SetFocus(e->field);saveNotes();}
static void createNote(const Clip* clip){if(!notesReadable||notes.size()>=200){MessageBoxW(window,tr(L"Could not save notes"),L"Open Clipboard Pro",MB_OK);return;}Note n;n.id=++noteCounter;if(clip){wstring text=clipText(*clip);if(auto p=imagePart(*clip))n.content.parts.push_back(*p);if(text.empty()&&n.content.parts.empty())text=label(*clip);n.content.parts.insert(n.content.parts.begin(),textPart(text));}else n.content.parts={textPart(L"")};notes.push_back(move(n));if(!saveNotes()){notes.pop_back();return;}showNote(notes.back().id);}
static void openEditor(int i,bool floating){if(i<0||(size_t)i>=history.size())return;if(floating){createNote(&history[i]);return;}if(!canEdit(history[i])){MessageBoxW(window,tr(L"Text only for editing"),L"Open Clipboard Pro",MB_OK);return;}registerEditor();Editor stack;stack.original=history[i];HWND h=CreateWindowExW(WS_EX_DLGMODALFRAME,editorClass,tr(L"Edit content"),WS_OVERLAPPED|WS_CAPTION|WS_SYSMENU|WS_THICKFRAME,CW_USEDEFAULT,CW_USEDEFAULT,470,370,window,nullptr,GetModuleHandleW(nullptr),&stack);if(!h)return;ShowWindow(h,SW_SHOW);SetFocus(stack.field);EnableWindow(window,FALSE);MSG msg;while(!stack.done&&GetMessageW(&msg,nullptr,0,0)>0){TranslateMessage(&msg);DispatchMessageW(&msg);}EnableWindow(window,TRUE);SetForegroundWindow(window);}
static void notesMenu(){POINT p;GetCursorPos(&p);HMENU m=CreatePopupMenu();AppendMenuW(m,MF_STRING,1,tr(L"New note"));AppendMenuW(m,MF_SEPARATOR,0,nullptr);vector<uint32_t> ids;for(const auto& n:notes){wstring title=n.title.empty()?clipText(n.content):n.title;if(title.empty())title=tr(L"Notes");for(auto& c:title)if(c==L'\r'||c==L'\n')c=L' ';if(title.size()>60)title.resize(60);ids.push_back(n.id);AppendMenuW(m,MF_STRING,(UINT)ids.size()+1,title.c_str());}UINT cmd=TrackPopupMenu(m,TPM_RETURNCMD|TPM_RIGHTBUTTON,p.x,p.y,0,window,nullptr);DestroyMenu(m);if(cmd==1)createNote(nullptr);else if(cmd>1&&cmd-2<ids.size())showNote(ids[cmd-2]);}
static void closeNotesForQuit(){quitting=true;auto snapshot=noteWindows;for(const auto& x:snapshot){auto e=(Editor*)GetWindowLongPtrW(x.second,GWLP_USERDATA);syncEditor(x.second,e,false);}saveNotes();for(const auto& x:snapshot)DestroyWindow(x.second);}
static void drawPin(HDC dc,int x,int y,COLORREF color,bool filled){
 HPEN pen=CreatePen(PS_SOLID,2,color);HGDIOBJ old=SelectObject(dc,pen);HGDIOBJ oldBrush=SelectObject(dc,GetStockObject(NULL_BRUSH));
 POINT p[]={{x-5,y-7},{x+5,y-7},{x+3,y-2},{x+6,y+2},{x-6,y+2},{x-3,y-2},{x-5,y-7}};
 HBRUSH brush=nullptr;if(filled){brush=CreateSolidBrush(color);SelectObject(dc,brush);}Polygon(dc,p,7);MoveToEx(dc,x,y+2,nullptr);LineTo(dc,x,y+9);SelectObject(dc,oldBrush);SelectObject(dc,old);DeleteObject(pen);if(brush)DeleteObject(brush);
}
static LRESULT CALLBACK listProc(HWND h,UINT m,WPARAM w,LPARAM l,UINT_PTR,DWORD_PTR){
 if(m==WM_MOUSEMOVE){TRACKMOUSEEVENT t{sizeof(t),TME_LEAVE,h,0};TrackMouseEvent(&t);LRESULT hit=SendMessageW(h,LB_ITEMFROMPOINT,0,l);int row=HIWORD(hit)?-1:LOWORD(hit);if(row!=hoverRow){hoverRow=row;InvalidateRect(h,nullptr,FALSE);}}
 if(m==WM_MOUSELEAVE){hoverRow=-1;InvalidateRect(h,nullptr,FALSE);}
 if(m==WM_LBUTTONDOWN||m==WM_LBUTTONDBLCLK){LRESULT hit=SendMessageW(h,LB_ITEMFROMPOINT,0,l);RECT r;GetClientRect(h,&r);if(!HIWORD(hit)&&LOWORD(hit)<filtered.size()&&(short)LOWORD(l)>=r.right-32){if(m==WM_LBUTTONDOWN)togglePin((int)filtered[LOWORD(hit)]);return 0;}}
 if(m==WM_LBUTTONUP){LRESULT hit=SendMessageW(h,LB_ITEMFROMPOINT,0,l);RECT r;GetClientRect(h,&r);if(!HIWORD(hit)&&LOWORD(hit)<filtered.size()&&(short)LOWORD(l)<r.right-32&&IsWindowVisible(window)){auto ret=DefSubclassProc(h,m,w,l);if(copyClip((int)filtered[LOWORD(hit)]))SetWindowTextW(status,tr(L"Copied"));return ret;}}
 if(m==WM_RBUTTONUP){LRESULT hit=SendMessageW(h,LB_ITEMFROMPOINT,0,l);if(!HIWORD(hit)&&LOWORD(hit)<filtered.size()){SendMessageW(h,LB_SETCURSEL,LOWORD(hit),0);details();int i=selected();if(i>=0){POINT p;GetCursorPos(&p);HMENU menu=CreatePopupMenu();AppendMenuW(menu,MF_STRING,COPY,tr(L"Copy"));AppendMenuW(menu,MF_STRING,PASTE,tr(L"Direct paste"));AppendMenuW(menu,MF_SEPARATOR,0,nullptr);AppendMenuW(menu,MF_STRING|(canEdit(history[i])?0:MF_GRAYED),EDIT_CONTENT,tr(L"Edit content"));AppendMenuW(menu,MF_STRING,PIN,tr(history[i].pin?L"Unpin":L"Pin to top"));AppendMenuW(menu,MF_STRING,FLOAT_NOTE,tr(L"Open floating window"));AppendMenuW(menu,MF_SEPARATOR,0,nullptr);AppendMenuW(menu,MF_STRING,FAV,tr(L"Favorite"));AppendMenuW(menu,MF_STRING,QUEUE_ADD,tr(L"Add to queue"));AppendMenuW(menu,MF_STRING,QUEUE_VIEW,tr(L"Queue"));AppendMenuW(menu,MF_STRING,QUEUE_NEXT,tr(L"Paste next"));AppendMenuW(menu,MF_STRING,QUEUE_CLEAR,tr(L"Clear queue"));AppendMenuW(menu,MF_STRING,SHORTCUT_SETTINGS,tr(L"Shortcuts"));AppendMenuW(menu,MF_STRING,NOTES_MENU,tr(L"Notes"));AppendMenuW(menu,MF_STRING,DEL,tr(L"Delete"));UINT cmd=TrackPopupMenu(menu,TPM_RETURNCMD|TPM_RIGHTBUTTON,p.x,p.y,0,window,nullptr);DestroyMenu(menu);if(cmd)SendMessageW(window,WM_COMMAND,cmd,0);}}return 0;}
 if(m==WM_NCDESTROY)RemoveWindowSubclass(h,listProc,1);
 return DefSubclassProc(h,m,w,l);
}
enum{OCP_SC_ACTION=700,OCP_SC_KEY,OCP_SC_CTRL,OCP_SC_ALT,OCP_SC_SHIFT,OCP_SC_WIN,OCP_SC_ENABLED,OCP_SC_RECORD,OCP_SC_SAVE,OCP_SC_RESET,OCP_SC_CLOSE,OCP_SC_INFO};
static vector<UINT> shortcutKeys(){vector<UINT> v;for(UINT k='A';k<='Z';k++)v.push_back(k);for(UINT k='0';k<='9';k++)v.push_back(k);for(UINT k=VK_F1;k<=VK_F24;k++)v.push_back(k);for(UINT k: {VK_SPACE,VK_RETURN,VK_TAB,VK_ESCAPE,VK_BACK,VK_DELETE,VK_INSERT,VK_HOME,VK_END,VK_PRIOR,VK_NEXT,VK_LEFT,VK_RIGHT,VK_UP,VK_DOWN,VK_OEM_MINUS,VK_OEM_PLUS,VK_OEM_COMMA,VK_OEM_PERIOD,VK_OEM_1,VK_OEM_2,VK_OEM_3,VK_OEM_4,VK_OEM_5,VK_OEM_6,VK_OEM_7})v.push_back(k);for(UINT k=VK_NUMPAD0;k<=VK_NUMPAD9;k++)v.push_back(k);return v;}
static HWND scControl(HWND h,const wchar_t* cls,const wchar_t* text,DWORD style,int id,int x,int y,int width,int height){HWND c=CreateWindowW(cls,text,WS_CHILD|WS_VISIBLE|style,x,y,width,height,h,(HMENU)(INT_PTR)id,GetModuleHandleW(nullptr),nullptr);SendMessageW(c,WM_SETFONT,(WPARAM)GetStockObject(DEFAULT_GUI_FONT),TRUE);return c;}
static int scSelection(HWND h){return (int)SendDlgItemMessageW(h,OCP_SC_ACTION,CB_GETCURSEL,0,0);}
static void scSelectKey(HWND h,UINT key){HWND combo=GetDlgItem(h,OCP_SC_KEY);int n=(int)SendMessageW(combo,CB_GETCOUNT,0,0);for(int i=0;i<n;i++)if((UINT)SendMessageW(combo,CB_GETITEMDATA,i,0)==key){SendMessageW(combo,CB_SETCURSEL,i,0);return;}int i=(int)SendMessageW(combo,CB_ADDSTRING,0,(LPARAM)keyName(key).c_str());SendMessageW(combo,CB_SETITEMDATA,i,key);SendMessageW(combo,CB_SETCURSEL,i,0);}
static void scSetFields(HWND h,const Shortcut& s){scSelectKey(h,s.key);CheckDlgButton(h,OCP_SC_CTRL,s.mods&MOD_CONTROL?BST_CHECKED:BST_UNCHECKED);CheckDlgButton(h,OCP_SC_ALT,s.mods&MOD_ALT?BST_CHECKED:BST_UNCHECKED);CheckDlgButton(h,OCP_SC_SHIFT,s.mods&MOD_SHIFT?BST_CHECKED:BST_UNCHECKED);CheckDlgButton(h,OCP_SC_WIN,s.mods&MOD_WIN?BST_CHECKED:BST_UNCHECKED);CheckDlgButton(h,OCP_SC_ENABLED,s.enabled?BST_CHECKED:BST_UNCHECKED);}
static void stopRecord(HWND h){if(!recordingShortcut)return;recordingShortcut=false;registerShortcuts();SetDlgItemTextW(h,OCP_SC_RECORD,vietnamese?L"Gõ từ bàn phím":L"Record from keyboard");}
static LRESULT CALLBACK recordProc(HWND h,UINT m,WPARAM w,LPARAM l,UINT_PTR,DWORD_PTR){
 if(recordingShortcut&&(m==WM_KEYDOWN||m==WM_SYSKEYDOWN)){UINT k=(UINT)w;if(k==VK_CONTROL||k==VK_SHIFT||k==VK_MENU||k==VK_LWIN||k==VK_RWIN)return 0;HWND p=GetParent(h);UINT mods=0;if(GetKeyState(VK_CONTROL)<0)mods|=MOD_CONTROL;if(GetKeyState(VK_MENU)<0)mods|=MOD_ALT;if(GetKeyState(VK_SHIFT)<0)mods|=MOD_SHIFT;if(GetKeyState(VK_LWIN)<0||GetKeyState(VK_RWIN)<0)mods|=MOD_WIN;if(k==VK_ESCAPE&&!mods){stopRecord(p);return 0;}int i=scSelection(p);if(i>=0&&(size_t)i<shortcuts.size()){Shortcut next{shortcuts[i].id,mods,k,true};if(validShortcut(next)){scSetFields(p,next);stopRecord(p);SetDlgItemTextW(p,OCP_SC_INFO,vietnamese?L"Nhấn Lưu để áp dụng":L"Press Save to apply");}else SetDlgItemTextW(p,OCP_SC_INFO,vietnamese?L"Cần Ctrl, Alt hoặc Win; hoặc phím F":L"Use Ctrl, Alt or Win, or a function key");}return 0;}
 if(recordingShortcut&&m==WM_GETDLGCODE)return DLGC_WANTALLKEYS;
 if(recordingShortcut&&m==WM_KILLFOCUS)stopRecord(GetParent(h));
 return DefSubclassProc(h,m,w,l);
}
static wstring scAction(const Shortcut& s){if(s.id==1)return vietnamese?L"Mở / ẩn clipboard":L"Show / hide clipboard";if(s.id==2)return tr(L"Plain text");if(s.id==3)return tr(L"Paste next");return (s.id<20?(vietnamese?L"Mục gần đây ":L"Recent "):(vietnamese?L"Yêu thích ":L"Favorite "))+to_wstring(s.id%10+1);}
static LRESULT CALLBACK shortcutProc(HWND h,UINT m,WPARAM w,LPARAM l){switch(m){
 case WM_CREATE:{
 scControl(h,L"STATIC",vietnamese?L"Chọn chức năng":L"Choose action",0,0,12,12,380,20);
 HWND a=scControl(h,L"COMBOBOX",L"",CBS_DROPDOWNLIST|WS_VSCROLL,OCP_SC_ACTION,12,34,385,280);
 for(const auto& s:shortcuts){wstring label=scAction(s);SendMessageW(a,CB_ADDSTRING,0,(LPARAM)label.c_str());}
 SendMessageW(a,CB_SETCURSEL,0,0);
 HWND k=scControl(h,L"COMBOBOX",L"",CBS_DROPDOWNLIST|WS_VSCROLL,OCP_SC_KEY,12,73,180,260);
 for(UINT code:shortcutKeys()){int j=(int)SendMessageW(k,CB_ADDSTRING,0,(LPARAM)keyName(code).c_str());SendMessageW(k,CB_SETITEMDATA,j,code);}
 scControl(h,L"BUTTON",L"Ctrl",BS_AUTOCHECKBOX,OCP_SC_CTRL,12,114,85,25);scControl(h,L"BUTTON",L"Alt",BS_AUTOCHECKBOX,OCP_SC_ALT,105,114,80,25);scControl(h,L"BUTTON",L"Shift",BS_AUTOCHECKBOX,OCP_SC_SHIFT,196,114,85,25);scControl(h,L"BUTTON",L"Win",BS_AUTOCHECKBOX,OCP_SC_WIN,286,114,85,25);
 scControl(h,L"BUTTON",vietnamese?L"Bật phím tắt":L"Enabled",BS_AUTOCHECKBOX,OCP_SC_ENABLED,12,147,160,25);
 HWND r=scControl(h,L"BUTTON",vietnamese?L"Gõ từ bàn phím":L"Record from keyboard",BS_PUSHBUTTON,OCP_SC_RECORD,205,72,192,28);SetWindowSubclass(r,recordProc,1,0);
 scControl(h,L"BUTTON",tr(L"Save"),BS_PUSHBUTTON,OCP_SC_SAVE,12,183,100,30);scControl(h,L"BUTTON",vietnamese?L"Mặc định":L"Reset",BS_PUSHBUTTON,OCP_SC_RESET,120,183,115,30);scControl(h,L"BUTTON",tr(L"Cancel"),BS_PUSHBUTTON,OCP_SC_CLOSE,250,183,145,30);
 scControl(h,L"STATIC",L"",0,OCP_SC_INFO,12,223,385,40);scSetFields(h,shortcuts.front());return 0;}
 case WM_COMMAND:{int id=LOWORD(w),i=scSelection(h);if(id==OCP_SC_ACTION&&HIWORD(w)==CBN_SELCHANGE&&i>=0){stopRecord(h);scSetFields(h,shortcuts[i]);}
 if(id==OCP_SC_RECORD){if(recordingShortcut)stopRecord(h);else{suspendShortcuts();recordingShortcut=true;SetDlgItemTextW(h,OCP_SC_RECORD,vietnamese?L"Nhấn tổ hợp…":L"Press keys…");SetFocus(GetDlgItem(h,OCP_SC_RECORD));}return 0;}
 if(id==OCP_SC_SAVE&&i>=0&&(size_t)i<shortcuts.size()){stopRecord(h);int j=(int)SendDlgItemMessageW(h,OCP_SC_KEY,CB_GETCURSEL,0,0);if(j<0)return 0;Shortcut s{shortcuts[i].id,0,(UINT)SendDlgItemMessageW(h,OCP_SC_KEY,CB_GETITEMDATA,j,0),IsDlgButtonChecked(h,OCP_SC_ENABLED)==BST_CHECKED};if(IsDlgButtonChecked(h,OCP_SC_CTRL)==BST_CHECKED)s.mods|=MOD_CONTROL;if(IsDlgButtonChecked(h,OCP_SC_ALT)==BST_CHECKED)s.mods|=MOD_ALT;if(IsDlgButtonChecked(h,OCP_SC_SHIFT)==BST_CHECKED)s.mods|=MOD_SHIFT;if(IsDlgButtonChecked(h,OCP_SC_WIN)==BST_CHECKED)s.mods|=MOD_WIN;bool ok=applyShortcut(i,s);SetDlgItemTextW(h,OCP_SC_INFO,ok?(vietnamese?L"Đã lưu":L"Saved"):(vietnamese?L"Trùng hoặc không khả dụng; giữ phím cũ":L"Conflict or unavailable; old shortcut kept"));refresh();return 0;}
 if(id==OCP_SC_RESET){stopRecord(h);suspendShortcuts();shortcuts=defaultShortcuts();registerShortcuts();saveShortcuts();if(i>=0)scSetFields(h,shortcuts[i]);refresh();return 0;}
 if(id==OCP_SC_CLOSE){DestroyWindow(h);return 0;}break;}
 case WM_CLOSE:DestroyWindow(h);return 0;
 case WM_DESTROY:stopRecord(h);shortcutWindow=nullptr;return 0;
 }return DefWindowProcW(h,m,w,l);}
static void openShortcuts(){if(shortcutWindow){SetForegroundWindow(shortcutWindow);return;}WNDCLASSW wc{};wc.lpfnWndProc=shortcutProc;wc.hInstance=GetModuleHandleW(nullptr);wc.lpszClassName=L"OCPShortcutSettings";wc.hCursor=LoadCursorW(nullptr,IDC_ARROW);wc.hbrBackground=(HBRUSH)(COLOR_BTNFACE+1);RegisterClassW(&wc);shortcutWindow=CreateWindowExW(WS_EX_TOOLWINDOW,wc.lpszClassName,tr(L"Shortcuts"),WS_OVERLAPPED|WS_CAPTION|WS_SYSMENU,CW_USEDEFAULT,CW_USEDEFAULT,430,320,window,nullptr,wc.hInstance,nullptr);if(shortcutWindow)ShowWindow(shortcutWindow,SW_SHOW);}
enum { Q_LIST=800,Q_UP,Q_DOWN,Q_REMOVE,Q_NEXT,Q_CLEAR,Q_CLOSE };
static void refreshQueue(){
 if(!queueList||!IsWindow(queueList))return;
 LRESULT selected=SendMessageW(queueList,LB_GETCURSEL,0,0);
 SendMessageW(queueList,WM_SETREDRAW,FALSE,0);SendMessageW(queueList,LB_RESETCONTENT,0,0);
 for(size_t i=0;i<serialQueue.size();i++){wstring s=label(serialQueue[i]);for(auto& c:s)if(c==L'\r'||c==L'\n'||c==L'\t')c=L' ';if(s.size()>180)s.resize(180);s=to_wstring(i+1)+L". "+s;SendMessageW(queueList,LB_ADDSTRING,0,(LPARAM)s.c_str());}
 if(!serialQueue.empty())SendMessageW(queueList,LB_SETCURSEL,min((size_t)max((LRESULT)0,selected),serialQueue.size()-1),0);
 SendMessageW(queueList,WM_SETREDRAW,TRUE,0);InvalidateRect(queueList,nullptr,TRUE);
}
static LRESULT CALLBACK queueProc(HWND h,UINT m,WPARAM w,LPARAM l){
 switch(m){
 case WM_CREATE:
 queueList=scControl(h,L"LISTBOX",L"",LBS_NOTIFY|WS_VSCROLL|LBS_NOINTEGRALHEIGHT|WS_BORDER,Q_LIST,10,10,410,215);
 scControl(h,L"BUTTON",tr(L"Move up"),BS_PUSHBUTTON,Q_UP,10,234,70,30);
 scControl(h,L"BUTTON",tr(L"Move down"),BS_PUSHBUTTON,Q_DOWN,84,234,70,30);
 scControl(h,L"BUTTON",tr(L"Remove"),BS_PUSHBUTTON,Q_REMOVE,158,234,80,30);
 scControl(h,L"BUTTON",tr(L"Paste next"),BS_PUSHBUTTON,Q_NEXT,242,234,150,30);
 scControl(h,L"BUTTON",tr(L"Clear queue"),BS_PUSHBUTTON,Q_CLEAR,10,270,180,30);
 scControl(h,L"BUTTON",tr(L"Close"),BS_PUSHBUTTON,Q_CLOSE,242,270,150,30);
 refreshQueue();return 0;
 case WM_SIZE:{int width=max(240,(int)LOWORD(l)),height=max(140,(int)HIWORD(l));MoveWindow(queueList,10,10,width-20,max(70,height-86),TRUE);int y=max(80,height-72);MoveWindow(GetDlgItem(h,Q_UP),10,y,70,30,TRUE);MoveWindow(GetDlgItem(h,Q_DOWN),84,y,70,30,TRUE);MoveWindow(GetDlgItem(h,Q_REMOVE),158,y,80,30,TRUE);MoveWindow(GetDlgItem(h,Q_NEXT),242,y,max(70,width-252),30,TRUE);MoveWindow(GetDlgItem(h,Q_CLEAR),10,y+34,180,28,TRUE);MoveWindow(GetDlgItem(h,Q_CLOSE),242,y+34,max(70,width-252),28,TRUE);return 0;}
 case WM_GETMINMAXINFO:((MINMAXINFO*)l)->ptMinTrackSize={400,260};return 0;
 case WM_COMMAND:{int id=LOWORD(w);LRESULT i=SendMessageW(queueList,LB_GETCURSEL,0,0);
 if(id==Q_CLOSE){DestroyWindow(h);return 0;}
 if(id==Q_NEXT){pasteNext();return 0;}
 if(id==Q_CLEAR){serialQueue.clear();refresh();return 0;}
 if(i>=0&&(size_t)i<serialQueue.size()){
 if(id==Q_UP&&i>0){swap(serialQueue[i],serialQueue[i-1]);--i;}
 else if(id==Q_DOWN&&(size_t)i+1<serialQueue.size()){swap(serialQueue[i],serialQueue[i+1]);++i;}
 else if(id==Q_REMOVE){serialQueue.erase(serialQueue.begin()+i);}
 else return 0;
 refresh();if(!serialQueue.empty())SendMessageW(queueList,LB_SETCURSEL,min((size_t)i,serialQueue.size()-1),0);}
 return 0;}
 case WM_CLOSE:DestroyWindow(h);return 0;
 case WM_DESTROY:queueList=nullptr;queueWindow=nullptr;return 0;
 }return DefWindowProcW(h,m,w,l);
}
static void openQueue(){if(queueWindow){ShowWindow(queueWindow,SW_RESTORE);SetForegroundWindow(queueWindow);return;}WNDCLASSW wc{};wc.lpfnWndProc=queueProc;wc.hInstance=GetModuleHandleW(nullptr);wc.lpszClassName=L"OCPQueueWindow";wc.hCursor=LoadCursorW(nullptr,IDC_ARROW);wc.hbrBackground=(HBRUSH)(COLOR_BTNFACE+1);RegisterClassW(&wc);queueWindow=CreateWindowExW(WS_EX_TOOLWINDOW,wc.lpszClassName,tr(L"Queue"),WS_OVERLAPPED|WS_CAPTION|WS_SYSMENU|WS_THICKFRAME,CW_USEDEFAULT,CW_USEDEFAULT,455,355,window,nullptr,wc.hInstance,nullptr);if(queueWindow)ShowWindow(queueWindow,SW_SHOW);}
static bool readEncryptedBackup(const wstring& p,vector<Clip>& clips){HANDLE h=CreateFileW(p.c_str(),GENERIC_READ,FILE_SHARE_READ,nullptr,OPEN_EXISTING,FILE_ATTRIBUTE_NORMAL,nullptr);if(h==INVALID_HANDLE_VALUE)return false;DWORD size=GetFileSize(h,nullptr);if(!size||size>cap+1024*1024){CloseHandle(h);return false;}Bytes cipher(size),data;DWORD got=0;bool ok=ReadFile(h,cipher.data(),size,&got,nullptr)&&got==size;CloseHandle(h);return ok&&crypt(cipher,data,false)&&decode(data,clips);}
static void backupDialog(bool exporting){
 if(!historyReadable){MessageBoxW(window,vietnamese?L"Không đọc được lịch sử; giữ nguyên file gốc":L"History unreadable; original file preserved",L"Open Clipboard Pro",MB_OK|MB_ICONWARNING);return;}
 wchar_t file[32768]{};if(exporting)lstrcpyW(file,L"OpenClipboardPro-backup.ocp");
 OPENFILENAMEW of{};of.lStructSize=sizeof(of);of.hwndOwner=window;of.lpstrFile=file;of.nMaxFile=32768;of.lpstrFilter=L"Open Clipboard Pro backup (*.ocp)\0*.ocp\0All files\0*.*\0\0";of.lpstrDefExt=L"ocp";of.Flags=OFN_EXPLORER|OFN_NOCHANGEDIR|OFN_PATHMUSTEXIST|(exporting?OFN_OVERWRITEPROMPT:OFN_FILEMUSTEXIST);
 if(!(exporting?GetSaveFileNameW(&of):GetOpenFileNameW(&of)))return;
 if(CompareStringOrdinal(file,-1,path.c_str(),-1,TRUE)==CSTR_EQUAL||CompareStringOrdinal(file,-1,notesPath().c_str(),-1,TRUE)==CSTR_EQUAL){MessageBoxW(window,L"Choose a separate backup file.",L"Open Clipboard Pro",MB_OK|MB_ICONWARNING);return;}
 bool ok=false;
 if(exporting){ok=writeEncrypted(file,encode(history));}
 else{
 vector<Clip> incoming;if(readEncryptedBackup(file,incoming)){
 auto merged=history;uint32_t nextPin=pinCounter;
 for(auto& c:incoming){
 auto found=find_if(merged.begin(),merged.end(),[&](const Clip& existing){return equal(existing,c);});
 if(found!=merged.end()){found->fav=found->fav||c.fav;if(c.pin&&!found->pin)found->pin=++nextPin;}
 else {if(c.pin)c.pin=++nextPin;merged.push_back(move(c));}
 }
 if(merged.size()<=10000&&encode(merged).size()<=cap&&writeEncrypted(path,encode(merged))){history.swap(merged);pinCounter=nextPin;ok=true;refresh();}
 }}
 MessageBoxW(window,ok?(vietnamese?L"Hoàn thành":L"Completed"):(vietnamese?L"Thất bại. Kiểm tra dung lượng và tài khoản Windows.":L"Failed. Check storage limits and Windows account."),L"Open Clipboard Pro",MB_OK|(ok?MB_ICONINFORMATION:MB_ICONWARNING));
}
static HWND ctrl(const wchar_t* k,const wchar_t* t,DWORD style,int id){HWND h=CreateWindowExW((wcscmp(k,L"EDIT")==0||wcscmp(k,L"LISTBOX")==0)?WS_EX_CLIENTEDGE:0,k,t,WS_CHILD|WS_VISIBLE|style,0,0,100,25,window,(HMENU)(INT_PTR)id,GetModuleHandleW(nullptr),nullptr);SendMessageW(h,WM_SETFONT,(WPARAM)GetStockObject(DEFAULT_GUI_FONT),TRUE);return h;}
static void layout(int w,int h){int width=max(240,w-24),split=max(145,(h-155)*3/5);MoveWindow(searchBox,12,12,width,28,TRUE);int ids[]={COPY,PASTE,FAV,DEL,FAVS,PAUSE,PLAIN,CLEAR};for(int i=0;i<8;i++)MoveWindow(GetDlgItem(window,ids[i]),12+(i%4)*(width/4),48+(i/4)*32,width/4-4,28,TRUE);MoveWindow(listbox,12,116,width,split,TRUE);MoveWindow(preview,12,122+split,width,max(55,h-155-split),TRUE);MoveWindow(status,12,h-28,width,20,TRUE);}
static void applyPrefs(){
 if(baseBrush)DeleteObject(baseBrush);if(panelBrush)DeleteObject(panelBrush);
 baseBrush=CreateSolidBrush(baseColor());panelBrush=CreateSolidBrush(panelColor());
 int ids[]={COPY,PASTE,FAV,DEL,FAVS,PAUSE,PLAIN,CLEAR};
 const wchar_t* names[]={L"Copy",L"Direct paste",L"Favorite",L"Delete",L"Favorites",L"Pause",L"Plain text",L"Clear history"};
 for(int i=0;i<8;i++)SetWindowTextW(GetDlgItem(window,ids[i]),tr(names[i]));
 SendMessageW(searchBox,EM_SETCUEBANNER,TRUE,(LPARAM)tr(L"Search clipboard..."));
 refresh();RedrawWindow(window,nullptr,nullptr,RDW_INVALIDATE|RDW_ERASE|RDW_ALLCHILDREN);
}
static NOTIFYICONDATAW tray{};
static LRESULT CALLBACK proc(HWND h,UINT m,WPARAM w,LPARAM l){switch(m){
case WM_CREATE:window=h;readPrefs();searchBox=ctrl(L"EDIT",L"",ES_AUTOHSCROLL,SEARCH);SendMessageW(searchBox,EM_SETCUEBANNER,TRUE,(LPARAM)L"Search clipboard...");
ctrl(L"BUTTON",L"Copy",BS_PUSHBUTTON,COPY);ctrl(L"BUTTON",L"Direct paste",BS_PUSHBUTTON,PASTE);ctrl(L"BUTTON",L"Favorite",BS_PUSHBUTTON,FAV);ctrl(L"BUTTON",L"Delete",BS_PUSHBUTTON,DEL);ctrl(L"BUTTON",L"Favorites",BS_AUTOCHECKBOX,FAVS);ctrl(L"BUTTON",L"Pause",BS_AUTOCHECKBOX,PAUSE);ctrl(L"BUTTON",L"Plain text",BS_AUTOCHECKBOX,PLAIN);ctrl(L"BUTTON",L"Clear history",BS_PUSHBUTTON,CLEAR);listbox=ctrl(L"LISTBOX",L"",LBS_NOTIFY|LBS_OWNERDRAWFIXED|LBS_HASSTRINGS|WS_VSCROLL|LBS_NOINTEGRALHEIGHT,LIST);SetWindowSubclass(listbox,listProc,1,0);SendMessageW(listbox,LB_SETITEMHEIGHT,0,34);preview=ctrl(L"EDIT",L"",ES_MULTILINE|ES_READONLY|ES_AUTOVSCROLL|WS_VSCROLL,PREVIEW);status=ctrl(L"STATIC",L"",0,0);load();loadNotes();applyPrefs();tray.cbSize=sizeof(tray);tray.hWnd=h;tray.uID=1;tray.uFlags=NIF_MESSAGE|NIF_ICON|NIF_TIP;tray.uCallbackMessage=WM_APP+1;tray.hIcon=LoadIconW(nullptr,IDI_APPLICATION);lstrcpynW(tray.szTip,L"Open Clipboard Pro",ARRAYSIZE(tray.szTip));Shell_NotifyIconW(NIM_ADD,&tray);sequence=GetClipboardSequenceNumber();AddClipboardFormatListener(h);SetTimer(h,1,350,nullptr);loadShortcuts();registerShortcuts();refresh();return 0;
case WM_DRAWITEM:{auto d=(DRAWITEMSTRUCT*)l;if(d->CtlID!=LIST)return FALSE;RECT r=d->rcItem;bool chosen=(d->itemState&ODS_SELECTED)!=0;HBRUSH b=CreateSolidBrush(chosen?(theme==0?RGB(229,218,250):RGB(45,34,61)):panelColor());FillRect(d->hDC,&r,b);DeleteObject(b);if(d->itemID==(UINT)-1||d->itemID>=filtered.size())return TRUE;auto& c=history[filtered[d->itemID]];wstring t=label(c);for(auto& ch:t)if(ch==L'\r'||ch==L'\n'||ch==L'\t')ch=L' ';if(c.fav)t=L"★ "+t;SetBkMode(d->hDC,TRANSPARENT);SetTextColor(d->hDC,inkColor());RECT text=r;text.left+=8;text.right-=34;DrawTextW(d->hDC,t.c_str(),-1,&text,DT_SINGLELINE|DT_VCENTER|DT_END_ELLIPSIS|DT_NOPREFIX);if(c.pin||(int)d->itemID==hoverRow)drawPin(d->hDC,r.right-17,(r.top+r.bottom)/2,c.pin?RGB(188,124,255):inkColor(),c.pin!=0);return TRUE;}
case WM_ERASEBKGND:{RECT r;GetClientRect(h,&r);FillRect((HDC)w,&r,baseBrush?baseBrush:GetSysColorBrush(COLOR_BTNFACE));return 1;}
case WM_CTLCOLOREDIT:case WM_CTLCOLORLISTBOX:case WM_CTLCOLORSTATIC:case WM_CTLCOLORBTN:{HDC dc=(HDC)w;SetTextColor(dc,inkColor());SetBkColor(dc,panelColor());return (LRESULT)(panelBrush?panelBrush:GetSysColorBrush(COLOR_WINDOW));}
case WM_SIZE:if(w!=SIZE_MINIMIZED&&listbox)layout(LOWORD(l),HIWORD(l));return 0;
case WM_GETMINMAXINFO:((MINMAXINFO*)l)->ptMinTrackSize={390,480};return 0;
case WM_CLIPBOARDUPDATE:capture();return 0;
case WM_TIMER:if(w==2)pasteKeys();else if(w==1){capture();HWND f=GetForegroundWindow();if(externalWindow(f))previous=f;}return 0;
case WM_HOTKEY:if(w==1){if(IsWindowVisible(window)&&GetForegroundWindow()==window)ShowWindow(window,SW_HIDE);else show();}else if(w==2){plain=!plain;CheckDlgButton(window,PLAIN,plain?BST_CHECKED:BST_UNCHECKED);}else if(w==3){HWND f=GetForegroundWindow();if(externalWindow(f))previous=f;pasteNext();}else{int i=-1;if(w>=10&&w<20)i=(int)w-10;else if(w>=20&&w<30){int n=(int)w-20;for(size_t j=0;j<history.size();j++)if(history[j].fav&&n--==0){i=(int)j;break;}}HWND f=GetForegroundWindow();if(externalWindow(f))previous=f;paste(i);}return 0;
case WM_COMMAND:{int i=selected();switch(LOWORD(w)){case SEARCH:if(HIWORD(w)==EN_CHANGE)refresh();break;case LIST:if(HIWORD(w)==LBN_DBLCLK)paste(i);else if(HIWORD(w)==LBN_SELCHANGE)details();break;case QUEUE_VIEW:openQueue();break;case BACKUP_EXPORT:backupDialog(true);break;case BACKUP_IMPORT:backupDialog(false);break;case NOTES_MENU:notesMenu();break;case SHORTCUT_SETTINGS:openShortcuts();break;case QUEUE_ADD:if(i>=0){if(serialQueue.size()>=200){SetWindowTextW(status,vietnamese?L"Hàng đợi đã đầy":L"Queue full");break;}serialQueue.push_back(history[i]);refresh();}break;case QUEUE_NEXT:pasteNext();break;case QUEUE_CLEAR:serialQueue.clear();refresh();break;case PIN:togglePin(i);break;case EDIT_CONTENT:openEditor(i,false);break;case FLOAT_NOTE:openEditor(i,true);break;case COPY:if(copyClip(i))SetWindowTextW(status,tr(L"Copied"));else SetWindowTextW(status,vietnamese?L"Không sao chép được; thử lại":L"Copy failed; retry");break;case PASTE:paste(i);break;case FAV:if(i>=0){history[i].fav=!history[i].fav;save();refresh();}break;case DEL:if(i>=0){history.erase(history.begin()+i);save();refresh();}break;case FAVS:favorites=IsDlgButtonChecked(h,FAVS)==BST_CHECKED;refresh();break;case PAUSE:paused=IsDlgButtonChecked(h,PAUSE)==BST_CHECKED;sequence=GetClipboardSequenceNumber();refresh();break;case PLAIN:plain=IsDlgButtonChecked(h,PLAIN)==BST_CHECKED;break;case CLEAR:if(MessageBoxW(h,tr(L"Clear non-favorite clips?"),L"Open Clipboard Pro",MB_YESNO)==IDYES){history.erase(remove_if(history.begin(),history.end(),[](const Clip& c){return !c.fav&&!c.pin;}),history.end());save();refresh();}break;case LANG_VI:case LANG_EN:vietnamese=LOWORD(w)==LANG_VI;writePrefs();applyPrefs();break;case THEME_LIGHT:case THEME_DARK:case THEME_AMOLED:theme=LOWORD(w)-THEME_LIGHT;writePrefs();applyPrefs();break;case QUIT:DestroyWindow(h);break;}return 0;}
case WM_APP+1:if(l==WM_LBUTTONUP||l==WM_LBUTTONDBLCLK)show();else if(l==WM_RBUTTONUP){POINT p;GetCursorPos(&p);HMENU menu=CreatePopupMenu();AppendMenuW(menu,MF_STRING,1,tr(L"Open clipboard"));AppendMenuW(menu,MF_SEPARATOR,0,nullptr);AppendMenuW(menu,MF_STRING|(vietnamese?MF_CHECKED:0),LANG_VI,L"Tiếng Việt");AppendMenuW(menu,MF_STRING|(!vietnamese?MF_CHECKED:0),LANG_EN,L"English");AppendMenuW(menu,MF_SEPARATOR,0,nullptr);AppendMenuW(menu,MF_STRING|(theme==0?MF_CHECKED:0),THEME_LIGHT,vietnamese?L"Sáng":L"Light");AppendMenuW(menu,MF_STRING|(theme==1?MF_CHECKED:0),THEME_DARK,vietnamese?L"Tối":L"Dark");AppendMenuW(menu,MF_STRING|(theme==2?MF_CHECKED:0),THEME_AMOLED,L"AMOLED");AppendMenuW(menu,MF_SEPARATOR,0,nullptr);AppendMenuW(menu,MF_STRING,SHORTCUT_SETTINGS,tr(L"Shortcuts"));AppendMenuW(menu,MF_STRING,NOTES_MENU,tr(L"Notes"));AppendMenuW(menu,MF_STRING,QUEUE_VIEW,tr(L"Queue"));AppendMenuW(menu,MF_STRING,QUEUE_NEXT,tr(L"Paste next"));AppendMenuW(menu,MF_STRING,QUEUE_CLEAR,tr(L"Clear queue"));AppendMenuW(menu,MF_SEPARATOR,0,nullptr);AppendMenuW(menu,MF_STRING,BACKUP_EXPORT,tr(L"Export backup"));AppendMenuW(menu,MF_STRING,BACKUP_IMPORT,tr(L"Import backup"));AppendMenuW(menu,MF_STRING,QUIT,tr(L"Quit"));SetForegroundWindow(h);UINT cmd=TrackPopupMenu(menu,TPM_RETURNCMD|TPM_RIGHTBUTTON,p.x,p.y,0,h,nullptr);DestroyMenu(menu);if(cmd==1)show();else if(cmd)SendMessageW(h,WM_COMMAND,cmd,0);}return 0;
case WM_CLOSE:ShowWindow(h,SW_HIDE);return 0;
case WM_DESTROY:closeNotesForQuit();suspendShortcuts();if(baseBrush)DeleteObject(baseBrush);if(panelBrush)DeleteObject(panelBrush);Shell_NotifyIconW(NIM_DELETE,&tray);RemoveClipboardFormatListener(h);save();PostQuitMessage(0);return 0;
default:return DefWindowProcW(h,m,w,l);}}
static int test(){Clip c;c.fav=true;c.pin=42;c.source=L"test";c.parts.push_back({L"text",{65,0,0,0}});Bytes b=encode({c}),cipher,d;vector<Clip> out;if(!crypt(b,cipher,true)||!crypt(cipher,d,false)||d!=b||!decode(d,out)||out.size()!=1||!out[0].fav||out[0].pin!=42||!equal(c,out[0]))return 2;d.pop_back();if(decode(d,out))return 3;Note n;n.id=7;n.color=4;n.visible=false;n.floating=false;n.title=L"note";n.content=c;vector<Note> nn;auto enc=encodeNotes({n});if(!decodeNotes(enc,nn)||nn.size()!=1||nn[0].id!=7||nn[0].color!=4||nn[0].visible||nn[0].floating||!equal(nn[0].content,c))return 4;enc.pop_back();if(decodeNotes(enc,nn))return 5;
 wchar_t dir[MAX_PATH]{},file[MAX_PATH]{};if(!GetTempPathW(MAX_PATH,dir)||!GetTempFileNameW(dir,L"ocp",0,file))return 6;
 vector<Clip> restored;bool backupOk=writeEncrypted(file,encode({c}))&&readEncryptedBackup(file,restored)&&restored.size()==1&&equal(restored[0],c)&&restored[0].fav&&restored[0].pin==42;
 DeleteFileW(file);return backupOk?0:7;}
int WINAPI wWinMain(HINSTANCE inst,HINSTANCE,LPWSTR args,int){if(wcsstr(args,L"--self-test"))return test();struct GDIInit{ULONG_PTR token=0;GDIInit(){Gdiplus::GdiplusStartupInput in;Gdiplus::GdiplusStartup(&token,&in,nullptr);}~GDIInit(){if(token)Gdiplus::GdiplusShutdown(token);}} gdi;HANDLE mutex=CreateMutexW(nullptr,FALSE,L"Local\\OpenClipboardProWin32");if(!mutex)return 1;if(GetLastError()==ERROR_ALREADY_EXISTS){HWND old=FindWindowW(cls,nullptr);if(old)PostMessageW(old,WM_APP+1,0,WM_LBUTTONUP);CloseHandle(mutex);return 0;}INITCOMMONCONTROLSEX ic{sizeof(ic),ICC_STANDARD_CLASSES};InitCommonControlsEx(&ic);WNDCLASSW wc{};wc.lpfnWndProc=proc;wc.hInstance=inst;wc.lpszClassName=cls;wc.hCursor=LoadCursorW(nullptr,IDC_ARROW);wc.hIcon=LoadIconW(nullptr,IDI_APPLICATION);wc.hbrBackground=(HBRUSH)(COLOR_BTNFACE+1);if(!RegisterClassW(&wc))return 1;HWND h=CreateWindowW(cls,buildTitle,WS_OVERLAPPEDWINDOW,CW_USEDEFAULT,CW_USEDEFAULT,490,680,nullptr,nullptr,inst,nullptr);if(!h)return 1;if(!wcsstr(args,L"--background"))show();{vector<uint32_t> ids;for(const auto& n:notes)if(n.visible)ids.push_back(n.id);for(auto id:ids)showNote(id,false);}MSG msg{};while(GetMessageW(&msg,nullptr,0,0)>0){TranslateMessage(&msg);DispatchMessageW(&msg);}CloseHandle(mutex);return (int)msg.wParam;}
