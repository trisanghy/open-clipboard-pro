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
using namespace std;
#ifndef OCP_BUILD
#define OCP_BUILD L"local"
#endif
#define OCP_VERSION L"0.2.1"
static const wchar_t* buildTitle=L"Open Clipboard Pro v" OCP_VERSION L" - build " OCP_BUILD;
using Bytes=vector<BYTE>;
struct Part{wstring name;Bytes data;};
struct Clip{bool fav=false;wstring source;vector<Part> parts;};
static vector<Clip> history;
static vector<size_t> filtered;
static const size_t cap=128*1024*1024,partCap=24*1024*1024;
static HWND window,searchBox,listbox,preview,status,previous=nullptr,target=nullptr;
static bool paused=false,favorites=false,plain=false, vietnamese=true;
static int theme=1;
static HBRUSH baseBrush=nullptr, panelBrush=nullptr;
static const wchar_t* tr(const wchar_t* key){
 if(!vietnamese)return key;
 if(wcscmp(key,L"Search clipboard...")==0)return L"Tìm clipboard...";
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
static Bytes encode(const vector<Clip>& h){Bytes b;put(b,0x3143504f);put(b,(uint32_t)h.size());for(auto& c:h){put(b,c.fav);putText(b,c.source);put(b,(uint32_t)c.parts.size());for(auto& p:c.parts){putText(b,p.name);putBytes(b,p.data);}}return b;}
static bool decode(const Bytes& b,vector<Clip>& h){Reader r{b};if(r.num()!=0x3143504f)return false;size_t n=r.num();if(!r.ok||n>10000)return false;vector<Clip> tmp;for(size_t i=0;i<n;i++){Clip c;c.fav=r.num()!=0;c.source=r.text();size_t k=r.num();if(!r.ok||!k||k>formats.size())return false;for(size_t j=0;j<k;j++){Part p;p.name=r.text();if(find(formats.begin(),formats.end(),p.name)==formats.end())return false;p.data=r.data(partCap);if(!r.ok||p.data.empty())return false;c.parts.push_back(move(p));}tmp.push_back(move(c));}if(!r.ok||r.i!=b.size())return false;h.swap(tmp);return true;}
static bool crypt(const Bytes& b,Bytes& out,bool enc){DATA_BLOB a{(DWORD)b.size(),const_cast<BYTE*>(b.data())},z{};BOOL ok=enc?CryptProtectData(&a,L"Open Clipboard Pro",nullptr,nullptr,nullptr,CRYPTPROTECT_UI_FORBIDDEN,&z):CryptUnprotectData(&a,nullptr,nullptr,nullptr,nullptr,CRYPTPROTECT_UI_FORBIDDEN,&z);if(!ok)return false;out.assign(z.pbData,z.pbData+z.cbData);LocalFree(z.pbData);return true;}
static bool save(){if(path.empty())return false;Bytes b=encode(history),cipher;if(b.size()>cap||!crypt(b,cipher,true))return false;wstring tmp=path+L".tmp";HANDLE h=CreateFileW(tmp.c_str(),GENERIC_WRITE,0,nullptr,CREATE_ALWAYS,FILE_ATTRIBUTE_NORMAL,nullptr);if(h==INVALID_HANDLE_VALUE)return false;DWORD n=0;BOOL ok=WriteFile(h,cipher.data(),(DWORD)cipher.size(),&n,nullptr)&&n==cipher.size()&&FlushFileBuffers(h);CloseHandle(h);if(ok)ok=MoveFileExW(tmp.c_str(),path.c_str(),MOVEFILE_REPLACE_EXISTING|MOVEFILE_WRITE_THROUGH);if(!ok)DeleteFileW(tmp.c_str());return ok;}
static void load(){wchar_t p[MAX_PATH];if(FAILED(SHGetFolderPathW(nullptr,CSIDL_LOCAL_APPDATA|CSIDL_FLAG_CREATE,nullptr,SHGFP_TYPE_CURRENT,p)))return;wstring dir=wstring(p)+L"\\OpenClipboardPro";CreateDirectoryW(dir.c_str(),nullptr);path=dir+L"\\history.dat";HANDLE h=CreateFileW(path.c_str(),GENERIC_READ,FILE_SHARE_READ,nullptr,OPEN_EXISTING,FILE_ATTRIBUTE_NORMAL,nullptr);if(h==INVALID_HANDLE_VALUE)return;DWORD n=GetFileSize(h,nullptr);if(!n||n>cap+1024*1024){CloseHandle(h);return;}Bytes b(n),d;DWORD actual=0;BOOL ok=ReadFile(h,b.data(),n,&actual,nullptr);CloseHandle(h);if(ok&&actual==n&&crypt(b,d,false))decode(d,history);}
static bool equal(const Clip& a,const Clip& b){if(a.parts.size()!=b.parts.size())return false;for(size_t i=0;i<a.parts.size();i++)if(a.parts[i].name!=b.parts[i].name||a.parts[i].data!=b.parts[i].data)return false;return true;}
static wstring input(HWND h){int n=GetWindowTextLengthW(h);wstring s(n+1,0);GetWindowTextW(h,&s[0],n+1);s.resize(n);return s;}
static int selected(){LRESULT i=SendMessageW(listbox,LB_GETCURSEL,0,0);return i!=LB_ERR&&(size_t)i<filtered.size()?(int)filtered[i]:-1;}
static void details(){int i=selected();if(i<0){SetWindowTextW(preview,L"");return;}auto& c=history[i];wstring s=label(c);if(s.size()>20000)s.resize(20000);s+=L"\r\n\r\nSource: "+c.source+L"\r\nFormats: ";for(auto& p:c.parts)s+=p.name+L"  ";SetWindowTextW(preview,s.c_str());}
static void refresh(){if(!listbox)return;wstring q=lower(input(searchBox));SendMessageW(listbox,WM_SETREDRAW,FALSE,0);SendMessageW(listbox,LB_RESETCONTENT,0,0);filtered.clear();for(size_t i=0;i<history.size();i++){auto& c=history[i];if(favorites&&!c.fav)continue;wstring s=label(c);if(!q.empty()&&lower(s+L" "+c.source).find(q)==wstring::npos)continue;for(auto& x:s)if(x==L'\r'||x==L'\n'||x==L'\t')x=L' ';if(s.size()>180)s.resize(180);if(c.fav)s=L"\u2605 "+s;filtered.push_back(i);SendMessageW(listbox,LB_ADDSTRING,0,(LPARAM)s.c_str());}if(!filtered.empty())SendMessageW(listbox,LB_SETCURSEL,0,0);SendMessageW(listbox,WM_SETREDRAW,TRUE,0);InvalidateRect(listbox,nullptr,TRUE);wstring t=to_wstring(history.size())+L" clips | "+tr(paused?L"Paused":L"Recording")+L" | Ctrl+Alt+V";SetWindowTextW(status,t.c_str());details();}
static wstring source(){HWND h=GetClipboardOwner();DWORD pid=0;GetWindowThreadProcessId(h,&pid);HANDLE p=OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION,FALSE,pid);if(!p)return L"Unknown";wchar_t s[2048];DWORD n=2048;BOOL ok=QueryFullProcessImageNameW(p,0,s,&n);CloseHandle(p);if(!ok)return L"Unknown";wstring t(s,n);size_t k=t.find_last_of(L"\\/");return k==wstring::npos?t:t.substr(k+1);}
static bool sensitive(){if(IsClipboardFormatAvailable(RegisterClipboardFormatW(L"ExcludeClipboardContentFromMonitorProcessing")))return true;HANDLE h=GetClipboardData(RegisterClipboardFormatW(L"CanIncludeInClipboardHistory"));if(h&&GlobalSize(h)>=sizeof(DWORD)){auto p=(DWORD*)GlobalLock(h);if(p){bool no=*p==0;GlobalUnlock(h);if(no)return true;}}return false;}
static void capture(){DWORD seq=GetClipboardSequenceNumber();if(seq==sequence||paused||!OpenClipboard(window))return;sequence=seq;Clip c;c.source=source();wstring s=lower(c.source);if(sensitive()||s.find(L"keepass")!=wstring::npos||s.find(L"1password")!=wstring::npos||s.find(L"bitwarden")!=wstring::npos){CloseClipboard();return;}size_t total=0;for(auto& name:formats){HANDLE h=GetClipboardData(format(name));if(!h)continue;SIZE_T n=GlobalSize(h);if(!n||n>partCap||total+n>partCap*2)continue;auto p=(BYTE*)GlobalLock(h);if(!p)continue;c.parts.push_back({name,Bytes(p,p+n)});GlobalUnlock(h);total+=n;}CloseClipboard();if(c.parts.empty())return;auto it=find_if(history.begin(),history.end(),[&](const Clip& x){return equal(x,c);});if(it!=history.end()){c.fav=it->fav;history.erase(it);}history.insert(history.begin(),move(c));while(history.size()>10000||encode(history).size()>cap){auto x=find_if(history.rbegin(),history.rend(),[](const Clip& a){return !a.fav;});if(x==history.rend())break;history.erase(next(x).base());}bool ok=save();refresh();if(!ok)SetWindowTextW(status,tr(L"Could not save history"));}
static bool copyClip(int i){if(i<0||(size_t)i>=history.size())return false;if(plain&&none_of(history[i].parts.begin(),history[i].parts.end(),[](const Part& p){return p.name==L"text";}))return false;if(!OpenClipboard(window))return false;EmptyClipboard();bool ok=false;for(auto& p:history[i].parts){if(plain&&p.name!=L"text")continue;HGLOBAL h=GlobalAlloc(GMEM_MOVEABLE,p.data.size());if(!h)continue;void* b=GlobalLock(h);if(!b){GlobalFree(h);continue;}memcpy(b,p.data.data(),p.data.size());GlobalUnlock(h);if(SetClipboardData(format(p.name),h))ok=true;else GlobalFree(h);}CloseClipboard();sequence=GetClipboardSequenceNumber();return ok;}
static void paste(int i){if(!copyClip(i))return;if(!previous||!IsWindow(previous)||previous==window){SetWindowTextW(status,tr(L"Copied. Press Ctrl+V in the target app."));return;}target=previous;ShowWindow(window,SW_HIDE);SetForegroundWindow(target);SetTimer(window,2,200,nullptr);}
static void pasteKeys(){KillTimer(window,2);if(!target||GetForegroundWindow()!=target)return;INPUT k[4]{};for(auto& x:k)x.type=INPUT_KEYBOARD;k[0].ki.wVk=VK_CONTROL;k[1].ki.wVk='V';k[2].ki.wVk='V';k[2].ki.dwFlags=KEYEVENTF_KEYUP;k[3].ki.wVk=VK_CONTROL;k[3].ki.dwFlags=KEYEVENTF_KEYUP;SendInput(4,k,sizeof(INPUT));}
static void show(){HWND h=GetForegroundWindow();if(h&&h!=window&&IsWindowVisible(h))previous=h;ShowWindow(window,SW_RESTORE);SetForegroundWindow(window);SetFocus(searchBox);refresh();}
enum{SEARCH=100,LIST,PREVIEW,COPY,PASTE,FAV,DEL,FAVS,PAUSE,PLAIN,CLEAR,LANG_VI=400,LANG_EN,THEME_LIGHT,THEME_DARK,THEME_AMOLED,QUIT=500};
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
ctrl(L"BUTTON",L"Copy",BS_PUSHBUTTON,COPY);ctrl(L"BUTTON",L"Direct paste",BS_PUSHBUTTON,PASTE);ctrl(L"BUTTON",L"Favorite",BS_PUSHBUTTON,FAV);ctrl(L"BUTTON",L"Delete",BS_PUSHBUTTON,DEL);ctrl(L"BUTTON",L"Favorites",BS_AUTOCHECKBOX,FAVS);ctrl(L"BUTTON",L"Pause",BS_AUTOCHECKBOX,PAUSE);ctrl(L"BUTTON",L"Plain text",BS_AUTOCHECKBOX,PLAIN);ctrl(L"BUTTON",L"Clear history",BS_PUSHBUTTON,CLEAR);listbox=ctrl(L"LISTBOX",L"",LBS_NOTIFY|WS_VSCROLL|LBS_NOINTEGRALHEIGHT,LIST);preview=ctrl(L"EDIT",L"",ES_MULTILINE|ES_READONLY|ES_AUTOVSCROLL|WS_VSCROLL,PREVIEW);status=ctrl(L"STATIC",L"",0,0);load();applyPrefs();tray.cbSize=sizeof(tray);tray.hWnd=h;tray.uID=1;tray.uFlags=NIF_MESSAGE|NIF_ICON|NIF_TIP;tray.uCallbackMessage=WM_APP+1;tray.hIcon=LoadIconW(nullptr,IDI_APPLICATION);lstrcpynW(tray.szTip,L"Open Clipboard Pro",ARRAYSIZE(tray.szTip));Shell_NotifyIconW(NIM_ADD,&tray);sequence=GetClipboardSequenceNumber();AddClipboardFormatListener(h);SetTimer(h,1,350,nullptr);RegisterHotKey(h,1,MOD_CONTROL|MOD_ALT|MOD_NOREPEAT,'V');for(int i=0;i<10;i++){UINT key=i==9?'0':'1'+i;RegisterHotKey(h,10+i,MOD_CONTROL|MOD_ALT|MOD_NOREPEAT,key);RegisterHotKey(h,20+i,MOD_CONTROL|MOD_ALT|MOD_SHIFT|MOD_NOREPEAT,key);}return 0;
case WM_ERASEBKGND:{RECT r;GetClientRect(h,&r);FillRect((HDC)w,&r,baseBrush?baseBrush:GetSysColorBrush(COLOR_BTNFACE));return 1;}
case WM_CTLCOLOREDIT:case WM_CTLCOLORLISTBOX:case WM_CTLCOLORSTATIC:case WM_CTLCOLORBTN:{HDC dc=(HDC)w;SetTextColor(dc,inkColor());SetBkColor(dc,panelColor());return (LRESULT)(panelBrush?panelBrush:GetSysColorBrush(COLOR_WINDOW));}
case WM_SIZE:if(w!=SIZE_MINIMIZED&&listbox)layout(LOWORD(l),HIWORD(l));return 0;
case WM_GETMINMAXINFO:((MINMAXINFO*)l)->ptMinTrackSize={390,480};return 0;
case WM_CLIPBOARDUPDATE:capture();return 0;
case WM_TIMER:if(w==2)pasteKeys();else if(w==1){capture();HWND f=GetForegroundWindow();if(f&&f!=window&&IsWindowVisible(f))previous=f;}return 0;
case WM_HOTKEY:if(w==1)show();else{int i=-1;if(w>=10&&w<20)i=(int)w-10;else if(w>=20&&w<30){int n=(int)w-20;for(size_t j=0;j<history.size();j++)if(history[j].fav&&n--==0){i=(int)j;break;}}HWND f=GetForegroundWindow();if(f&&f!=window)previous=f;paste(i);}return 0;
case WM_COMMAND:{int i=selected();switch(LOWORD(w)){case SEARCH:if(HIWORD(w)==EN_CHANGE)refresh();break;case LIST:if(HIWORD(w)==LBN_DBLCLK)paste(i);else if(HIWORD(w)==LBN_SELCHANGE)details();break;case COPY:if(copyClip(i))SetWindowTextW(status,tr(L"Copied"));break;case PASTE:paste(i);break;case FAV:if(i>=0){history[i].fav=!history[i].fav;save();refresh();}break;case DEL:if(i>=0){history.erase(history.begin()+i);save();refresh();}break;case FAVS:favorites=IsDlgButtonChecked(h,FAVS)==BST_CHECKED;refresh();break;case PAUSE:paused=IsDlgButtonChecked(h,PAUSE)==BST_CHECKED;sequence=GetClipboardSequenceNumber();refresh();break;case PLAIN:plain=IsDlgButtonChecked(h,PLAIN)==BST_CHECKED;break;case CLEAR:if(MessageBoxW(h,tr(L"Clear non-favorite clips?"),L"Open Clipboard Pro",MB_YESNO)==IDYES){history.erase(remove_if(history.begin(),history.end(),[](const Clip& c){return !c.fav;}),history.end());save();refresh();}break;case LANG_VI:case LANG_EN:vietnamese=LOWORD(w)==LANG_VI;writePrefs();applyPrefs();break;case THEME_LIGHT:case THEME_DARK:case THEME_AMOLED:theme=LOWORD(w)-THEME_LIGHT;writePrefs();applyPrefs();break;case QUIT:DestroyWindow(h);break;}return 0;}
case WM_APP+1:if(l==WM_LBUTTONUP||l==WM_LBUTTONDBLCLK)show();else if(l==WM_RBUTTONUP){POINT p;GetCursorPos(&p);HMENU menu=CreatePopupMenu();AppendMenuW(menu,MF_STRING,1,tr(L"Open clipboard"));AppendMenuW(menu,MF_SEPARATOR,0,nullptr);AppendMenuW(menu,MF_STRING|(vietnamese?MF_CHECKED:0),LANG_VI,L"Tiếng Việt");AppendMenuW(menu,MF_STRING|(!vietnamese?MF_CHECKED:0),LANG_EN,L"English");AppendMenuW(menu,MF_SEPARATOR,0,nullptr);AppendMenuW(menu,MF_STRING|(theme==0?MF_CHECKED:0),THEME_LIGHT,vietnamese?L"Sáng":L"Light");AppendMenuW(menu,MF_STRING|(theme==1?MF_CHECKED:0),THEME_DARK,vietnamese?L"Tối":L"Dark");AppendMenuW(menu,MF_STRING|(theme==2?MF_CHECKED:0),THEME_AMOLED,L"AMOLED");AppendMenuW(menu,MF_SEPARATOR,0,nullptr);AppendMenuW(menu,MF_STRING,QUIT,tr(L"Quit"));SetForegroundWindow(h);UINT cmd=TrackPopupMenu(menu,TPM_RETURNCMD|TPM_RIGHTBUTTON,p.x,p.y,0,h,nullptr);DestroyMenu(menu);if(cmd==1)show();else if(cmd)SendMessageW(h,WM_COMMAND,cmd,0);}return 0;
case WM_CLOSE:ShowWindow(h,SW_HIDE);return 0;
case WM_DESTROY:if(baseBrush)DeleteObject(baseBrush);if(panelBrush)DeleteObject(panelBrush);Shell_NotifyIconW(NIM_DELETE,&tray);RemoveClipboardFormatListener(h);save();PostQuitMessage(0);return 0;
default:return DefWindowProcW(h,m,w,l);}}
static int test(){Clip c;c.fav=true;c.source=L"test";c.parts.push_back({L"text",{65,0,0,0}});Bytes b=encode({c}),cipher,d;vector<Clip> out;if(!crypt(b,cipher,true)||!crypt(cipher,d,false)||d!=b||!decode(d,out)||out.size()!=1||!out[0].fav||!equal(c,out[0]))return 2;d.pop_back();return decode(d,out)?3:0;}
int WINAPI wWinMain(HINSTANCE inst,HINSTANCE,LPWSTR args,int){if(wcsstr(args,L"--self-test"))return test();HANDLE mutex=CreateMutexW(nullptr,FALSE,L"Local\\OpenClipboardProWin32");if(!mutex)return 1;if(GetLastError()==ERROR_ALREADY_EXISTS){HWND old=FindWindowW(cls,nullptr);if(old)PostMessageW(old,WM_APP+1,0,WM_LBUTTONUP);CloseHandle(mutex);return 0;}INITCOMMONCONTROLSEX ic{sizeof(ic),ICC_STANDARD_CLASSES};InitCommonControlsEx(&ic);WNDCLASSW wc{};wc.lpfnWndProc=proc;wc.hInstance=inst;wc.lpszClassName=cls;wc.hCursor=LoadCursorW(nullptr,IDC_ARROW);wc.hIcon=LoadIconW(nullptr,IDI_APPLICATION);wc.hbrBackground=(HBRUSH)(COLOR_BTNFACE+1);if(!RegisterClassW(&wc))return 1;HWND h=CreateWindowW(cls,buildTitle,WS_OVERLAPPEDWINDOW,CW_USEDEFAULT,CW_USEDEFAULT,490,680,nullptr,nullptr,inst,nullptr);if(!h)return 1;if(!wcsstr(args,L"--background"))show();MSG msg{};while(GetMessageW(&msg,nullptr,0,0)>0){TranslateMessage(&msg);DispatchMessageW(&msg);}CloseHandle(mutex);return (int)msg.wParam;}
