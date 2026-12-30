#define UNICODE
#define _UNICODE
#define WINVER 0x0601
#define _WIN32_WINNT 0x0601
#define NOMINMAX
#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>
#include "../lan/lan.h"
#include <commctrl.h>
#include <shellapi.h>
#include <shlobj.h>
#include <wincrypt.h>
#include <winhttp.h>
#include <bcrypt.h>
#include <algorithm>
#include <cstdint>
#include <cstring>
#include <cwchar>
#include <cwctype>
#include <string>
#include <vector>
#include <map>
#include <functional>
#include <list>
#include <mutex>
#include <condition_variable>
#include <deque>
#include <set>
#include <gdiplus.h>
#include <commdlg.h>
#include <mmsystem.h>
#include <dwmapi.h>
#include <cmath>
#include <iterator>
using namespace std;
#ifndef OCP_BUILD
#define OCP_BUILD L"local"
#endif
#define OCP_VERSION L"0.3.2"
static const wchar_t* buildTitle=L"Open Clipboard Pro v" OCP_VERSION L" - build " OCP_BUILD;
static HICON loadAppIcon(bool smallIcon){
 int cx=GetSystemMetrics(smallIcon?SM_CXSMICON:SM_CXICON),cy=GetSystemMetrics(smallIcon?SM_CYSMICON:SM_CYICON);
 HICON ic=(HICON)LoadImageW(GetModuleHandleW(nullptr),MAKEINTRESOURCEW(1),IMAGE_ICON,cx,cy,LR_SHARED);
 return ic?ic:LoadIconW(nullptr,IDI_APPLICATION);
}
static void applyWindowIcon(HWND h){
 if(!h)return;
 SendMessageW(h,WM_SETICON,ICON_BIG,(LPARAM)loadAppIcon(false));
 SendMessageW(h,WM_SETICON,ICON_SMALL,(LPARAM)loadAppIcon(true));
}
using Bytes=vector<BYTE>;
struct Part{wstring name;Bytes data;};
struct Clip{bool fav=false;uint32_t pin=0;wstring source;vector<Part> parts;wstring title;uint64_t captured=0;wstring uid;uint64_t updated=0;};
static wstring makeUUID();
static void runOnUIThread(std::function<void()> fn);
static bool copyTextTransient(const wstring& text);
static bool copyFilesToClipboardTransient(const wstring& filePath);
static void cleanupOrphanedFiles();
static void scheduleStorage();
static void applyDarkScrollbar(HWND h);
static bool drawThumb(HDC dc, RECT rect, const Clip& c);
static void invalidateBgCache();
static bool settingsRecordingShortcut=false;
static uint32_t pinCounter=0;
static int hoverRow=-1;
static int queueHoverRow=-1;
static vector<Clip> serialQueue;
struct Note{uint32_t id=0;bool floating=true,visible=true;uint32_t color=0;wstring title;Clip content;RECT rect{};};
static vector<Note> notes;
static map<uint32_t,HWND> noteWindows;
static uint32_t noteCounter=0;
static bool notesReadable=true,historyReadable=true,historyLoading=false,quitting=false;
static Note* noteById(uint32_t id){for(auto& n:notes)if(n.id==id)return &n;return nullptr;}
static HWND queueWindow=nullptr,queueList=nullptr;
static void refreshQueue();
static vector<Clip> history;
static vector<size_t> filtered;
static const size_t cap=128*1024*1024,partCap=24*1024*1024;
static HWND window,searchBox,listbox,preview,status,storageStatus=nullptr,previous=nullptr,target=nullptr;
static bool paused=false,favorites=false,plain=false, vietnamese=true;
static bool automaticUpdates=true;
static int uiLanguage=0; // vi,en,zh-CN,ja,ko,ru,es,fr
static bool singleClickPaste=false,showTrayIcon=true,keepOnTop=false;
static int historyLimit=10000, rowHeight=84, textSize=15, windowOpacity=100, wallpaperOpacity=22;
static wstring excludedApps;
static bool skipCreativeApps=true;
static bool deferCreativeCapture=true;
static bool preserveCreativeVectors=false;
static int typeFilter=0, sortFilter=0, dateFilter=0;
static wstring sourceFilter;
static bool queueTab=false;
static HWND inlineQueue=nullptr,settingsWindow=nullptr;
static uint64_t nowStamp(){FILETIME t{};GetSystemTimeAsFileTime(&t);return (uint64_t(t.dwHighDateTime)<<32)|t.dwLowDateTime;}

static wstring liveLimitMB=L"5";
static bool parseLiveLimit(wstring s,wstring& out){size_t a=s.find_first_not_of(L" \r\n\t"),b=s.find_last_not_of(L" \r\n\t");if(a==wstring::npos)return false;s=s.substr(a,b-a+1);if(any_of(s.begin(),s.end(),[](wchar_t c){return c<L'0'||c>L'9';}))return false;a=s.find_first_not_of(L'0');out=a==wstring::npos?L"0":s.substr(a);return true;}
static size_t liveLimitBytes(){size_t cap=(size_t)ocp_live_media_limit(),units=cap/(1024*1024),n=0;if(liveLimitMB==L"0")return cap;for(wchar_t c:liveLimitMB){size_t digit=size_t(c-L'0');if(n>units/10||n*10+digit>units)return units*1024*1024;n=n*10+digit;}return n*1024*1024;}
static bool soundEnabled=true,soundCopy=true,soundPaste=true,soundDirect=true,soundSelectAll=true,soundCut=true;
static constexpr int soundThemeCount=50;
static int soundTheme=0,soundVolume=35;
static HHOOK pasteHook=nullptr;
static HWND soundWindow=nullptr;
static Bytes playingWave;
static ULONGLONG lastCue[5]{};
static bool haveCue[5]{};
static bool pasteKeyDown=false,insertKeyDown=false,selectKeyDown=false,cutKeyDown=false;
enum SoundCue { CueCopy=0,CuePaste=1,CueDirect=2,CueSelectAll=3,CueCut=4 };
// Original offline sound synthesis; same parameters and PCM format as macOS.
static Bytes makeWave(int t,int e,int volume){
 t=max(0,min(soundThemeCount-1,t));e=max(0,min(4,e));volume=max(0,min(100,volume));
 const double durations[]={0.085,0.07,0.115,0.14,0.19,0.09,0.13,0.11,0.105,0.23,0.14,0.22,0.2,0.24,0.065,0.095,0.1,0.13,0.25,0.12,0.160,0.220,0.180,0.190,0.130,0.130,0.190,0.200,0.140,0.160,0.075,0.120,0.120,0.085,0.140,0.100,0.200,0.230,0.170,0.190,0.230,0.200,0.240,0.240,0.250,0.220,0.220,0.190,0.170,0.100},base[]={620,190,760,490,880,280,1100,340,520,440,540,1280,360,220,240,170,270,680,740,310,720.0,310.0,880.0,440.0,560.0,990.0,520.0,660.0,290.0,115.0,210.0,180.0,260.0,150.0,980.0,190.0,830.0,190.0,390.0,1150.0,330.0,740.0,440.0,1040.0,290.0,490.0,780.0,900.0,280.0,360.0},ratios[]={1,1.25,1.5,1.8,0.78};
 const int rate=22050,n=(int)(durations[t]*rate);Bytes b;b.reserve(44+n*2);
 auto str=[&](const char* s){while(*s)b.push_back((BYTE)*s++);};
 auto u16=[&](uint16_t v){b.push_back((BYTE)v);b.push_back((BYTE)(v>>8));};
 auto u32=[&](uint32_t v){u16((uint16_t)v);u16((uint16_t)(v>>16));};
 str("RIFF");u32(36+n*2);str("WAVEfmt ");u32(16);u16(1);u16(1);u32(rate);u32(rate*2);u16(2);u16(16);str("data");u32(n*2);
 uint32_t seed=1234567;const double pi=3.14159265358979323846;double prevNoise=0.;
 auto pulse=[](double u,double center,double width){double z=(u-center)/width;return exp(-z*z);};
 for(int i=0;i<n;i++){
 double time=(double)i/rate,u=(double)i/n,phase=2*pi*base[t]*ratios[e]*time,env=min(1.,time/.004)*pow(max(0.,1-u),2.2);
 seed=seed*1664525u+1013904223u;double noise=(seed&65535)/32767.5-1,x;
 switch(t){case 1:x=.64*sin(phase)*exp(-u*6)+.36*noise*exp(-u*13);break;case 2:x=.7*sin(phase)+.24*sin(phase*2.01)*exp(-u*3);break;case 3:x=.8*sin(phase*(1+.65*u))+.15*sin(phase*1.7);break;case 4:x=.7*sin(phase)+.22*sin(phase*2.76)*exp(-u*4);break;case 5:x=0.65*sin(phase)*exp(-u*5)+0.25*sin(phase*2.4)*exp(-u*9);break;case 6:x=0.58*sin(phase)+0.28*sin(phase*2.32)*exp(-u*3)+0.08*sin(phase*4.1)*exp(-u*8);break;case 7:x=0.88*sin(phase*(1+0.85*u))*exp(-u*2)+0.08*noise*exp(-u*12);break;case 8:x=0.65*sin(phase)+0.2*sin(phase*3)+0.1*sin(phase*5);break;case 9:x=0.66*sin(phase)+0.20*sin(phase*2)*exp(-u*3)+0.08*sin(phase*3)*exp(-u*6);break;case 10:x=0.72*sin(phase)+0.20*sin(phase*4.02)*exp(-u*8);break;case 11:x=0.54*sin(phase)+0.24*sin(phase*1.51)+0.12*sin(phase*3.12)*exp(-u*4);break;case 12:x=0.75*sin(phase*(1+0.25*u)+0.7*sin(phase*0.5))*exp(-u*1.5);break;case 13:x=0.66*sin(phase)+0.23*sin(phase*1.5)+0.08*sin(phase*2);break;case 14:x=0.48*noise*exp(-u*10)+0.44*sin(phase)*exp(-u*7);break;case 15:x=(0.65*noise+0.25*sin(phase))*exp(-u*6)*(0.7+0.3*cos(2*pi*25*time));break;case 16:x=0.88*sin(phase*(1-0.34*u))*exp(-u*3)+0.07*noise*exp(-u*8);break;case 17:x=0.70*sin(phase+0.55*sin(phase*2))*exp(-u*1.2)+0.16*sin(phase*1.5);break;case 18:x=0.55*sin(phase)+0.24*sin(phase*1.25)+0.12*sin(phase*1.5);break;case 19:x=0.73*sin(phase)*exp(-u*2)+0.18*sin(phase*2.8)*exp(-u*8);break;case 20:x=0.58*sin(phase+2.2*sin(phase*0.65))+0.24*sin(phase*2.4)*pulse(u,0.48,0.17);break;
case 21:x=0.68*sin(phase*(0.45+1.4*u))+0.22*sin(phase*3.1)*pulse(u,0.72,0.16);break;
case 22:x=0.48*sin(phase)*sin(phase*0.13)+0.38*sin(phase*1.503)*pulse(u,0.40,0.28);break;
case 23:x=0.64*sin(phase+3.4*sin(phase*0.41))*(0.35+0.65*pulse(u,0.47,0.18))+0.18*sin(phase*2.9);break;
case 24:x=0.45*sin(phase)+0.24*sin(phase*3)*exp(-u*4)+0.23*sin(phase*5)*pulse(u,0.31,0.12);break;
case 25:x=0.55*sin(phase)+0.32*sin(phase*1.5)*pulse(u,0.55,0.26);break;
case 26:x=0.52*sin(phase*(1+0.3*u))+0.25*sin(phase*3)*pulse(u,0.30,0.13)+0.15*sin(phase*4)*pulse(u,0.68,0.12);break;
case 27:x=0.48*sin(phase)*pulse(u,0.17,0.18)+0.42*sin(phase*1.5)*pulse(u,0.52,0.20)+0.30*sin(phase*2)*pulse(u,0.78,0.13);break;
case 28:x=0.65*sin(phase+2.0*sin(phase*1.3))+0.16*noise*pulse(u,0.15,0.09);break;
case 29:x=0.64*sin(phase*(1.25-0.42*u))+0.24*sin(phase*2)*exp(-u*5);break;
case 30:x=0.55*noise*pulse(u,0.09,0.065)+0.30*sin(phase)*exp(-u*10)+0.23*noise*pulse(u,0.42,0.075);break;
case 31:x=0.50*noise*pulse(u,0.11,0.08)+0.38*noise*pulse(u,0.49,0.08)+0.18*sin(phase)*exp(-u*7);break;
case 32:x=0.42*sin(phase*2.17)*pulse(u,0.12,0.10)+0.42*noise*pulse(u,0.34,0.06)+0.20*sin(phase*3.4)*pulse(u,0.58,0.10);break;
case 33:x=0.72*sin(phase*(1.6-0.9*u))*exp(-u*4)+0.28*noise*pulse(u,0.08,0.045);break;
case 34:x=0.48*sin(phase)*exp(-u*3)+0.30*sin(phase*2.71)*exp(-u*8)+0.13*sin(phase*4.12)*exp(-u*10);break;
case 35:x=0.45*(noise-prevNoise)*pulse(u,0.22,0.14)+0.18*sin(phase)*pulse(u,0.55,0.13);break;
case 36:x=0.55*sin(phase*(1-0.28*u))*pulse(u,0.12,0.16)+0.24*sin(phase*1.38)*pulse(u,0.62,0.11)+0.10*noise*exp(-u*4);break;
case 37:x=0.65*sin(phase+1.8*sin(phase*0.29))*(0.55+0.45*sin(pi*u))+0.18*sin(phase*0.52);break;
case 38:x=0.48*sin(phase)*exp(-u*3)+0.30*sin(phase*2.37)*exp(-u*8)+0.15*noise*pulse(u,0.08,0.04);break;
case 39:x=0.46*sin(phase*(0.85+0.35*u))*pulse(u,0.35,0.25)+0.30*sin(phase*1.7)*pulse(u,0.65,0.16);break;
case 40:x=0.66*sin(phase+0.65*exp(-u*4)*sin(phase*2))+0.19*sin(phase*2.003)*exp(-u*3);break;
case 41:x=0.60*sin(phase)*exp(-u*2)+0.23*sin(phase*2.76)*exp(-u*7)+0.10*sin(phase*5.2)*exp(-u*12);break;
case 42:x=0.46*sin(phase)*pulse(u,0.14,0.20)+0.36*sin(phase*1.25)*pulse(u,0.43,0.23)+0.30*sin(phase*1.67)*pulse(u,0.72,0.23);break;
case 43:x=0.50*sin(phase)+0.23*sin(phase*2.01)*exp(-u*3)+0.19*sin(phase*1.5)*pulse(u,0.57,0.24);break;
case 44:x=0.54*sin(phase)+0.26*sin(phase*1.58)*exp(-u*2)+0.15*sin(phase*2.34)*exp(-u*5);break;
case 45:x=0.56*sin(phase)*exp(-u*1.5)+0.24*sin(phase*1.99)*exp(-u*4)+0.13*sin(phase*3.02)*exp(-u*8);break;
case 46:x=0.47*sin(phase)+0.30*sin(phase*1.498)*pulse(u,0.35,0.28)+0.14*sin(phase*2.4)*exp(-u*4);break;
case 47:x=0.45*sin(phase*(0.75+0.48*u))+0.26*sin(phase*2.63)*pulse(u,0.25,0.22)+0.18*noise*pulse(u,0.56,0.16);break;
case 48:x=0.72*sin(phase*(1.55-0.8*u)+0.5*sin(phase*0.6))+0.15*sin(phase*2)*exp(-u*4);break;
case 49:x=0.75*sin(phase*(1.3-0.7*u))*exp(-u*2)+0.18*noise*pulse(u,0.11,0.08);break;
default:x=.86*sin(phase)+.1*sin(phase*2);break;}
 prevNoise=noise;
 if(t>=20){if(e==0)x*=0.64+0.36*exp(-u*5);else if(e==1)x*=0.72+0.28*sin(pi*u);else if(e==2)x*=0.40+0.55*pulse(u,0.57,0.15)+0.45*pulse(u,0.12,0.12);else if(e==3)x=0.76*x+0.18*sin(phase*1.5)*pulse(u,0.40,0.24);else x=0.72*x+0.23*noise*pulse(u,0.19,0.10);}else if(e==2)x*=.72+.28*cos(2*pi*12*time);
 u16((uint16_t)(int16_t)max(-32767.,min(32767.,x*env*(volume/100.)*16000)));
 }return b;
}
static void playCue(int cue,bool sample=false){
 if(!sample){if(cue==CueCopy&&haveCue[CueCut]&&GetTickCount64()-lastCue[CueCut]<600)return;if(!soundEnabled||!(cue==CueCopy?soundCopy:cue==CuePaste?soundPaste:cue==CueDirect?soundDirect:cue==CueSelectAll?soundSelectAll:soundCut))return;ULONGLONG now=GetTickCount64();if(haveCue[cue]&&now-lastCue[cue]<65)return;lastCue[cue]=now;haveCue[cue]=true;}
 PlaySoundW(nullptr,nullptr,0);playingWave=makeWave(soundTheme,cue,soundVolume);
 PlaySoundW((LPCWSTR)playingWave.data(),nullptr,SND_MEMORY|SND_ASYNC|SND_NODEFAULT);
}
static HANDLE hookThread=nullptr;
static DWORD hookThreadId=0;
static volatile LONG hookRunning=0;
static LRESULT CALLBACK pasteObserver(int code,WPARAM msg,LPARAM data){
 if(code==HC_ACTION){
  const auto* event=(const KBDLLHOOKSTRUCT*)data;
  const DWORD vk=event->vkCode;
  if((vk=='V'||vk==VK_INSERT||vk=='A'||vk=='X')&&!(event->flags&LLKHF_INJECTED)){
   bool& held=vk=='V'?pasteKeyDown:vk=='A'?selectKeyDown:vk=='X'?cutKeyDown:insertKeyDown;
   if(msg==WM_KEYUP||msg==WM_SYSKEYUP)held=false;
   else if(msg==WM_KEYDOWN||msg==WM_SYSKEYDOWN){
    if(!held){
     bool ctrl=(GetAsyncKeyState(VK_CONTROL)&0x8000)!=0;
     bool shift=(GetAsyncKeyState(VK_SHIFT)&0x8000)!=0;
     if(ctrl||(vk==VK_INSERT&&shift)){
      bool alt=(GetAsyncKeyState(VK_MENU)&0x8000)!=0;
      bool win=((GetAsyncKeyState(VK_LWIN)|GetAsyncKeyState(VK_RWIN))&0x8000)!=0;
      if(!alt&&!win){
       DWORD pid=0;GetWindowThreadProcessId(GetForegroundWindow(),&pid);
       HWND wnd=window;
       if(pid&&wnd){
        if(vk=='A'&&ctrl&&!shift&&soundSelectAll)PostMessageW(wnd,WM_APP+9,CueSelectAll,0);
        else if(vk=='X'&&ctrl&&!shift&&soundCut)PostMessageW(wnd,WM_APP+9,CueCut,0);
        else if(pid!=GetCurrentProcessId()&&soundPaste&&((vk=='V'&&ctrl)||(vk==VK_INSERT&&shift&&!ctrl)))PostMessageW(wnd,WM_APP+9,CuePaste,0);
       }
      }
     }
    }
    held=true;
   }
  }
 }
 return CallNextHookEx(nullptr,code,msg,data);
}
static DWORD WINAPI keyboardHookThread(void*){
 MSG msg{};
 PeekMessageW(&msg,nullptr,WM_USER,WM_USER,PM_NOREMOVE);
 HHOOK hk=SetWindowsHookExW(WH_KEYBOARD_LL,pasteObserver,GetModuleHandleW(nullptr),0);
 pasteHook=hk;
 if(hk){
  while(GetMessageW(&msg,nullptr,0,0)>0){
   if(msg.message==WM_QUIT)break;
  }
  UnhookWindowsHookEx(hk);
  pasteHook=nullptr;
 }
 InterlockedExchange(&hookRunning,0);
 return 0;
}
static void stopPasteHook(){
 if(hookThread){
  if(hookThreadId)PostThreadMessageW(hookThreadId,WM_QUIT,0,0);
  WaitForSingleObject(hookThread,1000);
  CloseHandle(hookThread);
  hookThread=nullptr;
  hookThreadId=0;
 }
 pasteHook=nullptr;
 InterlockedExchange(&hookRunning,0);
}
static bool configurePasteHook(){
 bool need=soundEnabled&&(soundPaste||soundSelectAll||soundCut);
 if(!need){stopPasteHook();return true;}
 if(hookThread&&InterlockedCompareExchange(&hookRunning,1,1)==1)return true;
 stopPasteHook();
 pasteKeyDown=insertKeyDown=selectKeyDown=cutKeyDown=false;
 InterlockedExchange(&hookRunning,1);
 hookThread=CreateThread(nullptr,0,keyboardHookThread,nullptr,0,&hookThreadId);
 return hookThread!=nullptr;
}
struct Shortcut{UINT id,mods,key; bool enabled;};
static vector<Shortcut> shortcuts;
static HWND shortcutWindow=nullptr;
static bool recordingShortcut=false;
static int theme=1;
static HFONT uiFont=nullptr, smallFont=nullptr, titleFont=nullptr, rowFont=nullptr;
static bool previewVisible=false;
static HWND hoveredButton=nullptr;
static HBRUSH baseBrush=nullptr, panelBrush=nullptr;
static const wchar_t* tr(const wchar_t* key){
 if(uiLanguage>=2&&uiLanguage<=7){struct Row{const wchar_t* key;const wchar_t* values[6];};static const Row rows[]={
{L"All",{L"全部",L"すべて",L"전체",L"Все",L"Todos",L"Tout"}},
{L"Favorites",{L"收藏",L"お気に入り",L"즐겨찾기",L"Избранное",L"Favoritos",L"Favoris"}},
{L"Queue",{L"队列",L"キュー",L"대기열",L"Очередь",L"Cola",L"File d’attente"}},
{L"Copy",{L"复制",L"コピー",L"복사",L"Копировать",L"Copiar",L"Copier"}},
{L"Paste",{L"粘贴",L"貼り付け",L"붙여넣기",L"Вставить",L"Pegar",L"Coller"}},
{L"Direct paste",{L"直接粘贴",L"直接貼り付け",L"직접 붙여넣기",L"Прямая вставка",L"Pegar directamente",L"Coller directement"}},
{L"Preview",{L"预览",L"プレビュー",L"미리보기",L"Предпросмотр",L"Vista previa",L"Aperçu"}},
{L"Favorite",{L"收藏",L"お気に入り",L"즐겨찾기",L"Избранное",L"Favorito",L"Favori"}},
{L"Pin to top",{L"置顶",L"先頭に固定",L"상단 고정",L"Закрепить сверху",L"Fijar arriba",L"Épingler en haut"}},
{L"Unpin",{L"取消置顶",L"固定を解除",L"고정 해제",L"Открепить",L"Desfijar",L"Désépingler"}},
{L"Open floating window",{L"打开浮动窗口",L"フローティングウィンドウ",L"플로팅 창 열기",L"Плавающее окно",L"Abrir ventana flotante",L"Ouvrir la fenêtre flottante"}},
{L"Edit content",{L"编辑内容",L"内容を編集",L"내용 편집",L"Редактировать",L"Editar contenido",L"Modifier le contenu"}},
{L"Settings",{L"设置",L"設定",L"설정",L"Настройки",L"Ajustes",L"Paramètres"}},
{L"General",{L"常规",L"一般",L"일반",L"Общие",L"General",L"Général"}},
{L"Appearance",{L"外观",L"外観",L"모양",L"Внешний вид",L"Apariencia",L"Apparence"}},
{L"Sounds",{L"声音",L"サウンド",L"소리",L"Звуки",L"Sonidos",L"Sons"}},
{L"Shortcuts",{L"快捷键",L"ショートカット",L"단축키",L"Горячие клавиши",L"Atajos",L"Raccourcis"}},
{L"Privacy",{L"隐私",L"プライバシー",L"개인정보",L"Конфиденциальность",L"Privacidad",L"Confidentialité"}},
{L"Data",{L"数据",L"データ",L"데이터",L"Данные",L"Datos",L"Données"}},
{L"Language",{L"语言",L"言語",L"언어",L"Язык",L"Idioma",L"Langue"}},
{L"Search clipboard…",{L"搜索剪贴板…",L"クリップボードを検索…",L"클립보드 검색…",L"Поиск в буфере…",L"Buscar en el portapapeles…",L"Rechercher dans le presse-papiers…"}},
{L"All types",{L"所有类型",L"すべての種類",L"모든 유형",L"Все типы",L"Todos los tipos",L"Tous les types"}},
{L"Text",{L"文本",L"テキスト",L"텍스트",L"Текст",L"Texto",L"Texte"}},
{L"Rich text",{L"富文本",L"リッチテキスト",L"서식 있는 텍스트",L"Форматированный текст",L"Texto enriquecido",L"Texte enrichi"}},
{L"Image",{L"图片",L"画像",L"이미지",L"Изображение",L"Imagen",L"Image"}},
{L"Files",{L"文件",L"ファイル",L"파일",L"Файлы",L"Archivos",L"Fichiers"}},
{L"Other",{L"其他",L"その他",L"기타",L"Другое",L"Otro",L"Autre"}},
{L"Newest",{L"最新",L"新しい順",L"최신순",L"Сначала новые",L"Más recientes",L"Plus récents"}},
{L"Oldest",{L"最早",L"古い順",L"오래된 순",L"Сначала старые",L"Más antiguos",L"Plus anciens"}},
{L"Any application",{L"所有应用",L"すべてのアプリ",L"모든 앱",L"Все приложения",L"Todas las aplicaciones",L"Toutes les applications"}},
{L"Any time",{L"所有时间",L"すべての期間",L"모든 기간",L"За всё время",L"Cualquier fecha",L"Toute date"}},
{L"Today",{L"今天",L"今日",L"오늘",L"Сегодня",L"Hoy",L"Aujourd’hui"}},
{L"Last 7 days",{L"过去7天",L"過去7日間",L"최근 7일",L"Последние 7 дней",L"Últimos 7 días",L"7 derniers jours"}},
{L"Delete",{L"删除",L"削除",L"삭제",L"Удалить",L"Eliminar",L"Supprimer"}},
{L"Cancel",{L"取消",L"キャンセル",L"취소",L"Отмена",L"Cancelar",L"Annuler"}},
{L"Save",{L"保存",L"保存",L"저장",L"Сохранить",L"Guardar",L"Enregistrer"}},
{L"Done",{L"完成",L"完了",L"완료",L"Готово",L"Listo",L"Terminé"}},
{L"Close",{L"关闭",L"閉じる",L"닫기",L"Закрыть",L"Cerrar",L"Fermer"}},
{L"Quit",{L"退出",L"終了",L"종료",L"Выход",L"Salir",L"Quitter"}},
{L"Notes",{L"便签",L"メモ",L"메모",L"Заметки",L"Notas",L"Notes"}},
{L"New note",{L"新建便签",L"新規メモ",L"새 메모",L"Новая заметка",L"Nueva nota",L"Nouvelle note"}},
{L"Note title",{L"便签标题",L"メモのタイトル",L"메모 제목",L"Заголовок заметки",L"Título de nota",L"Titre de note"}},
{L"Delete note",{L"删除便签",L"メモを削除",L"메모 삭제",L"Удалить заметку",L"Eliminar nota",L"Supprimer la note"}},
{L"Rename",{L"重命名",L"名前を変更",L"이름 변경",L"Переименовать",L"Renombrar",L"Renommer"}},
{L"Select all",{L"全选",L"すべて選択",L"모두 선택",L"Выбрать всё",L"Seleccionar todo",L"Tout sélectionner"}},
{L"Deselect all",{L"取消全选",L"選択を解除",L"모두 해제",L"Снять выбор",L"Deseleccionar todo",L"Tout désélectionner"}},
{L"Select multiple to delete…",{L"选择多项删除…",L"複数項目を削除…",L"여러 항목 삭제…",L"Выбрать для удаления…",L"Seleccionar varios para eliminar…",L"Sélectionner plusieurs éléments…"}},
{L"Paste all",{L"全部粘贴",L"すべて貼り付け",L"모두 붙여넣기",L"Вставить всё",L"Pegar todo",L"Tout coller"}},
{L"Enable sounds",{L"启用声音",L"サウンドを有効にする",L"소리 사용",L"Включить звуки",L"Activar sonidos",L"Activer les sons"}},
{L"Sound theme",{L"声音主题",L"サウンドテーマ",L"소리 테마",L"Звуковая тема",L"Tema de sonido",L"Thème sonore"}},
{L"Sound volume",{L"音量",L"音量",L"볼륨",L"Громкость",L"Volumen",L"Volume"}},
{L"Copy sound",{L"复制声音",L"コピー音",L"복사 소리",L"Звук копирования",L"Sonido de copia",L"Son de copie"}},
{L"Paste shortcut sound",{L"粘贴快捷键声音",L"貼り付けショートカット音",L"붙여넣기 단축키 소리",L"Звук вставки",L"Sonido de atajo de pegado",L"Son du raccourci de collage"}},
{L"Direct paste sound",{L"直接粘贴声音",L"直接貼り付け音",L"직접 붙여넣기 소리",L"Звук прямой вставки",L"Sonido de pegado directo",L"Son de collage direct"}},
{L"Listen",{L"试听",L"試聴",L"미리 듣기",L"Прослушать",L"Escuchar",L"Écouter"}},
{L"Theme",{L"主题",L"テーマ",L"테마",L"Тема",L"Tema",L"Thème"}},
{L"Light",{L"浅色",L"ライト",L"밝게",L"Светлая",L"Claro",L"Clair"}},
{L"Dark",{L"深色",L"ダーク",L"어둡게",L"Тёмная",L"Oscuro",L"Sombre"}},
{L"System",{L"系统",L"システム",L"시스템",L"Системная",L"Sistema",L"Système"}},
{L"Custom accent",{L"自定义强调色",L"アクセント色",L"강조 색상",L"Акцентный цвет",L"Color de acento",L"Couleur d’accent"}},
{L"Custom color",{L"自定义颜色",L"カスタムカラー",L"사용자 지정 색상",L"Свой цвет",L"Color personalizado",L"Couleur personnalisée"}},
{L"Personal wallpaper",{L"个性壁纸",L"個人用壁紙",L"개인 배경 이미지",L"Свои обои",L"Fondo personal",L"Fond personnalisé"}},
{L"Choose image…",{L"选择图片…",L"画像を選択…",L"이미지 선택…",L"Выбрать изображение…",L"Elegir imagen…",L"Choisir une image…"}},
{L"Remove image",{L"移除图片",L"画像を削除",L"이미지 제거",L"Удалить изображение",L"Quitar imagen",L"Supprimer l’image"}},
{L"History limit",{L"历史记录上限",L"履歴の上限",L"기록 한도",L"Лимит истории",L"Límite del historial",L"Limite de l’historique"}},
{L"Unlimited",{L"无限制",L"無制限",L"무제한",L"Без ограничений",L"Sin límite",L"Illimité"}},
{L"Row height",{L"行高",L"行の高さ",L"행 높이",L"Высота строки",L"Altura de fila",L"Hauteur de ligne"}},
{L"Window opacity",{L"窗口不透明度",L"ウィンドウの不透明度",L"창 불투명도",L"Непрозрачность окна",L"Opacidad de ventana",L"Opacité de la fenêtre"}},
{L"Keep window on top",{L"窗口置顶",L"常に手前に表示",L"항상 위에 표시",L"Поверх других окон",L"Mantener encima",L"Toujours au premier plan"}},
{L"Show menu bar icon",{L"显示菜单栏图标",L"メニューバーアイコンを表示",L"메뉴 막대 아이콘 표시",L"Показывать значок меню",L"Mostrar icono de menú",L"Afficher l’icône de menu"}},
{L"Hide tray icon",{L"隐藏托盘图标",L"トレイアイコンを隠す",L"트레이 아이콘 숨기기",L"Скрыть значок в трее",L"Ocultar icono de bandeja",L"Masquer l’icône de notification"}},
{L"Show tray icon",{L"显示托盘图标",L"トレイアイコンを表示",L"트레이 아이콘 표시",L"Показать значок в трее",L"Mostrar icono de bandeja",L"Afficher l’icône de notification"}},
{L"Pair Wi-Fi / LAN",{L"Wi-Fi / 局域网配对",L"Wi-Fi / LAN ペアリング",L"Wi-Fi / LAN 페어링",L"Сопряжение Wi-Fi / LAN",L"Emparejar Wi-Fi / LAN",L"Associer Wi-Fi / LAN"}},
{L"Pair over Wi-Fi / LAN",{L"Wi-Fi / 局域网配对",L"Wi-Fi / LAN ペアリング",L"Wi-Fi / LAN 페어링",L"Сопряжение Wi-Fi / LAN",L"Emparejar Wi-Fi / LAN",L"Associer Wi-Fi / LAN"}},
{L"Allow pairing",{L"允许配对",L"ペアリングを許可",L"페어링 허용",L"Разрешить сопряжение",L"Permitir emparejar",L"Autoriser l’association"}},
{L"Scan devices",{L"扫描设备",L"デバイスを検索",L"기기 검색",L"Поиск устройств",L"Buscar dispositivos",L"Rechercher les appareils"}},
{L"Connect",{L"连接",L"接続",L"연결",L"Подключиться",L"Conectar",L"Connecter"}},
{L"6-digit code",{L"六位数字代码",L"6桁のコード",L"6자리 코드",L"6-значный код",L"Código de 6 dígitos",L"Code à 6 chiffres"}},
{L"Confirm code",{L"确认代码",L"コードを確認",L"코드 확인",L"Подтвердить код",L"Confirmar código",L"Confirmer le code"}},
{L"Forget device",{L"忘记设备",L"デバイスを削除",L"기기 지우기",L"Забыть устройство",L"Olvidar dispositivo",L"Oublier l’appareil"}},
{L"Automatic image/file limit",{L"图片/文件自动传输上限",L"画像・ファイルの自動転送上限",L"이미지/파일 자동 전송 한도",L"Лимит автопередачи файлов",L"Límite automático de imagen/archivo",L"Limite automatique image/fichier"}},
{L"Connected · Live sync",{L"已连接 · 实时同步",L"接続済み・同期中",L"연결됨 · 실시간 동기화",L"Подключено · Синхронизация",L"Conectado · Sincronización",L"Connecté · Synchronisation"}},
{L"Paired · Reconnecting",{L"已配对 · 正在重连",L"ペアリング済み・再接続中",L"페어링됨 · 재연결 중",L"Сопряжено · Переподключение",L"Emparejado · Reconectando",L"Associé · Reconnexion"}},
{L"Export backup",{L"导出备份",L"バックアップを書き出す",L"백업 내보내기",L"Экспорт копии",L"Exportar copia",L"Exporter la sauvegarde"}},
{L"Import backup",{L"导入备份",L"バックアップを読み込む",L"백업 가져오기",L"Импорт копии",L"Importar copia",L"Importer la sauvegarde"}},
{L"Sync now",{L"立即同步",L"今すぐ同期",L"지금 동기화",L"Синхронизировать",L"Sincronizar ahora",L"Synchroniser maintenant"}},
{L"Ready",{L"就绪",L"準備完了",L"준비 완료",L"Готово",L"Listo",L"Prêt"}},
{L"Copied",{L"已复制",L"コピー済み",L"복사됨",L"Скопировано",L"Copiado",L"Copié"}},
{L"Copied to clipboard",{L"已复制",L"コピー済み",L"복사됨",L"Скопировано",L"Copiado",L"Copié"}},
{L"Paused",{L"已暂停",L"一時停止中",L"일시 중지",L"Приостановлено",L"En pausa",L"En pause"}},
{L"Recording",{L"正在记录",L"記録中",L"기록 중",L"Запись",L"Grabando",L"Enregistrement"}},
{L"Paste next",{L"粘贴下一项",L"次を貼り付け",L"다음 붙여넣기",L"Вставить следующее",L"Pegar siguiente",L"Coller le suivant"}},
{L"Clear queue",{L"清空队列",L"キューを消去",L"대기열 지우기",L"Очистить очередь",L"Vaciar cola",L"Vider la file"}},
{L"Clear history",{L"清空历史",L"履歴を消去",L"기록 지우기",L"Очистить историю",L"Borrar historial",L"Effacer l’historique"}},
{L"Open clipboard",{L"打开剪贴板",L"クリップボードを開く",L"클립보드 열기",L"Открыть буфер",L"Abrir portapapeles",L"Ouvrir le presse-papiers"}},
{L"Single click to paste directly",{L"单击直接粘贴",L"クリックで直接貼り付け",L"한 번 클릭해 직접 붙여넣기",L"Вставка одним щелчком",L"Pegar con un clic",L"Coller d’un clic"}},
{L"Plain text",{L"纯文本",L"プレーンテキスト",L"일반 텍스트",L"Простой текст",L"Texto sin formato",L"Texte brut"}},
{L"Paste as plain text",{L"粘贴纯文本",L"プレーンテキストで貼り付け",L"일반 텍스트로 붙여넣기",L"Вставить без форматирования",L"Pegar sin formato",L"Coller sans mise en forme"}},
{L"Add to queue",{L"添加到队列",L"キューに追加",L"대기열에 추가",L"Добавить в очередь",L"Añadir a cola",L"Ajouter à la file"}},
{L"Clear",{L"清除",L"消去",L"지우기",L"Очистить",L"Limpiar",L"Effacer"}},
{L"Open",{L"打开",L"開く",L"열기",L"Открыть",L"Abrir",L"Ouvrir"}},
{L"Remove",{L"移除",L"削除",L"제거",L"Удалить",L"Quitar",L"Retirer"}},
{L"Move up",{L"上移",L"上へ",L"위로",L"Вверх",L"Subir",L"Monter"}},
{L"Move down",{L"下移",L"下へ",L"아래로",L"Вниз",L"Bajar",L"Descendre"}},
{L"Always on top",{L"始终置顶",L"常に手前",L"항상 위에",L"Поверх окон",L"Siempre encima",L"Toujours au premier plan"}},
{L"Minimal",{L"极简",L"ミニマル",L"미니멀",L"Минимализм",L"Minimalista",L"Minimaliste"}},
{L"Mechanical",{L"机械",L"メカニカル",L"기계식",L"Механика",L"Mecánico",L"Mécanique"}},
{L"Digital",{L"数字",L"デジタル",L"디지털",L"Цифровой",L"Digital",L"Numérique"}},
{L"Water",{L"水滴",L"水滴",L"물방울",L"Вода",L"Agua",L"Eau"}},
{L"Bell",{L"铃声",L"ベル",L"벨",L"Колокольчик",L"Campana",L"Cloche"}},
{L"Wood",{L"木头",L"木",L"나무",L"Дерево",L"Madera",L"Bois"}},
{L"Glass",{L"玻璃",L"ガラス",L"유리",L"Стекло",L"Cristal",L"Verre"}},
{L"Bubble",{L"气泡",L"泡",L"거품",L"Пузырь",L"Burbuja",L"Bulle"}},
{L"Soft Piano",{L"柔和钢琴",L"ソフトピアノ",L"부드러운 피아노",L"Мягкое пианино",L"Piano suave",L"Piano doux"}},
{L"Crystal",{L"水晶",L"クリスタル",L"크리스털",L"Кристалл",L"Cristal",L"Cristal"}},
{L"Space",{L"太空",L"宇宙",L"우주",L"Космос",L"Espacio",L"Espace"}},
{L"Zen",{L"禅",L"禅",L"선",L"Дзен",L"Zen",L"Zen"}},
{L"Typewriter",{L"打字机",L"タイプライター",L"타자기",L"Печатная машинка",L"Máquina de escribir",L"Machine à écrire"}},
{L"Camera",{L"相机",L"カメラ",L"카메라",L"Камера",L"Cámara",L"Appareil photo"}},
{L"Bamboo",{L"竹子",L"竹",L"대나무",L"Бамбук",L"Bambú",L"Bambou"}},
{L"System interface sounds",{L"系统界面声音",L"システム操作音",L"시스템 효과음",L"Звуки интерфейса",L"Sonidos de interfaz",L"Sons de l’interface"}},
{L"Disable interface sounds",{L"关闭界面声音",L"操作音を無効化",L"효과음 끄기",L"Отключить звуки",L"Desactivar sonidos",L"Désactiver les sons"}},
{L"Enable again",{L"重新启用",L"再度有効化",L"다시 켜기",L"Включить снова",L"Volver a activar",L"Réactiver"}},
{L"Open Sound settings",{L"打开声音设置",L"サウンド設定を開く",L"소리 설정 열기",L"Открыть настройки звука",L"Abrir ajustes de sonido",L"Ouvrir les paramètres audio"}},
{L"Pin note",{L"置顶",L"先頭に固定",L"상단 고정",L"Закрепить сверху",L"Fijar arriba",L"Épingler en haut"}},
{L"Search clipboard...",{L"搜索剪贴板…",L"クリップボードを検索…",L"클립보드 검색…",L"Поиск в буфере…",L"Buscar en el portapapeles…",L"Rechercher dans le presse-papiers…"}},
{L"Add to serial queue",{L"添加到队列",L"キューに追加",L"대기열에 추가",L"Добавить в очередь",L"Añadir a cola",L"Ajouter à la file"}},
{L"Select multiple to delete",{L"选择多项删除…",L"複数項目を削除…",L"여러 항목 삭제…",L"Выбрать для удаления…",L"Seleccionar varios para eliminar…",L"Sélectionner plusieurs éléments…"}},
{L"Files / folders",{L"文件",L"ファイル",L"파일",L"Файлы",L"Archivos",L"Fichiers"}},
{L"Rich content",{L"富文本",L"リッチテキスト",L"서식 있는 텍스트",L"Форматированный текст",L"Texto enriquecido",L"Texte enrichi"}},
{L"Hide menu bar icon",{L"隐藏托盘图标",L"トレイアイコンを隠す",L"트레이 아이콘 숨기기",L"Скрыть значок в трее",L"Ocultar icono de bandeja",L"Masquer l’icône de notification"}},
{L"Paste text without formatting",{L"粘贴纯文本",L"プレーンテキストで貼り付け",L"일반 텍스트로 붙여넣기",L"Вставить без форматирования",L"Pegar sin formato",L"Coller sans mise en forme"}},
{L"Choose wallpaper…",{L"选择图片…",L"画像を選択…",L"이미지 선택…",L"Выбрать изображение…",L"Elegir imagen…",L"Choisir une image…"}},
{L"Remove wallpaper",{L"移除图片",L"画像を削除",L"이미지 제거",L"Удалить изображение",L"Quitar imagen",L"Supprimer l’image"}}
};for(const auto& row:rows)if(wcscmp(key,row.key)==0)return row.values[uiLanguage-2];return key;}
 if(!vietnamese)return key;
 struct ViLabel {const wchar_t* en,*vi;}; static const ViLabel more[]={
 {L"Settings",L"Cài đặt"},{L"General",L"Chung"},{L"Appearance",L"Giao diện"},{L"Sounds",L"Âm thanh"},{L"Privacy",L"Riêng tư"},{L"Data",L"Dữ liệu"},{L"Done",L"Xong"},{L"Language",L"Ngôn ngữ"},{L"All types",L"Tất cả loại"},{L"Text",L"Văn bản"},{L"Rich text",L"Văn bản định dạng"},{L"Files",L"Tệp"},{L"Other",L"Khác"},{L"Newest",L"Mới nhất"},{L"Oldest",L"Cũ nhất"},{L"Any application",L"Mọi ứng dụng"},{L"Any time",L"Mọi thời điểm"},{L"Today",L"Hôm nay"},{L"Last 7 days",L"7 ngày qua"},{L"All",L"Tất cả"},{L"Preview",L"Xem trước"},{L"Paste",L"Dán"},{L"Rename",L"Đổi tên"},{L"Enable sounds",L"Bật âm thanh"},{L"Sound theme",L"Chủ đề âm thanh"},{L"Sound volume",L"Âm lượng"},{L"Copy sound",L"Âm sao chép"},{L"Paste shortcut sound",L"Âm phím tắt dán"},{L"Direct paste sound",L"Âm dán trực tiếp"},{L"Listen",L"Nghe thử"}};
 for(const auto& v:more)if(wcscmp(key,v.en)==0)return v.vi;
 if(wcscmp(key,L"Search clipboard...")==0)return L"Tìm trong clipboard...";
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
static const wchar_t* local(const wchar_t* vi,const wchar_t* en){return vietnamese?vi:tr(en);}
struct WinPalette {uint32_t canvas,surface,accent;bool light;};
static const wchar_t* paletteNames[]={L"Light",L"Dark",L"AMOLED",L"System",L"Graphite",L"Ocean",L"Forest",L"Lavender",L"Rose",L"Amber",L"UE Violet",L"Midnight",L"Tropical",L"Cyber",L"Cherry",L"Mocha",L"Sand",L"Ivory",L"Glacier",L"Sage",L"Custom"};
static const WinPalette palettes[]={
{0xF3F5F8,0xFFFFFF,0x6254BD,true},{0x15171E,0x242833,0xBA9CFF,false},{0x000000,0x101115,0xB8AEFF,false},{0x15171E,0x242833,0xBA9CFF,false},
{0x1C2024,0x30363D,0xBAC7D7,false},{0x102735,0x163B4C,0x62DDEB,false},{0x142820,0x213B2B,0x8BD9A6,false},{0x26213A,0x3B3156,0xD4BCFF,false},{0x311E2C,0x4C2D40,0xFF9FCD,false},{0x2D241B,0x493829,0xFFCA79,false},{0x211638,0x39235C,0xC39AFF,false},{0x10192F,0x1C2C49,0x83B3FF,false},{0x132F30,0x22504B,0x6EE7C1,false},{0x19192A,0x30234A,0xFA91E8,false},{0x351923,0x502631,0xFF9399,false},{0x2F2521,0x4A3930,0xE9B99D,false},{0xF4EADF,0xFFF9EF,0x93603B,true},{0xF6F3E9,0xFFFCF5,0x7D6943,true},{0xE9F3F8,0xFAFDFF,0x216C91,true},{0xE6EFE6,0xF6FCF4,0x42764F,true}};
static COLORREF rgbhex(uint32_t v){return RGB((v>>16)&255,(v>>8)&255,v&255);}
static DWORD appCustom=RGB(115,81,182);
static COLORREF blendColor(COLORREF a,COLORREF b,double v){return RGB(int(GetRValue(a)*(1-v)+GetRValue(b)*v),int(GetGValue(a)*(1-v)+GetGValue(b)*v),int(GetBValue(a)*(1-v)+GetBValue(b)*v));}
static bool systemLight(){DWORD v=0,n=sizeof(v);HKEY k;if(RegOpenKeyExW(HKEY_CURRENT_USER,L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize",0,KEY_QUERY_VALUE,&k)==ERROR_SUCCESS){RegQueryValueExW(k,L"AppsUseLightTheme",nullptr,nullptr,(BYTE*)&v,&n);RegCloseKey(k);}return v!=0;}
static int paletteIndex(){return theme==3?(systemLight()?0:1):max(0,min(19,theme));}
static bool lightTheme(){return theme!=20&&palettes[paletteIndex()].light;}
static COLORREF baseColor(){return theme==20?blendColor(RGB(12,12,15),appCustom,.22):rgbhex(palettes[paletteIndex()].canvas);}
static COLORREF panelColor(){return theme==20?blendColor(RGB(24,26,31),appCustom,.32):rgbhex(palettes[paletteIndex()].surface);}
static COLORREF inkColor(){return lightTheme()?RGB(32,35,44):RGB(237,239,245);}
static DWORD customAccent=0xFFFFFFFF;
static COLORREF accent(){return customAccent<=0xFFFFFF?customAccent:theme==20?blendColor(appCustom,RGB(255,255,255),.38):rgbhex(palettes[paletteIndex()].accent);}
static COLORREF muted(){return lightTheme()?RGB(92,103,119):RGB(166,171,183);}
#ifndef DWMWA_USE_IMMERSIVE_DARK_MODE
#define DWMWA_USE_IMMERSIVE_DARK_MODE 20
#endif
#ifndef DWMWA_CAPTION_COLOR
#define DWMWA_CAPTION_COLOR 35
#endif
#ifndef DWMWA_TEXT_COLOR
#define DWMWA_TEXT_COLOR 36
#endif
// Keep every native child window on the same palette as the Mac-style main
// surface. This also makes the Windows title bar follow the selected theme.
static void applyWindowChrome(HWND h){
 if(!h)return;
 BOOL dark=lightTheme()?FALSE:TRUE;
 COLORREF caption=baseColor(),text=inkColor();
 DWORD corner=2;DwmSetWindowAttribute(h,33,&corner,sizeof(corner));
 DwmSetWindowAttribute(h,DWMWA_USE_IMMERSIVE_DARK_MODE,&dark,sizeof(dark));
 DwmSetWindowAttribute(h,DWMWA_CAPTION_COLOR,&caption,sizeof(caption));
 DwmSetWindowAttribute(h,DWMWA_TEXT_COLOR,&text,sizeof(text));
}
static COLORREF selectedColor(){return blendColor(panelColor(),accent(),.22);}
static void wallpaperSurface(HDC,RECT,HWND,int=0,int=0);
static bool hasWallpaper();
static void makeFonts(){if(uiFont)return;uiFont=CreateFontW(-14,0,0,0,FW_NORMAL,FALSE,FALSE,FALSE,DEFAULT_CHARSET,OUT_DEFAULT_PRECIS,CLIP_DEFAULT_PRECIS,CLEARTYPE_QUALITY,DEFAULT_PITCH,L"Segoe UI");smallFont=CreateFontW(-11,0,0,0,FW_MEDIUM,FALSE,FALSE,FALSE,DEFAULT_CHARSET,OUT_DEFAULT_PRECIS,CLIP_DEFAULT_PRECIS,CLEARTYPE_QUALITY,DEFAULT_PITCH,L"Segoe UI");titleFont=CreateFontW(-17,0,0,0,FW_SEMIBOLD,FALSE,FALSE,FALSE,DEFAULT_CHARSET,OUT_DEFAULT_PRECIS,CLIP_DEFAULT_PRECIS,CLEARTYPE_QUALITY,DEFAULT_PITCH,L"Segoe UI");rowFont=CreateFontW(-15,0,0,0,FW_MEDIUM,FALSE,FALSE,FALSE,DEFAULT_CHARSET,OUT_DEFAULT_PRECIS,CLIP_DEFAULT_PRECIS,CLEARTYPE_QUALITY,DEFAULT_PITCH,L"Segoe UI");}
static void solid(HDC dc,RECT r,COLORREF c){COLORREF old=SetBkColor(dc,c);ExtTextOutW(dc,0,0,ETO_OPAQUE,&r,nullptr,0,nullptr);SetBkColor(dc,old);}
static void rounded(HDC dc,RECT r,COLORREF c,int rad=12){HBRUSH b=CreateSolidBrush(c);auto ob=SelectObject(dc,b);auto op=SelectObject(dc,GetStockObject(NULL_PEN));RoundRect(dc,r.left,r.top,r.right,r.bottom,rad,rad);SelectObject(dc,op);SelectObject(dc,ob);DeleteObject(b);}
static void alphaRect(HDC dc,RECT r,COLORREF col,BYTE alpha,int rad=10){
 int w=r.right-r.left,h=r.bottom-r.top;if(w<=0||h<=0)return;
 using namespace Gdiplus;
 Graphics g(dc);g.SetSmoothingMode(SmoothingModeHighQuality);g.SetPixelOffsetMode(PixelOffsetModeHighQuality);g.SetCompositingQuality(CompositingQualityHighQuality);
 float x=(float)r.left,y=(float)r.top,wf=(float)w,hf=(float)h; float rf=min((float)rad,min(wf,hf)*0.5f);
 SolidBrush br(Color(alpha,GetRValue(col),GetGValue(col),GetBValue(col)));
 if(rf<=0.5f){g.FillRectangle(&br,x,y,wf,hf);return;} if(fabsf(wf-hf)<0.5f&&rf*2.f>=wf-0.5f){g.FillEllipse(&br,x,y,wf,hf);return;}
 float d=rf*2.f;GraphicsPath p;
 p.AddArc(x,y,d,d,180,90);p.AddArc(x+wf-d,y,d,d,270,90);p.AddArc(x+wf-d,y+hf-d,d,d,0,90);p.AddArc(x,y+hf-d,d,d,90,90);p.CloseFigure();
 g.FillPath(&br,&p);
}
static void fillRoundedG(Gdiplus::Graphics& g,RECT r,COLORREF col,BYTE alpha,int rad=10){
 int w=r.right-r.left,h=r.bottom-r.top;if(w<=0||h<=0)return;
 using namespace Gdiplus;
 float x=(float)r.left,y=(float)r.top,wf=(float)w,hf=(float)h;float rf=min((float)rad,min(wf,hf)*0.5f);
 SolidBrush br(Color(alpha,GetRValue(col),GetGValue(col),GetBValue(col)));
 if(rf<=0.5f){g.FillRectangle(&br,x,y,wf,hf);return;}
 float d=rf*2.f;GraphicsPath p;
 p.AddArc(x,y,d,d,180,90);p.AddArc(x+wf-d,y,d,d,270,90);p.AddArc(x+wf-d,y+hf-d,d,d,0,90);p.AddArc(x,y+hf-d,d,d,90,90);p.CloseFigure();
 g.FillPath(&br,&p);
}
static void strokeRounded(HDC dc,RECT r,COLORREF col,BYTE alpha,float width=1.5f,int rad=10){
 int w=r.right-r.left,h=r.bottom-r.top;if(w<=0||h<=0)return;
 using namespace Gdiplus;
 Graphics g(dc);g.SetSmoothingMode(SmoothingModeHighQuality);g.SetPixelOffsetMode(PixelOffsetModeHighQuality);g.SetCompositingQuality(CompositingQualityHighQuality);
 float x=(float)r.left+0.5f,y=(float)r.top+0.5f,wf=(float)w-1.f,hf=(float)h-1.f; float rf=min((float)rad,min(wf,hf)*0.5f);
 Pen pen(Color(alpha,GetRValue(col),GetGValue(col),GetBValue(col)),width); if(fabsf(wf-hf)<0.5f&&rf*2.f>=wf-0.5f){g.DrawEllipse(&pen,x,y,wf,hf);return;}
 float d=max(1.f,rf*2.f);GraphicsPath p;
 p.AddArc(x,y,d,d,180,90);p.AddArc(x+wf-d,y,d,d,270,90);p.AddArc(x+wf-d,y+hf-d,d,d,0,90);p.AddArc(x,y+hf-d,d,d,90,90);p.CloseFigure();
 g.DrawPath(&pen,&p);
}
static void alphaCircle(HDC dc,int cx,int cy,int rad,COLORREF col,BYTE alpha){
 if(rad<=0)return;
 using namespace Gdiplus;
 Graphics g(dc);g.SetSmoothingMode(SmoothingModeHighQuality);g.SetPixelOffsetMode(PixelOffsetModeHighQuality);g.SetCompositingQuality(CompositingQualityHighQuality);
 SolidBrush br(Color(alpha,GetRValue(col),GetGValue(col),GetBValue(col)));
 g.FillEllipse(&br,(REAL)(cx-rad),(REAL)(cy-rad),(REAL)(rad*2),(REAL)(rad*2));
}
struct DoubleBuf {
 struct Pool { HDC dc=nullptr; HBITMAP bmp=nullptr,old=nullptr; int w=0,h=0; bool busy=false;
  ~Pool(){if(dc){SelectObject(dc,old);DeleteObject(bmp);DeleteDC(dc);}} };
 static Pool& pool(){static thread_local Pool p;return p;}
 HDC target=nullptr,mem=nullptr; HBITMAP bmp=nullptr,old=nullptr; RECT rc{}; int w=0,h=0; bool pooled=false;
 DoubleBuf(HDC dst,RECT r):target(dst),rc(r),w(r.right-r.left),h(r.bottom-r.top){
  if(w<=0||h<=0||uint64_t(w)*h>16000000ULL)return;
  auto& p=pool();
  if(!p.busy){
   if(!p.dc||w>p.w||h>p.h){
    int nw=max(w,p.w),nh=max(h,p.h);
    HDC ndc=CreateCompatibleDC(dst);
    HBITMAP nbmp=ndc?CreateCompatibleBitmap(dst,nw,nh):nullptr;
    if(ndc&&nbmp){
     if(p.dc){SelectObject(p.dc,p.old);DeleteObject(p.bmp);DeleteDC(p.dc);}
     p.dc=ndc;p.bmp=nbmp;p.old=(HBITMAP)SelectObject(ndc,nbmp);p.w=nw;p.h=nh;
    }else{if(ndc)DeleteDC(ndc);}
   }
   if(p.dc&&w<=p.w&&h<=p.h){p.busy=true;pooled=true;mem=p.dc;return;}
  }
  mem=CreateCompatibleDC(dst);
  if(mem){bmp=CreateCompatibleBitmap(dst,w,h);if(bmp)old=(HBITMAP)SelectObject(mem,bmp);else{DeleteDC(mem);mem=nullptr;}}
 }
 HDC dc() const {return mem?mem:target;}
 ~DoubleBuf(){
  if(!mem)return;
  BitBlt(target,rc.left,rc.top,w,h,mem,0,0,SRCCOPY);
  if(pooled){pool().busy=false;}
  else{SelectObject(mem,old);DeleteObject(bmp);DeleteDC(mem);}
 }
};
static void applyDarkScrollbar(HWND h){
 if(!h)return;
 static HMODULE ux=LoadLibraryW(L"uxtheme.dll");
 if(!ux)return;
 using Fn=HRESULT(WINAPI*)(HWND,LPCWSTR,LPCWSTR);
 static auto fn=reinterpret_cast<Fn>(GetProcAddress(ux,"SetWindowTheme"));
 if(fn)fn(h,lightTheme()?L"Explorer":L"DarkMode_Explorer",nullptr);
}
static void textAt(HDC dc,RECT r,const wstring& s,HFONT font,COLORREF color,UINT flags=DT_SINGLELINE|DT_VCENTER|DT_END_ELLIPSIS|DT_NOPREFIX){auto old=SelectObject(dc,font);SetTextColor(dc,color);SetBkMode(dc,TRANSPARENT);DrawTextW(dc,s.c_str(),-1,&r,flags);SelectObject(dc,old);}
static void stroke(HDC dc,int x,int y,int x2,int y2){MoveToEx(dc,x,y,nullptr);LineTo(dc,x2,y2);}
static void glyph(HDC dc,int x,int y,int kind,COLORREF col,bool filled=false,float scale=1.0f){
 // Shared 24x24 vector coordinate system; smooth edges at native display resolution.
 using namespace Gdiplus;
 Graphics g(dc);g.SetSmoothingMode(SmoothingModeHighQuality);g.SetPixelOffsetMode(PixelOffsetModeHighQuality);g.SetCompositingQuality(CompositingQualityHighQuality);
 g.TranslateTransform((REAL)x,(REAL)y);
 if(scale!=1.0f)g.ScaleTransform(scale,scale);
 g.TranslateTransform(-12.f,-12.f);
 Color c(255,GetRValue(col),GetGValue(col),GetBValue(col));Pen p(c,1.65f);p.SetStartCap(LineCapRound);p.SetEndCap(LineCapRound);p.SetLineJoin(LineJoinRound);SolidBrush brush(c);
 auto line=[&](float a,float b,float d,float e){g.DrawLine(&p,a,b,d,e);};
 auto poly=[&](initializer_list<PointF> pts,bool close=false){vector<PointF> v(pts);if(close)g.DrawPolygon(&p,v.data(),(INT)v.size());else g.DrawLines(&p,v.data(),(INT)v.size());};
 auto circle=[&](float a,float b,float r){g.DrawEllipse(&p,a-r,b-r,2*r,2*r);};
 auto dot=[&](float a,float b,float r){g.FillEllipse(&brush,a-r,b-r,2*r,2*r);};
 auto rect=[&](float a,float b,float width,float height,float r){GraphicsPath path;float d=max(0.5f,r*2);path.AddArc(a,b,d,d,180,90);path.AddArc(a+width-d,b,d,d,270,90);path.AddArc(a+width-d,b+height-d,d,d,0,90);path.AddArc(a,b+height-d,d,d,90,90);path.CloseFigure();g.DrawPath(&p,&path);};
 auto frect=[&](float a,float b,float width,float height){g.FillRectangle(&brush,a,b,width,height);};
 switch(kind){
 case 1:rect(8,7,12,14,2);poly({{16,4},{5,4},{4,5},{4,17}});break;
 case 2:rect(5,5,14,16,2);rect(9,3,6,4,1);break;
 case 3:{GraphicsPath eye;eye.AddBezier(3.f,12.f,8.f,4.f,16.f,4.f,21.f,12.f);eye.AddBezier(21.f,12.f,16.f,20.f,8.f,20.f,3.f,12.f);eye.CloseFigure();g.DrawPath(&p,&eye);circle(12,12,3);break;}
 case 4:{PointF pts[]={{12,3},{15,9},{21,10},{16.5f,14.5f},{18,21},{12,18},{6,21},{7.5f,14.5f},{3,10},{9,9}};if(filled)g.FillPolygon(&brush,pts,10);g.DrawPolygon(&p,pts,10);break;}
 case 5:for(float i:{6.f,12.f,18.f}){dot(5,i,1);line(10,i,20,i);}break;
 case 6:{PointF pts[]={{7,4},{17,4},{15,10},{19,14},{19,15},{5,15},{5,14},{9,10}};if(filled)g.FillPolygon(&brush,pts,8);g.DrawPolygon(&p,pts,8);line(12,15,12,21);break;}
 case 7:rect(3,5,18,14,2);line(3,9,21,9);dot(6,7,0.6f);break;
 case 8:circle(12,12,9);line(10,8,10,16);line(14,8,14,16);break;
 case 9:{circle(12,12,3);PointF pts[]={{10,3},{14,3},{15,6},{18,6},{21,9},{19,12},{21,15},{18,18},{15,18},{14,21},{10,21},{9,18},{6,18},{3,15},{5,12},{3,9},{6,6},{9,6}};g.DrawPolygon(&p,pts,18);break;}
 case 10:line(7,7,17,17);line(17,7,7,17);break;
 case 11:line(6,12,18,12);break;
 case 12:for(float i:{5.f,12.f,19.f})dot(i,12,1.4f);break;
 case 13:rect(4,4,16,16,2);line(8,9,16,9);line(8,13,16,13);line(8,17,13,17);break;
 case 14:circle(12,12,8);dot(8,9,1.4f);dot(15,7.5f,1.4f);dot(16,14,1.4f);break;
 case 15:line(4,6,20,6);line(9,3,15,3);poly({{6,6},{7,21},{17,21},{18,6}});line(10,10,10,17);line(14,10,14,17);break;
 case 16:circle(10,10,6);line(14.5f,14.5f,20,20);break;
 case 17:{// Genuine 3-finder QR code glyph matching SF Symbols qrcode
  rect(3.5f,3.5f,6.5f,6.5f,1.2f);frect(5.8f,5.8f,2.0f,2.0f);
  rect(14.f,3.5f,6.5f,6.5f,1.2f);frect(16.2f,5.8f,2.0f,2.0f);
  rect(3.5f,14.f,6.5f,6.5f,1.2f);frect(5.8f,16.2f,2.0f,2.0f);
  frect(13.5f,13.5f,2.4f,2.4f);frect(17.8f,13.5f,2.4f,2.4f);frect(15.6f,16.2f,2.4f,2.4f);frect(13.5f,18.4f,2.4f,2.4f);frect(18.0f,18.4f,2.4f,2.4f);
  break;}
 case 18:rect(3,5,18,14,2);poly({{3,13},{8,13},{10,16},{14,16},{16,13},{21,13}});line(7,9,17,9);break; // tray.full
 case 19:poly({{6,9},{12,15},{18,9}});break; // chevron.down
 case 20:{circle(12,12,9);PointF tri[]={{10,8},{16.5f,12},{10,16}};g.FillPolygon(&brush,tri,3);break;} // play.circle
 case 21:{PointF sp[]={{12,2.5f},{14.2f,9.8f},{21.5f,12},{14.2f,14.2f},{12,21.5f},{9.8f,14.2f},{2.5f,12},{9.8f,9.8f}};g.FillPolygon(&brush,sp,8);break;} // sparkles
 case 22:{g.DrawArc(&p,3.f,5.f,18.f,18.f,225.f,90.f);g.DrawArc(&p,6.5f,9.f,11.f,11.f,225.f,90.f);dot(12,17.5f,1.5f);break;} // wifi
 case 23:{circle(12,12,8.5f);g.DrawEllipse(&p,8.f,3.5f,8.f,17.f);line(3.5f,12,20.5f,12);break;} // globe
 case 24:{line(9,15,15,9);g.DrawArc(&p,4,10,8,8,45,180);g.DrawArc(&p,12,6,8,8,225,180);break;} // link
 case 25:{circle(12,12,8.5f);line(12,7,12,12);line(12,12,15.5f,14);break;} // clock
 case 26:{line(5,9,19,9);poly({{15,5.5f},{19,9},{15,12.5f}});line(19,15,5,15);poly({{9,11.5f},{5,15},{9,18.5f}});break;} // swap
 case 27:{rect(6,6,12,12,2);break;} // stop
 case 28:{Pen pc(c,2.1f);pc.SetStartCap(LineCapRound);pc.SetEndCap(LineCapRound);pc.SetLineJoin(LineJoinRound);PointF pts[]={{5.5f,12.5f},{10.f,17.f},{18.5f,7.5f}};g.DrawLines(&pc,pts,3);break;} // checkmark
 case 29:{g.DrawArc(&p,3,9,8,8,90,180);g.DrawArc(&p,7,5,10,10,180,180);g.DrawArc(&p,13,9,8,8,270,180);line(7,17,17,17);break;} // cloud
 case 30:{rect(3,6,18,12,2);line(3,14,21,14);dot(7,16,0.9f);dot(10,16,0.9f);break;} // drive
 case 31:{g.DrawArc(&p,4,4,16,16,35,280);poly({{16,4},{20,4},{20,8}});break;} // retry
 case 32:{circle(7.8f,12,4.2f);circle(16.2f,12,4.2f);break;} // infinity
 case 33:{rect(3.5f,4.5f,17,15,2);dot(8.5f,9.5f,1.5f);poly({{4.5f,17.5f},{9.5f,12.5f},{13.5f,16.5f},{16.5f,13.5f},{19.5f,17.5f}});break;} // photo
 case 34:{rect(5,3.5f,14,17,2);line(8.5f,9,15.5f,9);line(8.5f,13,15.5f,13);line(8.5f,17,12.5f,17);break;} // doc.text
 case 35:{poly({{3.5f,7.5f},{3.5f,18.5f},{20.5f,18.5f},{20.5f,8.5f},{11.5f,8.5f},{9.5f,6.f},{3.5f,6.f}},true);break;} // folder
 case 36:{rect(7,3,10,18,2);dot(12,18,0.9f);break;} // phone
 case 37:{line(4,7,20,7);line(4,12,20,12);line(4,17,20,17);dot(9,7,2.f);dot(15,12,2.f);dot(10,17,2.f);break;} // sliders
 case 38:{poly({{4,10},{8,10},{13,6},{13,18},{8,14},{4,14}},true);g.DrawArc(&p,13,8,5,8,300,120);g.DrawArc(&p,14,6,8,12,300,120);break;} // speaker
 case 39:{rect(3,6,18,12,2);for(float xx:{6.5f,10.f,13.5f,17.f})dot(xx,10,0.9f);line(7.5f,14.5f,16.5f,14.5f);break;} // keyboard
 case 40:{poly({{12,3},{19,6},{19,12},{12,21},{5,12},{5,6}},true);break;} // shield
 case 41:{circle(12,12,8.5f);dot(12,8.2f,1.f);line(12,11,12,16.5f);break;} // info
 case 42:{g.DrawArc(&p,4,4,16,16,20,140);g.DrawArc(&p,4,4,16,16,200,140);poly({{18,5},{20,9},{16,9}});poly({{6,19},{4,15},{8,15}});break;} // sync arrows
 case 43:{poly({{8,9},{12,5},{16,9}});poly({{8,15},{12,19},{16,15}});break;} // chevron.up.down
 default:break;
 }
}
static LRESULT CALLBACK modernButtonProc(HWND h,UINT m,WPARAM w,LPARAM l,UINT_PTR,DWORD_PTR){
 if(m==WM_ERASEBKGND)return 1;
 if(m==WM_MOUSEMOVE){if(hoveredButton!=h){HWND old=hoveredButton;hoveredButton=h;if(old&&IsWindow(old))InvalidateRect(old,nullptr,FALSE);InvalidateRect(h,nullptr,FALSE);}TRACKMOUSEEVENT t{sizeof(t),TME_LEAVE,h,0};TrackMouseEvent(&t);}
 if(m==WM_MOUSELEAVE||m==WM_NCDESTROY){if(hoveredButton==h)hoveredButton=nullptr;if(m==WM_MOUSELEAVE)InvalidateRect(h,nullptr,FALSE);else RemoveWindowSubclass(h,modernButtonProc,9);}
 return DefSubclassProc(h,m,w,l);
}
static void modernizeButton(HWND h){if(h){SetWindowLongPtrW(h,GWL_STYLE,(GetWindowLongPtrW(h,GWL_STYLE)&~BS_TYPEMASK)|BS_OWNERDRAW);SetWindowSubclass(h,modernButtonProc,9,0);SendMessageW(h,WM_SETFONT,(WPARAM)uiFont,TRUE);}}
static void buttonFace(DRAWITEMSTRUCT* d,const wstring& label,int icon,bool toolbar,bool active,COLORREF bg,COLORREF fg,COLORREF hi,bool useMainBg=false,int badgeCount=-1,bool dropdown=false,bool chromeless=false){
 RECT r=d->rcItem;
 DoubleBuf db(d->hDC,r);
 HDC dc=db.dc();
 RECT lr{0,0,r.right-r.left,r.bottom-r.top};
 if(useMainBg&&d->hwndItem&&GetParent(d->hwndItem)==window)wallpaperSurface(dc,lr,d->hwndItem);
 else solid(dc,lr,bg);
 bool disabled=(d->itemState&ODS_DISABLED)!=0;
 bool hover=!disabled&&(hoveredButton==d->hwndItem),down=!disabled&&((d->itemState&ODS_SELECTED)!=0);
 if(disabled){fg=muted();active=false;}
 bool nav=(d->CtlID>=600&&d->CtlID<=602);
 RECT q=lr;InflateRect(&q,-1,-1);
 BYTE surfAlpha=(useMainBg&&hasWallpaper())?174:255;
 COLORREF elev=blendColor(panelColor(),inkColor(),lightTheme()?0.07:0.13);
 if(dropdown){
  if(hover||down)alphaRect(dc,q,inkColor(),down?28:16,8);
 }else if(chromeless){
  if(hover||down)alphaRect(dc,q,inkColor(),down?36:20,8);
 }else if(nav){
  if(active)alphaRect(dc,q,elev,useMainBg&&hasWallpaper()?220:255,12);
  else alphaRect(dc,q,panelColor(),hover?220:(useMainBg&&hasWallpaper()?148:175),12);
 }else if(toolbar){
  if(down)alphaRect(dc,q,elev,255,10);
  else{
   alphaRect(dc,q,active?elev:panelColor(),disabled?(BYTE)(surfAlpha*55/100):surfAlpha,10);
   if(hover)alphaRect(dc,q,inkColor(),18,10);
  }
 }else if(active){
  alphaRect(dc,q,elev,255,10);
  if(hover||down)alphaRect(dc,q,inkColor(),down?28:16,10);
 }else{
  BYTE softA=(useMainBg&&hasWallpaper())?174:225;
  alphaRect(dc,q,panelColor(),disabled?(BYTE)(softA*55/100):softA,11);
  if(hover||down)alphaRect(dc,q,inkColor(),down?28:16,11);
 }
 if(nav&&icon){
  wstring cntStr=badgeCount>=0?to_wstring(badgeCount):L"";
  auto pre=SelectObject(dc,uiFont);SIZE s1{};GetTextExtentPoint32W(dc,label.c_str(),(int)label.size(),&s1);SelectObject(dc,pre);
  SIZE s2{};if(!cntStr.empty()){auto p2=SelectObject(dc,smallFont);GetTextExtentPoint32W(dc,cntStr.c_str(),(int)cntStr.size(),&s2);SelectObject(dc,p2);}
  int totalW=20+s1.cx+(cntStr.empty()?0:6+s2.cx);
  int sx=max(6,((int)lr.right-totalW)/2);
  COLORREF tfg=inkColor();
  glyph(dc,sx+8,lr.bottom/2,icon,active?tfg:muted(),false,0.78f);
  textAt(dc,{sx+20,0,sx+20+s1.cx+4,lr.bottom},label,uiFont,tfg,DT_LEFT|DT_SINGLELINE|DT_VCENTER|DT_NOPREFIX);
  if(!cntStr.empty())textAt(dc,{sx+20+s1.cx+6,1,lr.right-4,lr.bottom},cntStr,smallFont,muted(),DT_LEFT|DT_SINGLELINE|DT_VCENTER|DT_NOPREFIX);
 }else if(dropdown){
  glyph(dc,12,lr.bottom/2,19,muted(),false,0.58f);
  textAt(dc,{22,0,lr.right-6,lr.bottom},label,smallFont,inkColor(),DT_LEFT|DT_SINGLELINE|DT_VCENTER|DT_END_ELLIPSIS|DT_NOPREFIX);
 }else if(toolbar&&icon&&!label.empty()){
  auto pre=SelectObject(dc,smallFont);SIZE sz{};GetTextExtentPoint32W(dc,label.c_str(),(int)label.size(),&sz);SelectObject(dc,pre);
  int x=max(6,(int)(lr.right-21-sz.cx)/2);
  glyph(dc,x+8,lr.bottom/2,icon,disabled?muted():fg,false,0.82f);
  RECT t{(LONG)(x+20),0,lr.right-5,lr.bottom};textAt(dc,t,label,smallFont,disabled?muted():inkColor(),DT_SINGLELINE|DT_VCENTER|DT_END_ELLIPSIS|DT_NOPREFIX);
 }else{
  if(icon)glyph(dc,lr.right/2,lr.bottom/2,icon,disabled?muted():fg,false,chromeless?0.78f:0.86f);
  if(!label.empty())textAt(dc,lr,label,uiFont,disabled?muted():fg,DT_CENTER|DT_SINGLELINE|DT_VCENTER|DT_END_ELLIPSIS|DT_NOPREFIX);
 }
}

static LRESULT CALLBACK legacyPaletteProc(HWND h,UINT m,WPARAM w,LPARAM l,UINT_PTR,DWORD_PTR){
 if(m==WM_ERASEBKGND&&baseBrush){RECT r{};GetClientRect(h,&r);FillRect((HDC)w,&r,baseBrush);return 1;}
 if(m==WM_CTLCOLORSTATIC||m==WM_CTLCOLORBTN||m==WM_CTLCOLORLISTBOX||m==WM_CTLCOLOREDIT){
  bool surface=m==WM_CTLCOLORLISTBOX||m==WM_CTLCOLOREDIT;HDC dc=(HDC)w;SetTextColor(dc,inkColor());SetBkColor(dc,surface?panelColor():baseColor());auto brush=surface?panelBrush:baseBrush;if(brush)return (LRESULT)brush;
 }
 if(m==WM_DRAWITEM){auto d=(DRAWITEMSTRUCT*)l;if(d&&d->CtlType==ODT_BUTTON){int len=GetWindowTextLengthW(d->hwndItem);wstring label(len+1,0);GetWindowTextW(d->hwndItem,label.data(),len+1);label.resize(len);buttonFace(d,label,0,false,false,baseColor(),inkColor(),selectedColor());return TRUE;}}
 if(m==WM_NCDESTROY)RemoveWindowSubclass(h,legacyPaletteProc,41);
 return DefSubclassProc(h,m,w,l);
}
static BOOL CALLBACK styleLegacyChild(HWND h,LPARAM){wchar_t cls[32]{};GetClassNameW(h,cls,32);if(wcscmp(cls,L"Button")==0){auto type=GetWindowLongPtrW(h,GWL_STYLE)&BS_TYPEMASK;if(type==BS_PUSHBUTTON||type==BS_DEFPUSHBUTTON)modernizeButton(h);}if(uiFont)SendMessageW(h,WM_SETFONT,(WPARAM)uiFont,FALSE);return TRUE;}
static void styleLegacyWindow(HWND h){if(h){applyWindowChrome(h);SetWindowSubclass(h,legacyPaletteProc,41,0);EnumChildWindows(h,styleLegacyChild,0);InvalidateRect(h,nullptr,TRUE);}}
static BOOL CALLBACK repaintOCPWindow(HWND h,LPARAM){wchar_t cls[128]{};GetClassNameW(h,cls,128);if(wcsncmp(cls,L"OCP",3)==0||wcscmp(cls,L"OpenClipboardProWin32")==0){applyWindowChrome(h);RedrawWindow(h,nullptr,nullptr,RDW_INVALIDATE|RDW_ERASE|RDW_ALLCHILDREN);}return TRUE;}

static LRESULT borderHit(HWND h,LPARAM l,int titleHeight){POINT p{(short)LOWORD(l),(short)HIWORD(l)};RECT r;GetWindowRect(h,&r);int b=7;bool left=p.x<r.left+b,right=p.x>=r.right-b,top=p.y<r.top+b,bottom=p.y>=r.bottom-b;
 if(top&&left)return HTTOPLEFT;if(top&&right)return HTTOPRIGHT;if(bottom&&left)return HTBOTTOMLEFT;if(bottom&&right)return HTBOTTOMRIGHT;if(left)return HTLEFT;if(right)return HTRIGHT;if(top)return HTTOP;if(bottom)return HTBOTTOM;
 ScreenToClient(h,&p);HWND child=ChildWindowFromPointEx(h,p,CWP_SKIPINVISIBLE|CWP_SKIPDISABLED);if(p.y<titleHeight&&(child==h||!child))return HTCAPTION;return HTCLIENT;
}
static void migrateLanguageDefault(){
 HKEY k;if(RegCreateKeyExW(HKEY_CURRENT_USER,L"Software\\OpenClipboardPro",0,nullptr,0,KEY_QUERY_VALUE|KEY_SET_VALUE,nullptr,&k,nullptr)!=ERROR_SUCCESS)return;
 DWORD marker=0,n=4,type=0;
 if(RegQueryValueExW(k,L"VietnameseDefaultV1",nullptr,&type,(BYTE*)&marker,&n)!=ERROR_SUCCESS||type!=REG_DWORD||marker!=1){
  DWORD lang=0,legacy=1;n=4;type=0;
  bool valid=RegQueryValueExW(k,L"UILanguage",nullptr,&type,(BYTE*)&lang,&n)==ERROR_SUCCESS&&type==REG_DWORD&&lang<=7;
  if(!valid){n=4;type=0;if(RegQueryValueExW(k,L"Language",nullptr,&type,(BYTE*)&legacy,&n)==ERROR_SUCCESS&&type==REG_DWORD)lang=legacy?0:1;else lang=0;}
  if(lang==1){DWORD vi=0,yes=1;if(RegSetValueExW(k,L"UILanguage",0,REG_DWORD,(BYTE*)&vi,4)!=ERROR_SUCCESS||RegSetValueExW(k,L"Language",0,REG_DWORD,(BYTE*)&yes,4)!=ERROR_SUCCESS){RegCloseKey(k);return;}}
  marker=1;RegSetValueExW(k,L"VietnameseDefaultV1",0,REG_DWORD,(BYTE*)&marker,4);
 }
 RegCloseKey(k);
}
static void migratePasteSoundDefaults(){
 HKEY k; if(RegCreateKeyExW(HKEY_CURRENT_USER,L"Software\\OpenClipboardPro",0,nullptr,0,KEY_QUERY_VALUE|KEY_SET_VALUE,nullptr,&k,nullptr)!=ERROR_SUCCESS)return;
 DWORD marker=0,n=sizeof(marker),type=0;
 if(RegQueryValueExW(k,L"PasteSoundDefaultsV2",nullptr,&type,(BYTE*)&marker,&n)!=ERROR_SUCCESS||type!=REG_DWORD||marker!=1){
  DWORD on=1;if(RegSetValueExW(k,L"SoundPaste",0,REG_DWORD,(BYTE*)&on,sizeof(on))==ERROR_SUCCESS)RegSetValueExW(k,L"PasteSoundDefaultsV2",0,REG_DWORD,(BYTE*)&on,sizeof(on));
 }
 RegCloseKey(k);
}
static void readSoundPrefs(HKEY k){auto read=[&](const wchar_t* name,DWORD fallback){DWORD n=4,v=fallback,type=0;if(RegQueryValueExW(k,name,nullptr,&type,(BYTE*)&v,&n)!=ERROR_SUCCESS||type!=REG_DWORD||n!=4)return fallback;return v;};soundEnabled=read(L"SoundEnabled",1)!=0;soundCopy=read(L"SoundCopy",1)!=0;soundPaste=read(L"SoundPaste",1)!=0;soundDirect=read(L"SoundDirect",1)!=0;soundSelectAll=read(L"SoundSelectAll",1)!=0;soundCut=read(L"SoundCut",1)!=0;soundTheme=(int)min((unsigned)(soundThemeCount-1),(unsigned)read(L"SoundTheme",0));soundVolume=(int)min(100u,(unsigned)read(L"SoundVolume",35));}
static void writeSoundPrefs(HKEY k){auto write=[&](const wchar_t* name,DWORD v){RegSetValueExW(k,name,0,REG_DWORD,(BYTE*)&v,4);};write(L"SoundEnabled",soundEnabled);write(L"SoundCopy",soundCopy);write(L"SoundPaste",soundPaste);write(L"SoundDirect",soundDirect);write(L"SoundSelectAll",soundSelectAll);write(L"SoundCut",soundCut);write(L"SoundTheme",soundTheme);write(L"SoundVolume",soundVolume);}
static void readPrefs(){HKEY k;if(RegOpenKeyExW(HKEY_CURRENT_USER,L"Software\\OpenClipboardPro",0,KEY_READ,&k)==ERROR_SUCCESS){DWORD n=4,v=1;if(RegQueryValueExW(k,L"Language",nullptr,nullptr,(BYTE*)&v,&n)==ERROR_SUCCESS)vietnamese=v!=0;uiLanguage=vietnamese?0:1;n=4;v=0;if(RegQueryValueExW(k,L"UILanguage",nullptr,nullptr,(BYTE*)&v,&n)==ERROR_SUCCESS&&v<=7)uiLanguage=(int)v;vietnamese=uiLanguage==0;n=4;if(RegQueryValueExW(k,L"Theme",nullptr,nullptr,(BYTE*)&v,&n)==ERROR_SUCCESS&&v<=20)theme=v;n=4;v=0;if(RegQueryValueExW(k,L"SingleClickPaste",nullptr,nullptr,(BYTE*)&v,&n)==ERROR_SUCCESS)singleClickPaste=v!=0;readSoundPrefs(k);n=4;v=1;if(RegQueryValueExW(k,L"ShowTrayIcon",nullptr,nullptr,(BYTE*)&v,&n)==ERROR_SUCCESS)showTrayIcon=v!=0;n=4;v=1;if(RegQueryValueExW(k,L"AutomaticUpdates",nullptr,nullptr,(BYTE*)&v,&n)==ERROR_SUCCESS)automaticUpdates=v!=0;n=4;RegQueryValueExW(k,L"CustomAccent",nullptr,nullptr,(BYTE*)&customAccent,&n);n=4;v=5;if(RegQueryValueExW(k,L"LiveLimitMB",nullptr,nullptr,(BYTE*)&v,&n)==ERROR_SUCCESS)liveLimitMB=to_wstring(v);DWORD bytes=0,type=0;if(RegQueryValueExW(k,L"LiveLimitMBText",nullptr,&type,nullptr,&bytes)==ERROR_SUCCESS&&type==REG_SZ&&bytes>=sizeof(wchar_t)&&bytes<=65536){vector<wchar_t> buf(bytes/sizeof(wchar_t)+1,0);if(RegQueryValueExW(k,L"LiveLimitMBText",nullptr,&type,(BYTE*)buf.data(),&bytes)==ERROR_SUCCESS){wstring parsed;if(parseLiveLimit(buf.data(),parsed))liveLimitMB=parsed;}}RegCloseKey(k);}}
static vector<Shortcut> defaultShortcuts(){vector<Shortcut> v={{1,MOD_CONTROL|MOD_ALT,'V',true},{4,MOD_ALT,'C',false},{5,MOD_ALT,'V',false},{6,MOD_ALT,'X',false},{7,MOD_ALT,'A',false},{2,MOD_CONTROL|MOD_ALT,'T',true},{3,MOD_CONTROL|MOD_ALT,'N',true}};for(UINT i=0;i<10;i++){UINT key=i==9?'0':'1'+i;v.push_back({10+i,MOD_CONTROL|MOD_ALT,key,true});v.push_back({20+i,MOD_CONTROL|MOD_ALT|MOD_SHIFT,key,true});}return v;}
static wstring keyName(UINT k){if(k>='A'&&k<='Z'||k>='0'&&k<='9')return wstring(1,(wchar_t)k);if(k>=VK_F1&&k<=VK_F24)return L"F"+to_wstring(k-VK_F1+1);switch(k){case VK_SPACE:return L"Space";case VK_RETURN:return L"Enter";case VK_TAB:return L"Tab";case VK_ESCAPE:return L"Esc";case VK_BACK:return L"Backspace";case VK_DELETE:return L"Delete";case VK_INSERT:return L"Insert";case VK_HOME:return L"Home";case VK_END:return L"End";case VK_PRIOR:return L"Page Up";case VK_NEXT:return L"Page Down";case VK_LEFT:return L"Left";case VK_RIGHT:return L"Right";case VK_UP:return L"Up";case VK_DOWN:return L"Down";case VK_OEM_MINUS:return L"-";case VK_OEM_PLUS:return L"=";case VK_OEM_COMMA:return L",";case VK_OEM_PERIOD:return L".";case VK_OEM_1:return L";";case VK_OEM_2:return L"/";case VK_OEM_3:return L"`";case VK_OEM_4:return L"[";case VK_OEM_5:return L"Backslash";case VK_OEM_6:return L"]";case VK_OEM_7:return L"'";}if(k>=VK_NUMPAD0&&k<=VK_NUMPAD9)return L"Numpad "+to_wstring(k-VK_NUMPAD0);return L"Key "+to_wstring(k);}
static bool validShortcut(const Shortcut& s){if(!s.key||!((s.mods&(MOD_CONTROL|MOD_ALT|MOD_WIN))||(s.key>=VK_F1&&s.key<=VK_F24)))return false;if(s.id==4&&s.mods==MOD_CONTROL&&s.key=='C')return false;if(s.id==5&&s.mods==MOD_CONTROL&&s.key=='V')return false;if(s.id==6&&s.mods==MOD_CONTROL&&s.key=='X')return false;if(s.id==7&&s.mods==MOD_CONTROL&&s.key=='A')return false;return true;}
static wstring shortcutLabel(const Shortcut& s){if(!s.enabled)return L"—";wstring t;if(s.mods&MOD_CONTROL)t+=L"Ctrl+";if(s.mods&MOD_ALT)t+=L"Alt+";if(s.mods&MOD_SHIFT)t+=L"Shift+";if(s.mods&MOD_WIN)t+=L"Win+";return t+keyName(s.key);}
static void loadShortcuts(){shortcuts=defaultShortcuts();HKEY k;if(RegOpenKeyExW(HKEY_CURRENT_USER,L"Software\\OpenClipboardPro",0,KEY_READ,&k)==ERROR_SUCCESS){for(auto& s:shortcuts){DWORD v[3]={},n=sizeof(v),type=0;wstring name=L"Shortcut"+to_wstring(s.id);if(RegQueryValueExW(k,name.c_str(),nullptr,&type,(BYTE*)v,&n)==ERROR_SUCCESS&&type==REG_BINARY&&n==sizeof(v)){Shortcut a{s.id,v[0]&15,v[1],v[2]!=0};if(validShortcut(a)&&a.key<=255)s=a;}}RegCloseKey(k);}}
static void saveShortcuts(){HKEY k;if(RegCreateKeyExW(HKEY_CURRENT_USER,L"Software\\OpenClipboardPro",0,nullptr,0,KEY_SET_VALUE,nullptr,&k,nullptr)==ERROR_SUCCESS){for(const auto& s:shortcuts){DWORD v[3]={s.mods,s.key,s.enabled?1u:0u};wstring name=L"Shortcut"+to_wstring(s.id);RegSetValueExW(k,name.c_str(),0,REG_BINARY,(BYTE*)v,sizeof(v));}RegCloseKey(k);}}
static void suspendShortcuts(){for(const auto& s:shortcuts)UnregisterHotKey(window,s.id);}
static bool registerShortcuts(){suspendShortcuts();bool ok=true;for(const auto& s:shortcuts)if(s.enabled&&!RegisterHotKey(window,s.id,s.mods|MOD_NOREPEAT,s.key))ok=false;return ok;}
static bool applyShortcut(size_t n,Shortcut next){if(n>=shortcuts.size()||!validShortcut(next))return false;for(size_t i=0;i<shortcuts.size();i++)if(i!=n&&next.enabled&&shortcuts[i].enabled&&next.mods==shortcuts[i].mods&&next.key==shortcuts[i].key)return false;auto old=shortcuts[n];UnregisterHotKey(window,old.id);if(next.enabled&&!RegisterHotKey(window,next.id,next.mods|MOD_NOREPEAT,next.key)){if(old.enabled)RegisterHotKey(window,old.id,old.mods|MOD_NOREPEAT,old.key);return false;}shortcuts[n]=next;saveShortcuts();return true;}
static void writePrefs(){HKEY k;if(RegCreateKeyExW(HKEY_CURRENT_USER,L"Software\\OpenClipboardPro",0,nullptr,0,KEY_SET_VALUE,nullptr,&k,nullptr)==ERROR_SUCCESS){DWORD v=vietnamese?1:0;RegSetValueExW(k,L"Language",0,REG_DWORD,(BYTE*)&v,4);v=uiLanguage;RegSetValueExW(k,L"UILanguage",0,REG_DWORD,(BYTE*)&v,4);v=theme;RegSetValueExW(k,L"Theme",0,REG_DWORD,(BYTE*)&v,4);v=singleClickPaste?1:0;RegSetValueExW(k,L"SingleClickPaste",0,REG_DWORD,(BYTE*)&v,4);writeSoundPrefs(k);v=showTrayIcon?1:0;RegSetValueExW(k,L"ShowTrayIcon",0,REG_DWORD,(BYTE*)&v,4);v=automaticUpdates?1:0;RegSetValueExW(k,L"AutomaticUpdates",0,REG_DWORD,(BYTE*)&v,4);RegSetValueExW(k,L"CustomAccent",0,REG_DWORD,(BYTE*)&customAccent,4);RegSetValueExW(k,L"LiveLimitMBText",0,REG_SZ,(const BYTE*)liveLimitMB.c_str(),(DWORD)((liveLimitMB.size()+1)*sizeof(wchar_t)));RegCloseKey(k);}}
static void readVisualPrefs(){HKEY k;if(RegOpenKeyExW(HKEY_CURRENT_USER,L"Software\\OpenClipboardPro",0,KEY_READ,&k)!=ERROR_SUCCESS)return;
 auto num=[&](const wchar_t* key,DWORD fallback){DWORD v=fallback,n=4,type=0;if(RegQueryValueExW(k,key,nullptr,&type,(BYTE*)&v,&n)!=ERROR_SUCCESS||type!=REG_DWORD)return fallback;return v;};
 keepOnTop=num(L"KeepOnTop",0)!=0;plain=num(L"PlainText",0)!=0;appCustom=num(L"AppCustom",appCustom)&0xFFFFFF;
 historyLimit=(int)min(10000u,(unsigned)num(L"HistoryLimit",10000));rowHeight=(int)max(56u,min(118u,(unsigned)num(L"RowHeight",84)));textSize=(int)max(11u,min(20u,(unsigned)num(L"TextSize",15)));windowOpacity=(int)max(60u,min(100u,(unsigned)num(L"WindowOpacity",100)));wallpaperOpacity=(int)min(65u,(unsigned)num(L"WallpaperOpacity",22));
 skipCreativeApps=num(L"SkipCreativeApps",1)!=0;deferCreativeCapture=num(L"DeferCreativeCapture",1)!=0;preserveCreativeVectors=num(L"PreserveCreativeVectors",0)!=0;wchar_t names[2048]{};DWORD n=sizeof(names),type=0;if(RegQueryValueExW(k,L"ExcludedApps",nullptr,&type,(BYTE*)names,&n)==ERROR_SUCCESS&&type==REG_SZ){names[2047]=0;excludedApps=names;}RegCloseKey(k);}
static void writeVisualPrefs(){HKEY k;if(RegCreateKeyExW(HKEY_CURRENT_USER,L"Software\\OpenClipboardPro",0,nullptr,0,KEY_SET_VALUE,nullptr,&k,nullptr)!=ERROR_SUCCESS)return;
 auto num=[&](const wchar_t* key,DWORD v){RegSetValueExW(k,key,0,REG_DWORD,(BYTE*)&v,4);};
 num(L"KeepOnTop",keepOnTop);num(L"PlainText",plain);num(L"AppCustom",appCustom);num(L"HistoryLimit",historyLimit);num(L"RowHeight",rowHeight);num(L"TextSize",textSize);num(L"WindowOpacity",windowOpacity);num(L"WallpaperOpacity",wallpaperOpacity);num(L"SkipCreativeApps",skipCreativeApps);num(L"DeferCreativeCapture",deferCreativeCapture);num(L"PreserveCreativeVectors",preserveCreativeVectors);RegSetValueExW(k,L"ExcludedApps",0,REG_SZ,(const BYTE*)excludedApps.c_str(),(DWORD)((excludedApps.size()+1)*sizeof(wchar_t)));RegCloseKey(k);}
static DWORD sequence=0;
static wstring path;
static volatile LONG storageBusy=0;
static ULONGLONG storageBytes=0;
static bool storageKnown=false;
static const wchar_t* cls=L"OpenClipboardProWin32";
static const vector<wstring> formats={L"text",L"files",L"dibv5",L"dib",L"HTML Format",L"Rich Text Format",L"PNG",L"Portable Document Format",L"AICB",L"Adobe Illustrator"};
static UINT format(const wstring& n){if(n==L"text")return CF_UNICODETEXT;if(n==L"files")return CF_HDROP;if(n==L"dibv5")return CF_DIBV5;if(n==L"dib")return CF_DIB;return RegisterClipboardFormatW(n.c_str());}
static wstring asText(const Bytes& b,size_t maxChars=(size_t)-1){
 size_t total=b.size()/2;if(!total||!maxChars)return {};
 size_t limit=min(total,maxChars);
 wstring s;s.resize(limit);
 memcpy(&s[0],b.data(),limit*2);
 size_t z=s.find(L'\0');
 if(z!=wstring::npos)s.resize(z);
 return s;
}
static size_t clipTextLen(const Clip& c){
 for(const auto& p:c.parts)if(p.name==L"text"){
  size_t total=p.data.size()/2;if(!total)return 0;
  const BYTE* d=p.data.data();
  if(((uintptr_t)d&1)==0){
   const wchar_t* w=reinterpret_cast<const wchar_t*>(d);
   const wchar_t* nul=wmemchr(w,L'\0',total);
   return nul?(size_t)(nul-w):total;
  }
  for(size_t i=0;i<total;i++)if(d[i*2]==0&&d[i*2+1]==0)return i;
  return total;
 }
 return 0;
}
static wstring filesSummaryLabel(const Part& p){
 if(p.data.size()<sizeof(DROPFILES))return tr(L"Files / folders");
 DROPFILES f{};memcpy(&f,p.data.data(),sizeof(f));
 if(f.pFiles>=p.data.size())return tr(L"Files / folders");
 wstring first;int count=0;
 if(f.fWide){
  size_t pos=f.pFiles;
  while(pos+1<p.data.size()){wstring cur;while(pos+1<p.data.size()){wchar_t x=(wchar_t)(p.data[pos]|(p.data[pos+1]<<8));pos+=2;if(!x)break;cur+=x;}if(cur.empty())break;if(count==0)first=cur;count++;}
 }else{
  size_t pos=f.pFiles;
  while(pos<p.data.size()&&p.data[pos]){size_t end=pos;while(end<p.data.size()&&p.data[end])end++;if(count==0){int len=MultiByteToWideChar(CP_ACP,0,(const char*)p.data.data()+pos,(int)(end-pos),nullptr,0);if(len>0){first.resize(len);MultiByteToWideChar(CP_ACP,0,(const char*)p.data.data()+pos,(int)(end-pos),&first[0],len);}}count++;pos=end+1;}
 }
 if(first.empty())return tr(L"Files / folders");
 size_t slash=first.find_last_of(L"\\/");
 wstring name=(slash!=wstring::npos&&slash+1<first.size())?first.substr(slash+1):first;
 if(count>1)name+=L" (+"+to_wstring(count-1)+L")";
 return name;
}
static wstring trimCollapseWs(const wstring& s,size_t maxChars=220){
 wstring out;out.reserve(min(s.size(),maxChars));bool sp=false;
 for(wchar_t ch:s){
  if(ch==L' '||ch==L'\t'||ch==L'\r'||ch==L'\n'||ch==0x00A0){if(!out.empty())sp=true;continue;}
  if(sp){if(out.size()>=maxChars)break;out+=L' ';sp=false;}
  if(out.size()>=maxChars)break;
  out+=ch;
 }
 return out;
}
static wstring extractHtmlSummary(const Bytes& data,size_t maxChars=220){
 if(data.empty())return L"";
 size_t len=min(data.size(),(size_t)131072);
 string raw((const char*)data.data(),len);
 size_t nul=raw.find('\0');if(nul!=string::npos)raw.resize(nul);
 size_t s0=raw.find("<!--StartFragment-->"),s1=raw.find("<!--EndFragment-->");
 if(s0!=string::npos){s0+=20;raw=(s1!=string::npos&&s1>s0)?raw.substr(s0,s1-s0):raw.substr(s0);}
 else{
  size_t b0=raw.find("<body");if(b0==string::npos)b0=raw.find("<BODY");
  if(b0!=string::npos){size_t gt=raw.find('>',b0);if(gt!=string::npos)raw=raw.substr(gt+1);}
 }
 string txt;txt.reserve(min(raw.size(),maxChars*4));
 bool inTag=false,skipBlk=false,hasImg=false;
 string tagName,imgAlt;
 for(size_t i=0;i<raw.size()&&txt.size()<maxChars*4;i++){
  char ch=raw[i];
  if(ch=='<'){
   inTag=true;tagName.clear();
   size_t j=i+1;while(j<raw.size()&&tagName.size()<16&&(isalnum((unsigned char)raw[j])||raw[j]=='/'||raw[j]=='!')){tagName+=(char)tolower((unsigned char)raw[j]);j++;}
   if(tagName=="style"||tagName=="script"||tagName=="head")skipBlk=true;
   else if(tagName=="/style"||tagName=="/script"||tagName=="/head")skipBlk=false;
   else if(tagName=="img"){
    hasImg=true;
    size_t gt=raw.find('>',i);
    if(gt!=string::npos&&imgAlt.empty()){
     string tag=raw.substr(i,gt-i);
     size_t ap=tag.find("alt=\"");
     if(ap!=string::npos){size_t ae=tag.find('"',ap+5);if(ae!=string::npos&&ae>ap+5)imgAlt=tag.substr(ap+5,min((size_t)120,ae-ap-5));}
    }
   }else if(!skipBlk&&(tagName=="br"||tagName=="p"||tagName=="/p"||tagName=="div"||tagName=="/div"||tagName=="li"||tagName=="/tr"||tagName=="td")){
    if(!txt.empty()&&txt.back()!=' ')txt+=' ';
   }
   continue;
  }
  if(inTag){if(ch=='>')inTag=false;continue;}
  if(skipBlk)continue;
  if(ch=='&'){
   size_t semi=raw.find(';',i+1);
   if(semi!=string::npos&&semi-i<=10){
    string ent=raw.substr(i+1,semi-i-1);
    if(ent=="nbsp"){txt+=' ';i=semi;continue;}
    if(ent=="amp"){txt+='&';i=semi;continue;}
    if(ent=="lt"){txt+='<';i=semi;continue;}
    if(ent=="gt"){txt+='>';i=semi;continue;}
    if(ent=="quot"){txt+='"';i=semi;continue;}
    if(ent=="apos"||ent=="#39"){txt+='\'';i=semi;continue;}
   }
  }
  txt+=ch;
 }
 auto toW=[](const string& u){
  if(u.empty())return wstring{};
  int n=MultiByteToWideChar(CP_UTF8,0,u.data(),(int)u.size(),nullptr,0);
  if(n<=0)return wstring{};
  wstring w(n,0);MultiByteToWideChar(CP_UTF8,0,u.data(),(int)u.size(),&w[0],n);return w;
 };
 wstring clean=trimCollapseWs(toW(txt),maxChars);
 if(!clean.empty())return clean;
 if(!imgAlt.empty()){wstring a=trimCollapseWs(toW(imgAlt),maxChars);if(!a.empty())return a;}
 if(hasImg)return tr(L"Image");
 return L"";
}
static wstring extractRtfSummary(const Bytes& data,size_t maxChars=220){
 if(data.empty())return L"";
 size_t len=min(data.size(),(size_t)65536);
 wstring out;out.reserve(maxChars);
 int depth=0,skipDepth=0;
 for(size_t i=0;i<len&&out.size()<maxChars*2;i++){
  unsigned char ch=data[i];
  if(!ch)break;
  if(ch=='{'){depth++;continue;}
  if(ch=='}'){if(skipDepth&&depth<=skipDepth)skipDepth=0;depth=max(0,depth-1);continue;}
  if(skipDepth)continue;
  if(ch=='\\'){
   if(i+1>=len)break;
   unsigned char nx=data[++i];
   if(nx=='\\'||nx=='{'||nx=='}'){out+=(wchar_t)nx;continue;}
   if(nx=='*'){skipDepth=depth;continue;}
   if(nx=='\''&&i+2<len){
    auto hex=[](unsigned char c)->int{if(c>='0'&&c<='9')return c-'0';if(c>='a'&&c<='f')return 10+c-'a';if(c>='A'&&c<='F')return 10+c-'A';return -1;};
    int hi=hex(data[i+1]),lo=hex(data[i+2]);
    if(hi>=0&&lo>=0){unsigned char b=(unsigned char)((hi<<4)|lo);if(b>=32)out+=(wchar_t)b;i+=2;}
    continue;
   }
   string word;while(i<len&&isalpha(data[i])&&word.size()<24){word+=(char)data[i++];}
   bool neg=false;long num=0;bool hasNum=false;
   if(i<len&&(data[i]=='-'||isdigit(data[i]))){hasNum=true;if(data[i]=='-'){neg=true;i++;}while(i<len&&isdigit(data[i])){num=num*10+(data[i++]-'0');}if(neg)num=-num;}
   if(i<len&&data[i]==' ')i++;
   i--;
   if(word=="fonttbl"||word=="colortbl"||word=="stylesheet"||word=="info"||word=="pict"||word=="object"||word=="header"||word=="footer"){skipDepth=depth;continue;}
   if(word=="par"||word=="line"||word=="tab"){out+=L' ';continue;}
   if(word=="u"&&hasNum){int code=(int)num;if(code<0)code+=65536;if(code>=32&&code<65536)out+=(wchar_t)code;if(i+1<len&&data[i+1]=='?')i++;continue;}
   continue;
  }
  if(ch=='\r'||ch=='\n')continue;
  if(ch>=32&&ch<127)out+=(wchar_t)ch;
 }
 return trimCollapseWs(out,maxChars);
}
static wstring extractRichSummary(const Clip& c,size_t maxChars=220){
 for(const auto& p:c.parts)if(p.name==L"HTML Format"){auto t=extractHtmlSummary(p.data,maxChars);if(!t.empty())return t;}
 for(const auto& p:c.parts)if(p.name==L"Rich Text Format"){auto t=extractRtfSummary(p.data,maxChars);if(!t.empty())return t;}
 return L"";
}
static wstring label(const Clip& c){for(const auto& p:c.parts)if(p.name==L"text"){auto t=trimCollapseWs(asText(p.data),4096);if(!t.empty())return asText(p.data);}for(const auto& p:c.parts)if(p.name==L"files")return filesSummaryLabel(p);for(const auto& p:c.parts)if(p.name==L"dib"||p.name==L"dibv5"||p.name==L"PNG")return tr(L"Image");auto r=extractRichSummary(c,220);if(!r.empty())return r;return tr(L"Rich content");}
static wstring labelPreview(const Clip& c,size_t maxChars=220){for(const auto& p:c.parts)if(p.name==L"text"){auto t=trimCollapseWs(asText(p.data,maxChars*2),maxChars);if(!t.empty())return t;}for(const auto& p:c.parts)if(p.name==L"files")return filesSummaryLabel(p);for(const auto& p:c.parts)if(p.name==L"dib"||p.name==L"dibv5"||p.name==L"PNG")return tr(L"Image");auto r=extractRichSummary(c,maxChars);if(!r.empty())return r;return tr(L"Rich content");}
static wstring displayLabel(const Clip& c){return c.title.empty()?label(c):c.title;}
static wstring displayLabelPreview(const Clip& c,size_t maxChars=220){return c.title.empty()?labelPreview(c,maxChars):c.title;}
static int kindOf(const Clip& c){bool text=false,rich=false,image=false,files=false;for(const auto& p:c.parts){text|=p.name==L"text";rich|=p.name==L"HTML Format"||p.name==L"Rich Text Format";image|=p.name==L"PNG"||p.name==L"dib"||p.name==L"dibv5";files|=p.name==L"files";}return files?4:image?3:rich?2:text?1:5;}
static bool dateMatches(const Clip& c){if(!dateFilter)return true;if(!c.captured)return false;uint64_t now=nowStamp();if(dateFilter==2)return c.captured<=now&&now-c.captured<=7ULL*86400*10000000;FILETIME f{(DWORD)c.captured,(DWORD)(c.captured>>32)},local{},n{(DWORD)now,(DWORD)(now>>32)},localNow{};SYSTEMTIME a{},b{};return FileTimeToLocalFileTime(&f,&local)&&FileTimeToLocalFileTime(&n,&localNow)&&FileTimeToSystemTime(&local,&a)&&FileTimeToSystemTime(&localNow,&b)&&a.wYear==b.wYear&&a.wMonth==b.wMonth&&a.wDay==b.wDay;}
static wstring clipTime(const Clip& c){if(!c.captured)return L"";FILETIME f{(DWORD)c.captured,(DWORD)(c.captured>>32)},local{};SYSTEMTIME a{};if(!FileTimeToLocalFileTime(&f,&local)||!FileTimeToSystemTime(&local,&a))return L"";wchar_t time[40]{};swprintf(time,40,L"%02u/%02u  %02u:%02u",a.wDay,a.wMonth,a.wHour,a.wMinute);return time;}
static wstring relativeAge(const Clip& c){
 if(!c.captured)return L"";
 uint64_t now=nowStamp();
 if(c.captured>=now)return vietnamese?L"Vừa xong":L"Just now";
 uint64_t mins=(now-c.captured)/(60ULL*10000000ULL);
 if(mins==0)return vietnamese?L"Vừa xong":L"Just now";
 if(mins<60)return to_wstring(mins)+(vietnamese?L" phút":L"m");
 uint64_t hrs=mins/60;
 if(hrs<24)return to_wstring(hrs)+(vietnamese?L" giờ":L"h");
 return to_wstring(hrs/24)+(vietnamese?L" ngày":L"d");
}
static wstring lower(wstring s){if(!s.empty())CharLowerBuffW(&s[0],(DWORD)s.size());return s;}

static wstring searchNormalize(wstring s){
 s=lower(s);
 const wchar_t* groups[]={L"àáảãạăằắẳẵặâầấẩẫậ",L"èéẻẽẹêềếểễệ",L"ìíỉĩị",L"òóỏõọôồốổỗộơờớởỡợ",L"ùúủũụưừứửữự",L"ỳýỷỹỵ",L"đ"};
 const wchar_t* repl=L"aeiouyd";
 wstring out;for(auto ch:s){if(ch>=0x300&&ch<=0x36f)continue;for(int i=0;i<7;i++)if(wcschr(groups[i],ch)){ch=repl[i];break;}out+=ch;}return out;
}
static vector<wstring> searchWords(const wstring& s){vector<wstring> a;wstring t;for(auto ch:s){if(iswalnum(ch))t+=ch;else if(!t.empty()){a.push_back(t);t.clear();}}if(!t.empty())a.push_back(t);return a;}
static bool searchNear(const wstring& a,const wstring& b){int n=(int)a.size(),m=(int)b.size(),limit=n>=7?2:1;if(n<3||n>40||abs(n-m)>limit)return false;vector<int> prev(m+1),older,row(m+1);for(int j=0;j<=m;j++)prev[j]=j;older=prev;for(int i=1;i<=n;i++){row[0]=i;for(int j=1;j<=m;j++){row[j]=min({prev[j]+1,row[j-1]+1,prev[j-1]+(a[i-1]!=b[j-1])});if(i>1&&j>1&&a[i-1]==b[j-2]&&a[i-2]==b[j-1])row[j]=min(row[j],older[j-2]+1);}older=prev;prev=row;}return prev[m]<=limit;}
static int searchScore(const wstring& q,const wstring& value){if(q.empty())return 0;auto h=searchNormalize(value);if(h.find(q)!=wstring::npos)return 0;auto qs=searchWords(q),ws=searchWords(h.substr(0,24000));if(qs.empty()||qs.size()>12)return -1;if(ws.size()>1500)ws.resize(1500);int score=1;for(const auto& t:qs){if(h.find(t)!=wstring::npos)continue;if(none_of(ws.begin(),ws.end(),[&](const wstring& word){return searchNear(t,word);}))return -1;score+=2;}return score;}

static void put(Bytes& b,uint32_t n){BYTE t[4]={(BYTE)n,(BYTE)(n>>8),(BYTE)(n>>16),(BYTE)(n>>24)};b.insert(b.end(),t,t+4);}
static void putBytes(Bytes& b,const Bytes& d){put(b,(uint32_t)d.size());b.insert(b.end(),d.begin(),d.end());}
static void putText(Bytes& b,const wstring& s){size_t bytes=s.size()*sizeof(wchar_t);put(b,(uint32_t)bytes);if(bytes){const BYTE* p=(const BYTE*)s.data();b.insert(b.end(),p,p+bytes);}}
static size_t estimatedEncodedSize(const vector<Clip>& h){
 size_t sz=8;
 for(const auto& c:h){
  sz+=28+c.source.size()*2+c.title.size()*2;
  for(const auto& p:c.parts)sz+=8+p.name.size()*2+p.data.size();
 }
 return sz;
}
struct Reader{const Bytes& b;size_t i=0;bool ok=true;uint32_t num(){if(i>b.size()||b.size()-i<4){ok=false;return 0;}uint32_t n=0;memcpy(&n,b.data()+i,4);i+=4;return n;}Bytes data(size_t max){size_t n=num();if(!ok||n>max||i>b.size()||n>b.size()-i){ok=false;return {};}Bytes d(b.begin()+i,b.begin()+i+n);i+=n;return d;}wstring text(){return asText(data(65536));}};
static Bytes encode(const vector<Clip>& h){Bytes b;b.reserve(estimatedEncodedSize(h));put(b,0x3343504f);put(b,(uint32_t)h.size());for(auto& c:h){put(b,c.fav);put(b,c.pin);putText(b,c.source);putText(b,c.title);put(b,(uint32_t)c.captured);put(b,(uint32_t)(c.captured>>32));put(b,(uint32_t)c.parts.size());for(auto& p:c.parts){putText(b,p.name);putBytes(b,p.data);}}return b;}
static bool decode(const Bytes& b,vector<Clip>& h){Reader r{b};uint32_t magic=r.num();if(magic!=0x3143504f&&magic!=0x3243504f&&magic!=0x3343504f)return false;size_t n=r.num();if(!r.ok||n>10000)return false;vector<Clip> tmp;tmp.reserve(n);for(size_t i=0;i<n;i++){Clip c;c.fav=r.num()!=0;if(magic!=0x3143504f)c.pin=r.num();c.source=r.text();if(magic==0x3343504f){c.title=r.text();uint64_t lo=r.num(),hi=r.num();c.captured=lo|(hi<<32);}c.uid=makeUUID();c.updated=c.captured?c.captured:nowStamp();size_t k=r.num();if(!r.ok||!k||k>formats.size())return false;c.parts.reserve(k);for(size_t j=0;j<k;j++){Part p;p.name=r.text();if(find(formats.begin(),formats.end(),p.name)==formats.end())return false;p.data=r.data(partCap);if(!r.ok||p.data.empty())return false;c.parts.push_back(move(p));}tmp.push_back(move(c));}if(!r.ok||r.i!=b.size())return false;h.swap(tmp);return true;}
static bool dpapiCrypt(const Bytes& b,Bytes& out,bool enc){DATA_BLOB a{(DWORD)b.size(),const_cast<BYTE*>(b.data())},z{};BOOL ok=enc?CryptProtectData(&a,L"Open Clipboard Pro",nullptr,nullptr,nullptr,CRYPTPROTECT_UI_FORBIDDEN,&z):CryptUnprotectData(&a,nullptr,nullptr,nullptr,nullptr,CRYPTPROTECT_UI_FORBIDDEN,&z);if(!ok)return false;out.assign(z.pbData,z.pbData+z.cbData);LocalFree(z.pbData);return true;}
static bool aesGcmCrypt(const BYTE key[32],const BYTE nonce[12],const BYTE* aad,ULONG aadLen,const BYTE* in,ULONG inLen,Bytes& out,BYTE tag[16],bool enc){
 BCRYPT_ALG_HANDLE alg=nullptr;BCRYPT_KEY_HANDLE hKey=nullptr;DWORD objLen=0,got=0;bool ok=false;
 if(BCryptOpenAlgorithmProvider(&alg,BCRYPT_AES_ALGORITHM,nullptr,0)>=0){
  if(BCryptSetProperty(alg,BCRYPT_CHAINING_MODE,(PUCHAR)BCRYPT_CHAIN_MODE_GCM,sizeof(BCRYPT_CHAIN_MODE_GCM),0)>=0&&BCryptGetProperty(alg,BCRYPT_OBJECT_LENGTH,(PUCHAR)&objLen,sizeof(objLen),&got,0)>=0&&objLen>0&&objLen<1024*1024){
   Bytes obj(objLen);BYTE kcopy[32];memcpy(kcopy,key,32);
   if(BCryptGenerateSymmetricKey(alg,&hKey,obj.data(),objLen,kcopy,32,0)>=0){
    out.resize(inLen);
    BCRYPT_AUTHENTICATED_CIPHER_MODE_INFO info;BCRYPT_INIT_AUTH_MODE_INFO(info);
    info.pbNonce=const_cast<BYTE*>(nonce);info.cbNonce=12;info.pbAuthData=const_cast<BYTE*>(aad);info.cbAuthData=aadLen;info.pbTag=tag;info.cbTag=16;
    NTSTATUS rc=enc?BCryptEncrypt(hKey,const_cast<BYTE*>(in),inLen,&info,nullptr,0,out.data(),inLen,&got,0):BCryptDecrypt(hKey,const_cast<BYTE*>(in),inLen,&info,nullptr,0,out.data(),inLen,&got,0);
    ok=(rc>=0&&got==inLen);
   }
   SecureZeroMemory(kcopy,sizeof(kcopy));
  }
 }
 if(hKey)BCryptDestroyKey(hKey);
 if(alg)BCryptCloseAlgorithmProvider(alg,0);
 if(!ok)out.clear();
 return ok;
}
static bool isFastEnvelope(const BYTE* p,size_t n){return n>=36&&p[0]=='O'&&p[1]=='C'&&p[2]=='P'&&p[3]=='K';}
static bool crypt(const Bytes& b,Bytes& out,bool enc){
 static const BYTE magic[4]={'O','C','P','K'};
 if(enc){
  BYTE key[32]{},nonce[12]{},tag[16]{};
  if(BCryptGenRandom(nullptr,key,32,BCRYPT_USE_SYSTEM_PREFERRED_RNG)<0||BCryptGenRandom(nullptr,nonce,12,BCRYPT_USE_SYSTEM_PREFERRED_RNG)<0)return false;
  Bytes keyVec(key,key+32),wrapped;
  bool wk=dpapiCrypt(keyVec,wrapped,true);
  SecureZeroMemory(keyVec.data(),keyVec.size());
  if(!wk||wrapped.empty()||wrapped.size()>65536){SecureZeroMemory(key,32);return false;}
  Bytes ct;
  bool ok=aesGcmCrypt(key,nonce,magic,4,b.data(),(ULONG)b.size(),ct,tag,true);
  SecureZeroMemory(key,32);
  if(!ok)return false;
  uint32_t wl=(uint32_t)wrapped.size();
  out.clear();out.reserve(8+wl+12+16+ct.size());
  out.insert(out.end(),magic,magic+4);
  BYTE lb[4]={(BYTE)wl,(BYTE)(wl>>8),(BYTE)(wl>>16),(BYTE)(wl>>24)};
  out.insert(out.end(),lb,lb+4);
  out.insert(out.end(),wrapped.begin(),wrapped.end());
  out.insert(out.end(),nonce,nonce+12);
  out.insert(out.end(),tag,tag+16);
  out.insert(out.end(),ct.begin(),ct.end());
  return true;
 }
 if(isFastEnvelope(b.data(),b.size())){
  uint32_t wl=(uint32_t)b[4]|((uint32_t)b[5]<<8)|((uint32_t)b[6]<<16)|((uint32_t)b[7]<<24);
  if(wl==0||wl>65536||8+(size_t)wl+28>b.size())return false;
  Bytes wrapped(b.begin()+8,b.begin()+8+wl),keyVec;
  if(!dpapiCrypt(wrapped,keyVec,false)||keyVec.size()!=32){if(!keyVec.empty())SecureZeroMemory(keyVec.data(),keyVec.size());return false;}
  BYTE nonce[12],tag[16];
  size_t off=8+wl;memcpy(nonce,b.data()+off,12);memcpy(tag,b.data()+off+12,16);
  size_t ctOff=off+28,ctLen=b.size()-ctOff;
  bool ok=aesGcmCrypt(keyVec.data(),nonce,magic,4,b.data()+ctOff,(ULONG)ctLen,out,tag,false);
  SecureZeroMemory(keyVec.data(),keyVec.size());
  return ok;
 }
 return dpapiCrypt(b,out,false);
}
static bool writeEncrypted(const wstring& dest,const Bytes& b){if(dest.empty())return false;Bytes cipher;if(b.size()>cap||!crypt(b,cipher,true))return false;wstring tmp=dest+L".tmp";HANDLE h=CreateFileW(tmp.c_str(),GENERIC_WRITE,0,nullptr,CREATE_ALWAYS,FILE_ATTRIBUTE_NORMAL,nullptr);if(h==INVALID_HANDLE_VALUE)return false;DWORD n=0;BOOL ok=WriteFile(h,cipher.data(),(DWORD)cipher.size(),&n,nullptr)&&n==cipher.size()&&FlushFileBuffers(h);CloseHandle(h);if(ok)ok=MoveFileExW(tmp.c_str(),dest.c_str(),MOVEFILE_REPLACE_EXISTING|MOVEFILE_WRITE_THROUGH);if(!ok)DeleteFileW(tmp.c_str());return ok;}
static vector<Bytes> liveOutbox;
static wstring liveOutboxPath(){return path.empty()?L"":path.substr(0,path.find_last_of(L"\\")+1)+L"lan-outbox.dat";}
static bool syncRead(const wstring&,size_t,Bytes&);
static Bytes encodeLiveOutbox(){Bytes b;put(b,0x314f434f);put(b,(uint32_t)liveOutbox.size());for(const auto& p:liveOutbox)putBytes(b,p);return b;}
static void loadLiveOutbox(){liveOutbox.clear();Bytes cipher,data;if(!syncRead(liveOutboxPath(),cap+1024*1024,cipher)||!crypt(cipher,data,false))return;Reader r{data};if(r.num()!=0x314f434f)return;auto n=r.num();if(!r.ok||n>32)return;vector<Bytes> loaded;for(uint32_t i=0;i<n;i++){auto p=r.data(cap);if(!r.ok||p.empty()||p.size()>size_t(ocp_live_receive_limit())+65536)return;loaded.push_back(move(p));}if(r.ok&&r.i==data.size())liveOutbox.swap(loaded);}
static void saveLiveOutbox(){if(liveOutbox.empty()){DeleteFileW(liveOutboxPath().c_str());return;}writeEncrypted(liveOutboxPath(),encodeLiveOutbox());}
static bool queueLive(const Bytes& b){size_t used=8;for(const auto& p:liveOutbox)used+=4+p.size();if(b.empty()||b.size()>size_t(ocp_live_receive_limit())+65536||liveOutbox.size()>=32||used>cap-4||b.size()>cap-4-used)return false;liveOutbox.push_back(b);saveLiveOutbox();return true;}
static void flushLive();
static mutex gSaveMutex;
static condition_variable gSaveCV;
static Bytes gPendingSaveBytes;
static wstring gPendingSavePath;
static bool gHasPendingSave=false,gSaveQuit=false;
static HANDLE gSaveThread=nullptr;
static DWORD WINAPI saveWorkerThread(void*){
 for(;;){
  Bytes payload;wstring dest;
  {
   unique_lock<mutex> lk(gSaveMutex);
   gSaveCV.wait(lk,[]{return gHasPendingSave||gSaveQuit;});
   if(!gHasPendingSave&&gSaveQuit)break;
   payload.swap(gPendingSaveBytes);
   dest=gPendingSavePath;
   gHasPendingSave=false;
  }
  if(!dest.empty()&&!payload.empty())writeEncrypted(dest,payload);
 }
 return 0;
}
static void flushPendingSave(bool shutdown=false){
 if(shutdown){
  {lock_guard<mutex> lk(gSaveMutex);gSaveQuit=true;}
  gSaveCV.notify_all();
  if(gSaveThread){WaitForSingleObject(gSaveThread,15000);CloseHandle(gSaveThread);gSaveThread=nullptr;}
 }
}
static bool save(){
 if(!historyReadable||historyLoading||path.empty())return false;
 if(estimatedEncodedSize(history)>cap)return false;
 Bytes payload=encode(history);
 if(payload.size()>cap)return false;
 {
  lock_guard<mutex> lk(gSaveMutex);
  if(gSaveQuit)return writeEncrypted(path,payload);
  gPendingSavePath=path;
  gPendingSaveBytes.swap(payload);
  gHasPendingSave=true;
  if(!gSaveThread)gSaveThread=CreateThread(nullptr,0,saveWorkerThread,nullptr,0,nullptr);
 }
 gSaveCV.notify_one();
 return true;
}
static wstring notesPath(){return path.empty()?L"":path.substr(0,path.find_last_of(L"\\")+1)+L"notes.dat";}
static Bytes encodeNotes(const vector<Note>& items){Bytes b;put(b,0x314e434f);put(b,(uint32_t)items.size());for(const auto& n:items){put(b,n.id);put(b,n.floating);put(b,n.visible);put(b,n.color);put(b,(uint32_t)n.rect.left);put(b,(uint32_t)n.rect.top);put(b,(uint32_t)n.rect.right);put(b,(uint32_t)n.rect.bottom);putText(b,n.title);putBytes(b,encode({n.content}));}return b;}
static bool decodeNotes(const Bytes& b,vector<Note>& out){Reader r{b};if(r.num()!=0x314e434f)return false;size_t count=r.num();if(!r.ok||count>200)return false;vector<Note> temp;for(size_t i=0;i<count;i++){Note n;n.id=r.num();n.floating=r.num()!=0;n.visible=r.num()!=0;n.color=r.num();n.rect.left=(LONG)r.num();n.rect.top=(LONG)r.num();n.rect.right=(LONG)r.num();n.rect.bottom=(LONG)r.num();n.title=r.text();auto d=r.data(cap);vector<Clip> v;if(!r.ok||!n.id||n.color>5||any_of(temp.begin(),temp.end(),[&](const Note& old){return old.id==n.id;})||!decode(d,v)||v.size()!=1)return false;n.content=move(v[0]);temp.push_back(move(n));}if(!r.ok||r.i!=b.size())return false;out.swap(temp);return true;}
static bool saveNotes(){if(!notesReadable)return false;bool ok=writeEncrypted(notesPath(),encodeNotes(notes));if(!ok&&status)SetWindowTextW(status,tr(L"Could not save notes"));return ok;}
static void loadNotes(){auto p=notesPath();if(p.empty())return;HANDLE h=CreateFileW(p.c_str(),GENERIC_READ,FILE_SHARE_READ,nullptr,OPEN_EXISTING,FILE_ATTRIBUTE_NORMAL,nullptr);if(h==INVALID_HANDLE_VALUE){if(GetLastError()!=ERROR_FILE_NOT_FOUND)notesReadable=false;return;}DWORD n=GetFileSize(h,nullptr);if(!n||n>cap+1024*1024){CloseHandle(h);notesReadable=false;return;}Bytes b(n),d;DWORD actual=0;BOOL ok=ReadFile(h,b.data(),n,&actual,nullptr);CloseHandle(h);notesReadable=ok&&actual==n&&crypt(b,d,false)&&decodeNotes(d,notes);for(const auto& note:notes)noteCounter=max(noteCounter,note.id);}
struct HistoryLoadJob{HWND hwnd;wstring path;};
struct HistoryLoadResult{bool readable=false,migratedFromLegacy=false;vector<Clip> clips;uint32_t maxPin=0;};
static DWORD WINAPI historyLoadWorker(void* p){
 unique_ptr<HistoryLoadJob> job((HistoryLoadJob*)p);
 auto* res=new HistoryLoadResult();
 HANDLE h=CreateFileW(job->path.c_str(),GENERIC_READ,FILE_SHARE_READ,nullptr,OPEN_EXISTING,FILE_ATTRIBUTE_NORMAL,nullptr);
 if(h!=INVALID_HANDLE_VALUE){
  DWORD n=GetFileSize(h,nullptr);
  if(n>0&&n<=cap+1024*1024){
   Bytes b(n),d;DWORD actual=0;BOOL ok=ReadFile(h,b.data(),n,&actual,nullptr);
   CloseHandle(h);
   res->migratedFromLegacy=ok&&actual==n&&!isFastEnvelope(b.data(),b.size());
   res->readable=ok&&actual==n&&crypt(b,d,false)&&decode(d,res->clips);
   if(res->readable){for(const auto& c:res->clips)res->maxPin=max(res->maxPin,c.pin);}
  }else CloseHandle(h);
 }
 if(!job->hwnd||!PostMessageW(job->hwnd,WM_APP+28,0,(LPARAM)res))delete res;
 return 0;
}
static void load(){
 wchar_t p[MAX_PATH];if(FAILED(SHGetFolderPathW(nullptr,CSIDL_LOCAL_APPDATA|CSIDL_FLAG_CREATE,nullptr,SHGFP_TYPE_CURRENT,p))){historyReadable=false;return;}
 wstring dir=wstring(p)+L"\\OpenClipboardPro";
 wchar_t ci[16]{},testDir[32768]{};DWORD nci=GetEnvironmentVariableW(L"GITHUB_ACTIONS",ci,16);
 if(nci==4&&wcscmp(ci,L"true")==0){DWORD nd=GetEnvironmentVariableW(L"OCP_CI_DATA_DIR",testDir,32768);if(nd>0&&nd<32768)dir=testDir;}
 if(!CreateDirectoryW(dir.c_str(),nullptr)&&GetLastError()!=ERROR_ALREADY_EXISTS){historyReadable=false;return;}
 path=dir+L"\\history.dat";
 loadLiveOutbox();
 HANDLE h=CreateFileW(path.c_str(),GENERIC_READ,FILE_SHARE_READ,nullptr,OPEN_EXISTING,FILE_ATTRIBUTE_NORMAL,nullptr);
 if(h==INVALID_HANDLE_VALUE){if(GetLastError()!=ERROR_FILE_NOT_FOUND)historyReadable=false;return;}
 DWORD n=GetFileSize(h,nullptr);if(!n||n>cap+1024*1024){CloseHandle(h);historyReadable=false;return;}
 BYTE hdr[4]{};DWORD hgot=0;bool fastHdr=(ReadFile(h,hdr,4,&hgot,nullptr)&&hgot==4&&hdr[0]=='O'&&hdr[1]=='C'&&hdr[2]=='P'&&hdr[3]=='K');
 SetFilePointer(h,0,nullptr,FILE_BEGIN);
 if(!fastHdr&&n>=4*1024*1024&&window){
  CloseHandle(h);
  historyLoading=true;
  auto* job=new HistoryLoadJob{window,path};
  if(QueueUserWorkItem(historyLoadWorker,job,WT_EXECUTELONGFUNCTION))return;
  delete job;
  historyLoading=false;
  h=CreateFileW(path.c_str(),GENERIC_READ,FILE_SHARE_READ,nullptr,OPEN_EXISTING,FILE_ATTRIBUTE_NORMAL,nullptr);
  if(h==INVALID_HANDLE_VALUE){historyReadable=false;return;}
 }
 Bytes b(n),d;DWORD actual=0;BOOL ok=ReadFile(h,b.data(),n,&actual,nullptr);CloseHandle(h);
 historyReadable=ok&&actual==n&&crypt(b,d,false)&&decode(d,history);
 if(historyReadable){for(const auto& c:history)pinCounter=max(pinCounter,c.pin);if(!fastHdr&&n>=512*1024)save();}
}
static bool equal(const Clip& a,const Clip& b){if(a.parts.size()!=b.parts.size())return false;for(size_t i=0;i<a.parts.size();i++)if(a.parts[i].name!=b.parts[i].name||a.parts[i].data!=b.parts[i].data)return false;return true;}
static wstring input(HWND h){int n=GetWindowTextLengthW(h);wstring s(n+1,0);GetWindowTextW(h,&s[0],n+1);s.resize(n);return s;}
struct RowMeta{wstring kind,title,meta;bool hasImage=false,hasFile=false,rich=false;};
static vector<RowMeta> filteredMeta;
static vector<BYTE> listSel;
static int listCaret=-1,listAnchor=-1;
static double listScrollY=0.0;
static void syncClipListScrollBar(HWND h);
static void clipListEnsureVisible(HWND h,int row);
static vector<int> selectedIndices(){
 vector<int> result;
 size_t n=min(listSel.size(),filtered.size());
 for(size_t j=0;j<n;j++)if(listSel[j]&&filtered[j]<history.size())result.push_back((int)filtered[j]);
 return result;
}
static int selected(){
 auto ids=selectedIndices();if(ids.empty())return -1;
 if(listCaret>=0&&(size_t)listCaret<filtered.size()&&(size_t)listCaret<listSel.size()&&listSel[listCaret]&&filtered[listCaret]<history.size())return (int)filtered[listCaret];
 return ids.front();
}
static bool explicitlyDeselected=false;
static void selectOne(HWND h,int row){
 explicitlyDeselected=false;
 listSel.assign(filtered.size(),0);
 if(row>=0&&(size_t)row<filtered.size()){listSel[row]=1;listCaret=row;listAnchor=row;}
 else{listCaret=-1;listAnchor=-1;}
 if(h)InvalidateRect(h,nullptr,FALSE);
}
static void layout(int w,int h);
static void updateToolbarStates();
static bool lastListVisible=false, lastMultiBar=false, lastSearchHasText=false;
static void details(){
 int i=selected();
 auto ids=selectedIndices();
 bool multi=(!queueTab&&ids.size()>1);
 if(multi!=lastMultiBar){RECT rc{};GetClientRect(window,&rc);if(rc.right>0&&rc.bottom>0)layout(rc.right,rc.bottom);}
 updateToolbarStates();
 if(i<0){SetWindowTextW(preview,L"");return;}
 if(ids.size()>1){wstring msg=(vietnamese?L"Đã chọn ":L"Selected ")+to_wstring(ids.size())+(vietnamese?L" mục — nhấn Dán để gộp":L" items — Paste to combine");SetWindowTextW(preview,msg.c_str());SetWindowTextW(status,msg.c_str());return;}
 auto& c=history[i];wstring s=label(c);if(s.size()>20000)s.resize(20000);s+=L"\r\n\r\nSource: "+c.source+L"\r\nFormats: ";for(auto& p:c.parts)s+=p.name+L"  ";SetWindowTextW(preview,s.c_str());
}
static void refresh(){
 if(!listbox)return;
 refreshQueue();hoverRow=-1;
 wstring rawSearch=input(searchBox);
 wstring q=searchNormalize(rawSearch);
 filtered.clear();filteredMeta.clear();listSel.clear();listCaret=-1;listAnchor=-1;
 vector<size_t> order;vector<int> scores(history.size(),-1);
 for(size_t i=0;i<history.size();i++){
  auto& c=history[i];
  if((favorites&&!c.fav)||(typeFilter&&kindOf(c)!=typeFilter)||(!sourceFilter.empty()&&c.source!=sourceFilter)||!dateMatches(c))continue;
  scores[i]=q.empty()?0:searchScore(q,displayLabel(c)+L" "+label(c)+L" "+c.source);
  if(scores[i]>=0)order.push_back(i);
 }
 stable_sort(order.begin(),order.end(),[&](size_t a,size_t b){
  if(history[a].pin!=history[b].pin)return history[a].pin>history[b].pin;
  if(sortFilter==1)return a>b;
  if(sortFilter==2)return CompareStringOrdinal(displayLabel(history[a]).c_str(),-1,displayLabel(history[b]).c_str(),-1,TRUE)==CSTR_LESS_THAN;
  return scores[a]<scores[b];
 });
 filtered.reserve(order.size());filteredMeta.reserve(order.size());
 for(size_t i:order){
  auto& c=history[i];if(favorites&&!c.fav)continue;
  RowMeta rm;
  for(const auto& p:c.parts){
   if(p.name==L"PNG"||p.name==L"dibv5"||p.name==L"dib")rm.hasImage=true;
   else if(p.name==L"files")rm.hasFile=true;
   else if(p.name==L"HTML Format"||p.name==L"Rich Text Format")rm.rich=true;
  }
  rm.kind=rm.hasImage?(vietnamese?L"HÌNH ẢNH":L"IMAGE"):rm.hasFile?(vietnamese?L"TỆP":L"FILES"):rm.rich?(vietnamese?L"VĂN BẢN ĐỊNH DẠNG":L"RICH TEXT"):(vietnamese?L"VĂN BẢN":L"TEXT");
  rm.title=displayLabelPreview(c,200);
  for(auto& ch:rm.title)if(ch==L'\r'||ch==L'\n'||ch==L'\t')ch=L' ';
  rm.meta=c.source==L"Unknown"&&vietnamese?L"Không rõ ứng dụng":c.source;
  if(!rm.hasImage&&!rm.hasFile){size_t chars=clipTextLen(c);if(chars>0)rm.meta+=L" · "+to_wstring(chars)+(vietnamese?L" ký tự":L" chars");}
  filtered.push_back(i);filteredMeta.push_back(move(rm));
 }
 listSel.assign(filtered.size(),0);
 if(!filtered.empty()&&!explicitlyDeselected)selectOne(nullptr,0);
 syncClipListScrollBar(listbox);
 InvalidateRect(listbox,nullptr,FALSE);
 wstring t=tr(paused?L"Paused":L"Recording");
 if(historyLoading)t=vietnamese?L"Đang tải lịch sử…":L"Loading history…";
 else if(!historyReadable)t=vietnamese?L"Không đọc được lịch sử; giữ nguyên file gốc":L"History unreadable; original file preserved";
 SetWindowTextW(status,t.c_str());
 details();
 for(int id:{600,601,602})if(auto b=GetDlgItem(window,id))InvalidateRect(b,nullptr,FALSE);
 bool listVis=(!queueTab&&!filtered.empty());
 bool searchHas=!rawSearch.empty();
 bool multi=(!queueTab&&selectedIndices().size()>1);
 if(listVis!=lastListVisible||searchHas!=lastSearchHasText||multi!=lastMultiBar){
  RECT rc{};GetClientRect(window,&rc);if(rc.right>0&&rc.bottom>0)layout(rc.right,rc.bottom);
 }else{
  InvalidateRect(window,nullptr,FALSE);
 }
}
static wstring source(){HWND h=GetClipboardOwner();DWORD pid=0;GetWindowThreadProcessId(h,&pid);HANDLE p=OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION,FALSE,pid);if(!p)return L"Unknown";wchar_t s[2048];DWORD n=2048;BOOL ok=QueryFullProcessImageNameW(p,0,s,&n);CloseHandle(p);if(!ok)return L"Unknown";wstring t(s,n);size_t k=t.find_last_of(L"\\/");return k==wstring::npos?t:t.substr(k+1);}
static bool sensitive(){if(IsClipboardFormatAvailable(RegisterClipboardFormatW(L"ExcludeClipboardContentFromMonitorProcessing")))return true;HANDLE h=GetClipboardData(RegisterClipboardFormatW(L"CanIncludeInClipboardHistory"));if(h&&GlobalSize(h)>=sizeof(DWORD)){auto p=(DWORD*)GlobalLock(h);if(p){bool no=*p==0;GlobalUnlock(h);if(no)return true;}}return false;}
static void offerLive(const Clip&);
static void liveTick();
static bool isExcluded(const wstring& sourceName){
 wstring wanted=lower(sourceName),wantedStem=wanted;
 if(wantedStem.size()>4&&wantedStem.substr(wantedStem.size()-4)==L".exe")wantedStem.resize(wantedStem.size()-4);
 wstring names=lower(excludedApps);
 size_t start=0;
 while(start<=names.size()){
  size_t end=names.find_first_of(L";,\r\n",start);
  wstring item=names.substr(start,end==wstring::npos?wstring::npos:end-start);
  size_t a=item.find_first_not_of(L" \t"),b=item.find_last_not_of(L" \t");
  if(a!=wstring::npos){
   wstring tok=item.substr(a,b-a+1);
   if(wanted==tok||(!wantedStem.empty()&&wantedStem==tok))return true;
  }
  if(end==wstring::npos)break;
  start=end+1;
 }
 return false;
}
static void pruneHistory(){size_t before=history.size();size_t ordinary=count_if(history.begin(),history.end(),[](const Clip& c){return !c.fav&&!c.pin;});while(history.size()>10000||(historyLimit>0&&ordinary>(size_t)historyLimit)||estimatedEncodedSize(history)>cap){auto x=find_if(history.rbegin(),history.rend(),[](const Clip& a){return !a.fav&&!a.pin;});if(x==history.rend())break;history.erase(next(x).base());--ordinary;}if(history.size()!=before)cleanupOrphanedFiles();}
static bool isCreativeDelayedRenderApp(const wstring& sourceName){
 wstring s=lower(sourceName);
 return s==L"illustrator.exe"||s==L"photoshop.exe"||s==L"indesign.exe"||s==L"afterfx.exe"||s==L"coreldrw.exe"||s==L"blender.exe"||s==L"inkscape.exe";
}
static bool isCreativeVectorFormat(const wstring& name){
 return name==L"Portable Document Format"||name==L"AICB"||name==L"Adobe Illustrator";
}
static bool hasCreativeNativeClipboardFormat(){
 static const wchar_t* const nativeFormats[]={L"Adobe Illustrator",L"AICB",L"Adobe Photoshop",L"Photoshop",L"CorelDRAW"};
 for(const wchar_t* fmt:nativeFormats){
  UINT id=RegisterClipboardFormatW(fmt);
  if(id&&IsClipboardFormatAvailable(id))return true;
 }
 return false;
}
static DWORD lastClipRetryTick=0;
static bool capturePending=false;
static bool creativeDeferPending=false;
static DWORD creativeDeferTick=0;
static DWORD creativeDeferSeq=0;
static void capture(bool allowDeferredHeavy=false){
 if(historyLoading){capturePending=true;return;}
 if(!historyReadable)return;
 DWORD seq=GetClipboardSequenceNumber();
 if(paused)return;
 if(seq==sequence&&!(allowDeferredHeavy&&creativeDeferPending&&seq==creativeDeferSeq))return;
 if(!OpenClipboard(window)){lastClipRetryTick=GetTickCount();return;}
 Clip c;c.uid=makeUUID();c.source=source();c.captured=nowStamp();c.updated=c.captured;
 wstring s=lower(c.source);
 bool creative=isCreativeDelayedRenderApp(c.source)||hasCreativeNativeClipboardFormat();
 if(sensitive()||isExcluded(c.source)||s.find(L"keepass")!=wstring::npos||s.find(L"1password")!=wstring::npos||s.find(L"bitwarden")!=wstring::npos){
  sequence=seq;capturePending=false;creativeDeferPending=false;CloseClipboard();return;
 }
 if(creative&&skipCreativeApps){
  sequence=seq;capturePending=false;creativeDeferPending=false;CloseClipboard();return;
 }
 bool deferHeavy=creative&&deferCreativeCapture&&!allowDeferredHeavy;
 sequence=seq;capturePending=false;
 if(deferHeavy){creativeDeferPending=true;creativeDeferTick=GetTickCount();creativeDeferSeq=seq;}
 else if(allowDeferredHeavy||seq!=creativeDeferSeq){creativeDeferPending=false;}
 size_t total=0;
 for(auto& name:formats){
  if(isCreativeVectorFormat(name)&&!preserveCreativeVectors)continue;
  if(deferHeavy&&name!=L"text"&&name!=L"files")continue;
  UINT fmt=format(name);
  if(!fmt||!IsClipboardFormatAvailable(fmt))continue;
  HANDLE h=GetClipboardData(fmt);if(!h)continue;
  SIZE_T n=GlobalSize(h);if(!n||n>partCap||total+n>partCap*2)continue;
  auto p=(BYTE*)GlobalLock(h);if(!p)continue;
  c.parts.push_back({name,Bytes(p,p+n)});GlobalUnlock(h);total+=n;
 }
 CloseClipboard();
 if(c.parts.empty())return;
 {
  bool hasPayload=any_of(c.parts.begin(),c.parts.end(),[](const Part& p){
   return p.name==L"files"||p.name==L"PNG"||p.name==L"dib"||p.name==L"dibv5"||isCreativeVectorFormat(p.name);
  });
  if(!hasPayload){
   bool hasText=false;
   for(const auto& p:c.parts)if(p.name==L"text"&&!trimCollapseWs(asText(p.data,256),64).empty()){hasText=true;break;}
   if(!hasText&&extractRichSummary(c,64).empty())return;
  }
 }
 auto it=find_if(history.begin(),history.end(),[&](const Clip& x){return equal(x,c);});
 if(it!=history.end()){c.fav=it->fav;c.pin=it->pin;c.title=it->title;if(!it->uid.empty())c.uid=it->uid;history.erase(it);}
 history.insert(history.begin(),move(c));pruneHistory();
 bool ok=save();refresh();if(!allowDeferredHeavy)playCue(CueCopy);
 if(!history.empty())offerLive(history.front());
 if(!ok)SetWindowTextW(status,tr(L"Could not save history"));
}
static bool openClipboardForCopy(){
 for(int attempt=0;attempt<20;attempt++){if(OpenClipboard(window))return true;Sleep(10);}return false;
}
static bool copyPayload(const Clip& clip,bool respectPlain=true,bool feedback=true){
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
 CloseClipboard();sequence=GetClipboardSequenceNumber();if(ok&&feedback){playCue(CueCopy);offerLive(clip);}return ok;
}
static bool copyClip(int i){return i>=0&&(size_t)i<history.size()&&copyPayload(history[i]);}
static bool externalWindow(HWND h){DWORD pid=0;if(!h||!IsWindow(h)||!IsWindowVisible(h))return false;GetWindowThreadProcessId(h,&pid);return pid!=0&&pid!=GetCurrentProcessId();}
static DWORD pasteSequence=0;
static bool restorePasteFocus(HWND h){if(!externalWindow(h))return false;DWORD own=GetCurrentThreadId(),other=GetWindowThreadProcessId(h,nullptr);BOOL attached=other&&other!=own?AttachThreadInput(own,other,TRUE):FALSE;if(IsIconic(h))ShowWindow(h,SW_RESTORE);SetForegroundWindow(h);if(attached)AttachThreadInput(own,other,FALSE);return GetForegroundWindow()==h;}
static bool pastePayload(const Clip& c,bool respectPlain=true){if(!copyPayload(c,respectPlain,false))return false;if(!externalWindow(previous)){playCue(CueCopy);SetWindowTextW(status,tr(L"Copied. Press Ctrl+V in the target app."));return true;}target=previous;pasteSequence=GetClipboardSequenceNumber();restorePasteFocus(target);SetTimer(window,2,200,nullptr);return true;}
static Part textPart(const wstring&);
static bool pngFromPart(const Part&,Bytes&,size_t);
static string utf8(const wstring& s){if(s.empty())return {};int n=WideCharToMultiByte(CP_UTF8,0,s.data(),(int)s.size(),nullptr,0,nullptr,nullptr);if(n<=0)return {};string out(n,'\0');WideCharToMultiByte(CP_UTF8,0,s.data(),(int)s.size(),&out[0],n,nullptr,nullptr);return out;}
static string htmlEscape(const string& s){string out;for(char c:s){switch(c){case '&':out+="&amp;";break;case '<':out+="&lt;";break;case '>':out+="&gt;";break;case '"':out+="&quot;";break;default:out+=c;}}return out;}
static string base64(const Bytes& b){const char* alphabet="ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";string s;s.reserve((b.size()+2)/3*4);for(size_t i=0;i<b.size();i+=3){uint32_t x=uint32_t(b[i])<<16;if(i+1<b.size())x|=uint32_t(b[i+1])<<8;if(i+2<b.size())x|=b[i+2];s+=alphabet[(x>>18)&63];s+=alphabet[(x>>12)&63];s+=i+1<b.size()?alphabet[(x>>6)&63]:'=';s+=i+2<b.size()?alphabet[x&63]:'=';}return s;}
static void appendRTF(string& r,const wstring& s){for(wchar_t c:s){if(c==L'\r')continue;if(c==L'\n'){r+="\\par\n";continue;}if(c==L'\t'){r+="\\tab ";continue;}if(c==L'\\'||c==L'{'||c==L'}'){r+='\\';r+=(char)c;}else if(c>=32&&c<127)r+=(char)c;else r+="\\u"+to_string((int)(int16_t)c)+"?";}}
static Bytes bytesZ(const string& s){Bytes b(s.begin(),s.end());b.push_back(0);return b;}
static wstring clipText(const Clip& c);
static constexpr size_t batchItems=1000,batchLimit=size_t(sizeof(void*)==4?64:1024)*1024*1024;
static bool composeBatch(const vector<const Clip*>& clips,Clip& out,wstring* reason=nullptr){
 auto fail=[&](const wstring& vi,const wstring& en){if(reason)*reason=vietnamese?vi:en;return false;};
 if(clips.size()<2||clips.size()>batchItems)return fail(L"Chọn từ 2–1.000 mục.",L"Select 2–1,000 items.");const size_t limit=batchLimit;size_t used=0;const bool hasImage=any_of(clips.begin(),clips.end(),[](const Clip* c){bool files=false,image=false;for(const auto& p:c->parts){files|=p.name==L"files";image|=p.name==L"PNG"||p.name==L"dib"||p.name==L"dibv5";}return image&&!files;});wstring text;string fragment,rtf="{\\rtf1\\ansi\\uc1 ";
 for(size_t i=0;i<clips.size();i++){
  const Clip& c=*clips[i];bool hasFiles=any_of(c.parts.begin(),c.parts.end(),[](const Part& p){return p.name==L"files";});
   auto bad=[&](){return fail(L"Mục "+to_wstring(i+1)+L" không đọc được. Hãy bỏ chọn mục đó.",L"Item "+to_wstring(i+1)+L" is unreadable. Deselect it.");};
   auto tooBig=[&](){return fail(L"Nhóm vượt "+to_wstring(limit/(1024*1024))+L" MiB tại mục "+to_wstring(i+1)+L". Hãy chia nhóm.",L"Batch exceeds "+to_wstring(limit/(1024*1024))+L" MiB at item "+to_wstring(i+1)+L". Split the batch.");};
  if(hasImage&&i){fragment+="<br>";rtf+="\\par\n";}
  const Part* image=nullptr;for(auto name:{L"PNG",L"dibv5",L"dib"}){for(auto& p:c.parts)if(p.name==name){image=&p;break;}if(image)break;}
  if(image&&!hasFiles){
   Bytes png;if(image->name==L"PNG"&&image->data.size()>limit-used)return tooBig();if(!pngFromPart(*image,png,limit-used)||png.empty())return fail(L"Không chuyển được ảnh ở mục "+to_wstring(i+1)+L" (ảnh lỗi hoặc quá lớn).",L"Cannot convert image at item "+to_wstring(i+1)+L" (invalid or too large).");if(png.size()>limit-used)return tooBig();used+=png.size();
   fragment+="<img src=\"data:image/png;base64,"+base64(png)+"\">";
   auto u32=[&](int j){return (uint32_t(png[j])<<24)|(uint32_t(png[j+1])<<16)|(uint32_t(png[j+2])<<8)|png[j+3];};
   rtf+="{\\pict\\pngblip\\picw"+to_string(u32(16))+"\\pich"+to_string(u32(20))+"\\picwgoal"+to_string(u32(16)*15)+"\\pichgoal"+to_string(u32(20)*15)+" ";
   const char* hex="0123456789abcdef";for(BYTE x:png){rtf+=hex[x>>4];rtf+=hex[x&15];}rtf+="}";
  }else{
   wstring s=clipText(c);if(s.empty())return bad();if(s.size()>(limit-used)/sizeof(wchar_t))return tooBig();used+=s.size()*sizeof(wchar_t);if(!text.empty())text+=L"\r\n";text+=s;if(hasImage){fragment+="<div style=\"white-space:pre-wrap\">"+htmlEscape(utf8(s))+"</div>";appendRTF(rtf,s);}
  }
 }
 if(!text.empty())out.parts.push_back(textPart(text));
 if(hasImage){
  const string prefix="<html><body><!--StartFragment-->",suffix="<!--EndFragment--></body></html>";
  const char* pattern="Version:1.0\r\nStartHTML:%010u\r\nEndHTML:%010u\r\nStartFragment:%010u\r\nEndFragment:%010u\r\n";char header[160]{};
  int h=snprintf(header,sizeof(header),pattern,0u,0u,0u,0u);if(h<=0||h>=(int)sizeof(header))return false;
  if(fragment.size()>size_t(2147483647)-prefix.size()-suffix.size()-size_t(h)||rtf.size()>size_t(2147483647)-2)return fail(L"Định dạng gộp vượt 2 GiB. Hãy chia nhóm.",L"Combined format exceeds 2 GiB. Split the batch.");
  unsigned start=(unsigned)h+(unsigned)prefix.size(),end=start+(unsigned)fragment.size();snprintf(header,sizeof(header),pattern,(unsigned)h,end+(unsigned)suffix.size(),start,end);
  out.parts.push_back({L"HTML Format",bytesZ(string(header)+prefix+fragment+suffix)});out.parts.push_back({L"Rich Text Format",bytesZ(rtf+"}")});
 }
 return !out.parts.empty();
}
static bool composeFileBatch(const vector<const Clip*>& clips,Clip& out){
 vector<wstring> files;for(auto c:clips){auto p=find_if(c->parts.begin(),c->parts.end(),[](const Part& p){return p.name==L"files";});if(p==c->parts.end()||p->data.size()<sizeof(DROPFILES)||p->data.size()>partCap)return false;HGLOBAL h=GlobalAlloc(GMEM_MOVEABLE,p->data.size());if(!h)return false;void* q=GlobalLock(h);if(!q){GlobalFree(h);return false;}memcpy(q,p->data.data(),p->data.size());GlobalUnlock(h);UINT n=DragQueryFileW((HDROP)h,0xFFFFFFFF,nullptr,0);bool ok=n>0&&files.size()+n<=10000;for(UINT i=0;ok&&i<n;i++){UINT len=DragQueryFileW((HDROP)h,i,nullptr,0);if(!len||len>=32767){ok=false;break;}vector<wchar_t> buf(len+1);if(DragQueryFileW((HDROP)h,i,buf.data(),len+1)!=len||GetFileAttributesW(buf.data())==INVALID_FILE_ATTRIBUTES){ok=false;break;}files.emplace_back(buf.data());}GlobalFree(h);if(!ok)return false;}
 DROPFILES head{};head.pFiles=sizeof(head);head.fWide=TRUE;Bytes data(sizeof(head));memcpy(data.data(),&head,sizeof(head));for(const auto& file:files){size_t bytes=(file.size()+1)*sizeof(wchar_t);if(bytes>batchLimit-data.size()-sizeof(wchar_t))return false;const BYTE* p=(const BYTE*)file.c_str();data.insert(data.end(),p,p+bytes);}data.push_back(0);data.push_back(0);out.parts.push_back({L"files",move(data)});return !files.empty();
}
static bool copySelection(bool direct){
 auto ids=selectedIndices();if(ids.empty())return false;
 if(ids.size()==1){return direct?pastePayload(history[ids.front()]):copyPayload(history[ids.front()]);}
 vector<const Clip*> clips;for(int i:ids)clips.push_back(&history[i]);Clip c;
 auto files=[](const Clip* clip){return any_of(clip->parts.begin(),clip->parts.end(),[](const Part& p){return p.name==L"files";});};
  if(clips.size()>batchItems){MessageBoxW(window,vietnamese?L"Chọn tối đa 1.000 mục.":L"Select at most 1,000 items.",L"Open Clipboard Pro",MB_OK|MB_ICONWARNING);return false;}
  if(all_of(clips.begin(),clips.end(),files)){if(!composeFileBatch(clips,c)){MessageBoxW(window,vietnamese?L"Nhóm tệp không đọc được hoặc tệp gốc không còn tồn tại.":L"File group unreadable or original files are missing.",L"Open Clipboard Pro",MB_OK|MB_ICONWARNING);return false;}}
  else {if(any_of(clips.begin(),clips.end(),files)&&MessageBoxW(window,vietnamese?L"Nhóm hỗn hợp sẽ chèn đường dẫn tệp, không phải nội dung tệp. Tiếp tục?":L"Mixed batches insert file paths, not file contents. Continue?",L"Open Clipboard Pro",MB_YESNO|MB_ICONQUESTION|MB_DEFBUTTON2)!=IDYES)return false;
   wstring reason;if(!composeBatch(clips,c,&reason)){MessageBoxW(window,reason.empty()?(vietnamese?L"Không tạo được nhóm clipboard.":L"Could not compose clipboard batch."):reason.c_str(),L"Open Clipboard Pro",MB_OK|MB_ICONWARNING);return false;}}
 // Batch always keeps image formats even if single-item plain mode is enabled.
 if(direct)return pastePayload(c,false);
 bool ok=copyPayload(c,false,false);if(ok)playCue(CueCopy);return ok;
}
static void paste(int i){if(i>=0&&(size_t)i<history.size())pastePayload(history[i]);}
static void pasteNext(){if(serialQueue.empty())return;Clip c=serialQueue.front();if(pastePayload(c)){serialQueue.erase(serialQueue.begin());refresh();}}
static void pasteKeys(){KillTimer(window,2);if(!externalWindow(target)||GetClipboardSequenceNumber()!=pasteSequence||!restorePasteFocus(target)){playCue(CueCopy);SetWindowTextW(status,tr(L"Copied. Press Ctrl+V in the target app."));return;}INPUT k[4]{};for(auto& x:k)x.type=INPUT_KEYBOARD;k[0].ki.wVk=VK_CONTROL;k[1].ki.wVk='V';k[2].ki.wVk='V';k[2].ki.dwFlags=KEYEVENTF_KEYUP;k[3].ki.wVk=VK_CONTROL;k[3].ki.dwFlags=KEYEVENTF_KEYUP;if(SendInput(4,k,sizeof(INPUT))==4){ShowWindow(window,SW_HIDE);playCue(CueDirect);}else{playCue(CueCopy);SetWindowTextW(status,tr(L"Copied. Press Ctrl+V in the target app."));}}
static void sendSystemEditShortcut(WORD vk,int cue){
 vector<INPUT> seq;
 auto pushKey=[&](WORD key,bool up){INPUT x{};x.type=INPUT_KEYBOARD;x.ki.wVk=key;if(up)x.ki.dwFlags=KEYEVENTF_KEYUP;seq.push_back(x);};
 bool ctrlHeld=(GetAsyncKeyState(VK_CONTROL)&0x8000)!=0;
 for(WORD m:{VK_LMENU,VK_RMENU,VK_LSHIFT,VK_RSHIFT,VK_LWIN,VK_RWIN})
  if(GetAsyncKeyState(m)&0x8000)pushKey(m,true);
 if(!ctrlHeld)pushKey(VK_CONTROL,false);
 pushKey(vk,false);
 pushKey(vk,true);
 if(!ctrlHeld)pushKey(VK_CONTROL,true);
 if(!seq.empty())SendInput((UINT)seq.size(),seq.data(),sizeof(INPUT));
 if(cue==CuePaste||cue==CueCut||cue==CueSelectAll)playCue(cue);
}
static void show(){HWND h=GetForegroundWindow();if(externalWindow(h))previous=h;ShowWindow(window,SW_RESTORE);SetForegroundWindow(window);SetFocus(searchBox);if(listbox&&filtered.empty()&&!history.empty())refresh();RedrawWindow(window,nullptr,nullptr,RDW_INVALIDATE|RDW_UPDATENOW|RDW_ALLCHILDREN);}
enum{SEARCH=100,LIST,PREVIEW,COPY,PASTE,FAV,DEL,FAVS,PAUSE,PLAIN,CLEAR,PIN,EDIT_CONTENT,FLOAT_NOTE,SHORTCUT_SETTINGS,QUEUE_ADD,QUEUE_NEXT,QUEUE_CLEAR,NOTES_MENU,QUEUE_VIEW,BACKUP_EXPORT,BACKUP_IMPORT,UI_ALL=600,UI_FAVORITES,UI_QUEUE,UI_PREVIEW,UI_MENU,UI_CLOSE,UI_MINIMIZE,SOUND_SETTINGS=650,CUSTOM_COLOR,RESET_COLOR,WALLPAPER_CHOOSE,WALLPAPER_REMOVE,TRAY_TOGGLE,TRAY_SETTINGS,BULK_DELETE,LANG_VI=400,LANG_EN,THEME_LIGHT,THEME_DARK,THEME_AMOLED,SINGLE_CLICK_PASTE,SYNC_KEY,SYNC_SEND,SYNC_RECEIVE,LAN_PAIR,QUIT=500,UI_TYPE=610,UI_SORT,UI_SOURCE,UI_DATE,UI_MORE,UI_LAN,UI_EMPTY,UI_QUEUE_LIST,UI_QUEUE_UP,UI_QUEUE_DOWN,UI_QUEUE_REMOVE,UI_QUEUE_NEXT,UI_QUEUE_CLEAR,UI_RENAME,UI_SEARCH_CLEAR,UI_BATCH_PASTE,UI_BATCH_DESELECT,COPY_TRIM,COPY_UPPER,COPY_LOWER,PASTE_PLAIN};
static void updateToolbarStates(){
 if(!window)return;
 int sel=selected();
 bool hasActive=(sel>=0&&!queueTab);
 for(int id:{COPY,PASTE,UI_PREVIEW,FAV,PIN,FLOAT_NOTE}){
  if(HWND b=GetDlgItem(window,id)){
   bool prev=IsWindowEnabled(b)!=FALSE;
   if(prev!=hasActive){EnableWindow(b,hasActive);InvalidateRect(b,nullptr,FALSE);}
   else if(id==PIN)InvalidateRect(b,nullptr,FALSE);
  }
 }
 if(HWND b=GetDlgItem(window,QUEUE_ADD)){
  bool en=(sel>=0&&!queueTab);
  if((IsWindowEnabled(b)!=FALSE)!=en){EnableWindow(b,en);InvalidateRect(b,nullptr,FALSE);}
 }
}
static bool canEdit(const Clip& c){return any_of(c.parts.begin(),c.parts.end(),[](const Part& p){return p.name==L"text";})&&none_of(c.parts.begin(),c.parts.end(),[](const Part& p){return p.name==L"files"||p.name==L"dib"||p.name==L"dibv5"||p.name==L"PNG";});}
static Part textPart(const wstring& t){Part p;p.name=L"text";for(auto c:t){p.data.push_back((BYTE)c);p.data.push_back((BYTE)(c>>8));}p.data.push_back(0);p.data.push_back(0);return p;}
static bool editClip(const Clip& original,const wstring& value){if(!historyReadable||value.empty()||value.size()>(partCap-2)/2)return false;auto it=find_if(history.begin(),history.end(),[&](const Clip& x){return equal(x,original);});if(it==history.end()||!canEdit(*it))return false;for(const auto& p:it->parts)if(p.name==L"text"&&asText(p.data)==value)return true;Clip replacement=*it;replacement.parts={textPart(value)};replacement.updated=nowStamp();for(auto i=history.begin();i!=history.end();++i)if(i!=it&&equal(*i,replacement))return false;Clip before=*it;*it=move(replacement);if(!save()){*it=move(before);return false;}refresh();return true;}
static void togglePin(int i){if(!historyReadable||i<0||(size_t)i>=history.size())return;uint32_t prev=history[i].pin;history[i].pin=prev?0:++pinCounter;if(!save()){history[i].pin=prev;SetWindowTextW(status,tr(L"Could not save history"));return;}refresh();}
static wstring clipText(const Clip& c){for(const auto& p:c.parts)if(p.name==L"text"){auto t=asText(p.data);if(!trimCollapseWs(t,64).empty())return t;}for(const auto& p:c.parts)if(p.name==L"files"&&p.data.size()>=sizeof(DROPFILES)){DROPFILES f{};memcpy(&f,p.data.data(),sizeof(f));if(f.pFiles>=p.data.size())continue;wstring out;if(f.fWide){size_t pos=f.pFiles;while(pos+1<p.data.size()){wstring part;while(pos+1<p.data.size()){wchar_t x=(wchar_t)(p.data[pos]|(p.data[pos+1]<<8));pos+=2;if(!x)break;part+=x;}if(part.empty())break;if(!out.empty())out+=L"\r\n";out+=part;}}else{size_t pos=f.pFiles;while(pos<p.data.size()&&p.data[pos]){size_t end=pos;while(end<p.data.size()&&p.data[end])end++;int len=MultiByteToWideChar(CP_ACP,0,(const char*)p.data.data()+pos,(int)(end-pos),nullptr,0);if(len>0){wstring part(len,0);MultiByteToWideChar(CP_ACP,0,(const char*)p.data.data()+pos,(int)(end-pos),&part[0],len);if(!out.empty())out+=L"\r\n";out+=part;}pos=end+1;}}return out;}return extractRichSummary(c,4096);}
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
// Async LRU 48x48 thumbnail cache so image rows NEVER block the UI thread while opening or scrolling.
struct ThumbEntry { wstring key; Gdiplus::Bitmap* bmp=nullptr; };
static list<ThumbEntry> gThumbLRU;
struct ThumbJob { wstring key; Part part; wstring filePath; };
static mutex gThumbMutex;
static condition_variable gThumbCV;
static deque<ThumbJob> gThumbQueue;
static vector<ThumbEntry> gThumbReady;
static set<wstring> gThumbQueued,gThumbFailed;
static bool gThumbQuit=false;
static HANDLE gThumbThread=nullptr;
static wstring firstClipFilePath(const Clip& c){
 for(const auto& p:c.parts){
  if(p.name!=L"files"||p.data.size()<sizeof(DROPFILES))continue;
  DROPFILES f{};memcpy(&f,p.data.data(),sizeof(f));
  if(f.pFiles>=p.data.size())continue;
  wstring path;
  if(f.fWide){
   size_t pos=f.pFiles;
   while(pos+1<p.data.size()){wchar_t x=(wchar_t)(p.data[pos]|(p.data[pos+1]<<8));pos+=2;if(!x)break;path+=x;}
  }else{
   size_t pos=f.pFiles,end=pos;
   while(end<p.data.size()&&p.data[end])end++;
   int len=MultiByteToWideChar(CP_ACP,0,(const char*)p.data.data()+pos,(int)(end-pos),nullptr,0);
   if(len>0){path.resize(len);MultiByteToWideChar(CP_ACP,0,(const char*)p.data.data()+pos,(int)(end-pos),&path[0],len);}
  }
  if(!path.empty())return path;
 }
 return L"";
}
static Gdiplus::Bitmap* scaleThumbBitmap(Gdiplus::Image& img){
 UINT iw=img.GetWidth(),ih=img.GetHeight();
 if(img.GetLastStatus()!=Gdiplus::Ok||!iw||!ih)return nullptr;
 double scale=min(48.0/iw,48.0/ih);UINT dw=max(1u,(UINT)(iw*scale)),dh=max(1u,(UINT)(ih*scale));
 Gdiplus::Bitmap* out=new Gdiplus::Bitmap(dw,dh,PixelFormat32bppARGB);
 if(out->GetLastStatus()==Gdiplus::Ok){Gdiplus::Graphics g(out);g.SetInterpolationMode(Gdiplus::InterpolationModeHighQualityBicubic);g.DrawImage(&img,0,0,(INT)dw,(INT)dh);return out;}
 delete out;return nullptr;
}
static Gdiplus::Bitmap* buildFileThumbBitmap(const wstring& path){
 if(path.empty())return nullptr;
  DWORD attr=GetFileAttributesW(path.c_str());
  if(attr==INVALID_FILE_ATTRIBUTES||(attr&FILE_ATTRIBUTE_DIRECTORY))return nullptr;
 wstring ext;size_t dot=path.find_last_of(L'.');
 if(dot!=wstring::npos){ext=path.substr(dot);for(auto& ch:ext)ch=(wchar_t)towlower(ch);}
 if(ext==L".png"||ext==L".jpg"||ext==L".jpeg"||ext==L".bmp"||ext==L".gif"||ext==L".tif"||ext==L".tiff"){
  Gdiplus::Bitmap img(path.c_str());
  if(Gdiplus::Bitmap* out=scaleThumbBitmap(img))return out;
 }
 IShellItemImageFactory* factory=nullptr;
 if(SUCCEEDED(SHCreateItemFromParsingName(path.c_str(),nullptr,IID_PPV_ARGS(&factory)))&&factory){
  HBITMAP hbmp=nullptr;SIZE sz{96,96};
  HRESULT hr=factory->GetImage(sz,SIIGBF_THUMBNAILONLY|SIIGBF_BIGGERSIZEOK,&hbmp);
  if(FAILED(hr)||!hbmp)hr=factory->GetImage(sz,SIIGBF_RESIZETOFIT|SIIGBF_BIGGERSIZEOK,&hbmp);
  factory->Release();
  if(SUCCEEDED(hr)&&hbmp){
   Gdiplus::Bitmap* out=nullptr;
   {Gdiplus::Bitmap raw(hbmp,nullptr);out=scaleThumbBitmap(raw);}
   DeleteObject(hbmp);
   return out;
  }
 }
 return nullptr;
}
static Gdiplus::Bitmap* buildThumbBitmap(const Part& p){
 Bytes bmp;const Bytes* bytes=&p.data;
 if(p.name!=L"PNG"){
  if(p.data.size()<sizeof(BITMAPINFOHEADER))return nullptr;BITMAPINFOHEADER h{};memcpy(&h,p.data.data(),sizeof(h));
  if(h.biSize<sizeof(h)||h.biSize>p.data.size()||h.biWidth<=0||h.biHeight==0||h.biPlanes!=1)return nullptr;
  size_t colors=h.biClrUsed?h.biClrUsed:(h.biBitCount<=8?(1u<<h.biBitCount):0u);
  size_t off=h.biSize+colors*4+(h.biSize==40&&h.biCompression==BI_BITFIELDS?12:0);
  if(off>=p.data.size())return nullptr;BITMAPFILEHEADER f{};f.bfType=0x4d42;f.bfSize=(DWORD)(sizeof(f)+p.data.size());f.bfOffBits=(DWORD)(sizeof(f)+off);
  bmp.resize(sizeof(f));memcpy(bmp.data(),&f,sizeof(f));bmp.insert(bmp.end(),p.data.begin(),p.data.end());bytes=&bmp;
 }
 HGLOBAL h=GlobalAlloc(GMEM_MOVEABLE,bytes->size());if(!h)return nullptr;void* q=GlobalLock(h);if(!q){GlobalFree(h);return nullptr;}memcpy(q,bytes->data(),bytes->size());GlobalUnlock(h);
 IStream* stream=nullptr;if(FAILED(CreateStreamOnHGlobal(h,TRUE,&stream))){GlobalFree(h);return nullptr;}
 Gdiplus::Bitmap* out=nullptr;
 {Gdiplus::Bitmap img(stream);UINT iw=img.GetWidth(),ih=img.GetHeight();
  if(img.GetLastStatus()==Gdiplus::Ok&&iw&&ih){
   double scale=min(48.0/iw,48.0/ih);UINT dw=max(1u,(UINT)(iw*scale)),dh=max(1u,(UINT)(ih*scale));
   out=new Gdiplus::Bitmap(dw,dh,PixelFormat32bppARGB);
   if(out->GetLastStatus()==Gdiplus::Ok){Gdiplus::Graphics g(out);g.SetInterpolationMode(Gdiplus::InterpolationModeHighQualityBicubic);g.DrawImage(&img,0,0,(INT)dw,(INT)dh);}
   else{delete out;out=nullptr;}
  }}
 stream->Release();return out;
}
static DWORD WINAPI thumbWorkerThread(void*){
 HRESULT coHr=CoInitializeEx(nullptr,COINIT_APARTMENTTHREADED);
 for(;;){
  ThumbJob job;
  {
   unique_lock<mutex> lk(gThumbMutex);
   gThumbCV.wait(lk,[]{return !gThumbQueue.empty()||gThumbQuit;});
   if(gThumbQuit)break;
   job=move(gThumbQueue.front());
   gThumbQueue.pop_front();
  }
  Gdiplus::Bitmap* bmp=!job.filePath.empty()?buildFileThumbBitmap(job.filePath):buildThumbBitmap(job.part);
  bool notify=false;
  {
   lock_guard<mutex> lk(gThumbMutex);
   gThumbQueued.erase(job.key);
   if(gThumbQuit){delete bmp;break;}
   if(bmp){gThumbReady.push_back({job.key,bmp});notify=true;}
   else{gThumbFailed.insert(job.key);}
  }
  if(notify&&window&&IsWindow(window))PostMessageW(window,WM_APP+26,0,0);
 }
 if(SUCCEEDED(coHr))CoUninitialize();
 return 0;
}
static void drainReadyThumbs(){
 vector<ThumbEntry> ready;
 {lock_guard<mutex> lk(gThumbMutex);ready.swap(gThumbReady);}
 if(ready.empty())return;
 for(auto& e:ready){
  bool dup=false;
  for(auto& cur:gThumbLRU)if(cur.key==e.key){dup=true;break;}
  if(dup){delete e.bmp;continue;}
  gThumbLRU.push_front(e);
  while(gThumbLRU.size()>96){delete gThumbLRU.back().bmp;gThumbLRU.pop_back();}
 }
 if(listbox&&IsWindowVisible(listbox))InvalidateRect(listbox,nullptr,FALSE);
}
static void clearThumbCache(){
 {
  lock_guard<mutex> lk(gThumbMutex);
  gThumbQuit=true;
  gThumbQueue.clear();
  gThumbQueued.clear();
  gThumbFailed.clear();
 }
 gThumbCV.notify_all();
 if(gThumbThread){WaitForSingleObject(gThumbThread,3000);CloseHandle(gThumbThread);gThumbThread=nullptr;}
 {
  lock_guard<mutex> lk(gThumbMutex);
  for(auto& e:gThumbReady)delete e.bmp;
  gThumbReady.clear();
  gThumbQuit=false;
 }
 for(auto& e:gThumbLRU)delete e.bmp;
 gThumbLRU.clear();
}
static bool drawThumb(HDC dc,RECT rect,const Clip& c){
 const Part* p=imagePart(c);
 wstring filePath=p?L"":firstClipFilePath(c);
 if(!p&&filePath.empty())return false;
 wstring key=c.uid+L":"+to_wstring(c.updated);
 Gdiplus::Bitmap* bmp=nullptr;
 for(auto it=gThumbLRU.begin();it!=gThumbLRU.end();++it){
  if(it->key==key){bmp=it->bmp;if(it!=gThumbLRU.begin())gThumbLRU.splice(gThumbLRU.begin(),gThumbLRU,it);break;}
 }
 if(!bmp){
  lock_guard<mutex> lk(gThumbMutex);
  if(!gThumbQuit&&!gThumbQueued.count(key)&&!gThumbFailed.count(key)&&gThumbQueue.size()<32){
   gThumbQueued.insert(key);
   if(p)gThumbQueue.push_back({key,*p,L""});
   else gThumbQueue.push_back({key,Part{},filePath});
   if(!gThumbThread)gThumbThread=CreateThread(nullptr,0,thumbWorkerThread,nullptr,0,nullptr);
   gThumbCV.notify_one();
  }
  return false;
 }
 int w=rect.right-rect.left,height=rect.bottom-rect.top;if(w<=0||height<=0)return false;
 double scale=min((double)w/bmp->GetWidth(),(double)height/bmp->GetHeight());
 int dw=max(1,(int)(bmp->GetWidth()*scale)),dh=max(1,(int)(bmp->GetHeight()*scale));
 Gdiplus::Graphics g(dc);g.SetSmoothingMode(Gdiplus::SmoothingModeHighQuality);g.SetInterpolationMode(Gdiplus::InterpolationModeHighQualityBicubic);g.SetPixelOffsetMode(Gdiplus::PixelOffsetModeHighQuality);
 return g.DrawImage(bmp,rect.left+(w-dw)/2,rect.top+(height-dh)/2,dw,dh)==Gdiplus::Ok;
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
 case WM_NCCALCSIZE:if(e&&e->floating&&w)return 0;break;
 case WM_NCHITTEST:if(e&&e->floating)return borderHit(h,l,34);break;
 case WM_CREATE:{
 auto n=e->floating?noteById(e->id):nullptr;if(e->floating&&!n)return -1;
 wstring value=n?clipText(n->content):clipText(e->original);
 if(n){e->paper=CreateSolidBrush(noteColor(n->color));e->title=CreateWindowExW(0,L"EDIT",n->title.c_str(),WS_CHILD|WS_VISIBLE|ES_AUTOHSCROLL,8,8,240,24,h,(HMENU)4,GetModuleHandleW(nullptr),nullptr);SendMessageW(e->title,EM_SETCUEBANNER,TRUE,(LPARAM)tr(L"Note title"));SendMessageW(e->title,EM_LIMITTEXT,1000,0);if(imagePart(n->content)){e->image=CreateWindowW(L"STATIC",L"",WS_CHILD|WS_VISIBLE,8,36,240,100,h,nullptr,GetModuleHandleW(nullptr),nullptr);SetWindowSubclass(e->image,noteImageProc,1,(DWORD_PTR)e);}}
 e->field=CreateWindowExW(0,L"EDIT",value.c_str(),WS_CHILD|WS_VISIBLE|ES_MULTILINE|ES_AUTOVSCROLL|ES_WANTRETURN|WS_VSCROLL,8,8,280,160,h,(HMENU)1,GetModuleHandleW(nullptr),nullptr);
 SendMessageW(e->field,EM_SETLIMITTEXT,(partCap-2)/2,0);SendMessageW(e->field,WM_SETFONT,(WPARAM)uiFont,TRUE);if(e->title)SendMessageW(e->title,WM_SETFONT,(WPARAM)titleFont,TRUE);
 CreateWindowW(L"BUTTON",tr(e->floating?L"Copy":L"Save"),WS_CHILD|WS_VISIBLE|BS_PUSHBUTTON,8,180,90,28,h,(HMENU)2,GetModuleHandleW(nullptr),nullptr);
 CreateWindowW(L"BUTTON",tr(e->floating?L"Always on top":L"Cancel"),WS_CHILD|WS_VISIBLE|(e->floating?BS_AUTOCHECKBOX:BS_PUSHBUTTON),106,180,120,28,h,(HMENU)3,GetModuleHandleW(nullptr),nullptr);
 if(n){CreateWindowW(L"BUTTON",L"A",WS_CHILD|WS_VISIBLE|BS_PUSHBUTTON,232,180,34,28,h,(HMENU)5,GetModuleHandleW(nullptr),nullptr);CreateWindowW(L"BUTTON",L"×",WS_CHILD|WS_VISIBLE|BS_PUSHBUTTON,270,180,34,28,h,(HMENU)6,GetModuleHandleW(nullptr),nullptr);}
 if(n){CreateWindowW(L"BUTTON",L"",WS_CHILD|WS_VISIBLE|BS_OWNERDRAW,300,3,28,28,h,(HMENU)7,GetModuleHandleW(nullptr),nullptr);}
 for(int id:{2,3,5,6,7})modernizeButton(GetDlgItem(h,id));
 e->ready=true;return 0;}
 case WM_DRAWITEM:{auto d=(DRAWITEMSTRUCT*)l;auto n=e&&e->floating?noteById(e->id):nullptr;COLORREF paper=n?noteColor(n->color):baseColor();COLORREF ink=n?RGB(65,58,42):inkColor(),hi=n?RGB((GetRValue(paper)*9)/10,(GetGValue(paper)*9)/10,(GetBValue(paper)*9)/10):selectedColor();wstring label;int icon=0;bool active=false;switch(d->CtlID){case 2:label=tr(n?L"Copy":L"Save");break;case 3:if(n){label=tr(L"Always on top");active=n->floating;}else label=tr(L"Cancel");break;case 5:icon=14;break;case 6:icon=15;break;case 7:icon=10;break;default:return FALSE;}buttonFace(d,label,icon,false,active,paper,ink,hi);return TRUE;}
 case WM_PAINT:{PAINTSTRUCT ps;HDC dc=BeginPaint(h,&ps);RECT r;GetClientRect(h,&r);if(e&&e->floating){auto n=noteById(e->id);COLORREF c=noteColor(n?n->color:0);solid(dc,r,c);solid(dc,{12,39,r.right-12,40},RGB((GetRValue(c)*85)/100,(GetGValue(c)*85)/100,(GetBValue(c)*85)/100));}else solid(dc,r,baseColor());EndPaint(h,&ps);return 0;}
 case WM_GETMINMAXINFO:((MINMAXINFO*)l)->ptMinTrackSize={335,220};return 0;
 case WM_SIZE:if(e&&e->field){int x=LOWORD(l),y=HIWORD(l),top=12;if(e->title){MoveWindow(e->title,14,12,max(80,x-62),24,TRUE);MoveWindow(GetDlgItem(h,7),x-40,6,28,28,TRUE);top=48;}if(e->image){int imageH=max(40,min(140,(y-100)/2));MoveWindow(e->image,14,top,max(80,x-28),imageH,TRUE);top+=imageH+8;}MoveWindow(e->field,14,top,max(80,x-28),max(30,y-top-52),TRUE);MoveWindow(GetDlgItem(h,2),12,max(8,y-42),80,32,TRUE);MoveWindow(GetDlgItem(h,3),96,max(8,y-42),128,32,TRUE);if(e->floating){MoveWindow(GetDlgItem(h,5),x-78,max(8,y-42),30,32,TRUE);MoveWindow(GetDlgItem(h,6),x-42,max(8,y-42),30,32,TRUE);}}return 0;
 case WM_ERASEBKGND:if(e&&e->paper){RECT r;GetClientRect(h,&r);FillRect((HDC)w,&r,e->paper);return 1;}break;
 case WM_CTLCOLOREDIT:case WM_CTLCOLORSTATIC:if(e&&e->paper){auto n=noteById(e->id);SetTextColor((HDC)w,RGB(25,25,25));SetBkColor((HDC)w,noteColor(n?n->color:0));return (LRESULT)e->paper;}SetTextColor((HDC)w,inkColor());SetBkColor((HDC)w,panelColor());return (LRESULT)panelBrush;
 case WM_EXITSIZEMOVE:syncEditor(h,e);return 0;
 case WM_TIMER:if(w==1){KillTimer(h,1);syncEditor(h,e);}return 0;
 case WM_COMMAND:if(!e)break;
 if(e->floating&&e->ready&&(LOWORD(w)==1||LOWORD(w)==4)&&HIWORD(w)==EN_CHANGE){SetTimer(h,1,350,nullptr);return 0;}
 if(LOWORD(w)==2){wstring v=input(e->field);if(e->floating){syncEditor(h,e);auto n=noteById(e->id);if(n){Clip c=n->content;if(!v.empty())c.parts={textPart(v)};else if(auto p=imagePart(c)){Part img=*p;c.parts={move(img)};}copyPayload(c,false);}}else{if(editClip(e->original,v))DestroyWindow(h);else MessageBoxW(h,tr(L"Duplicate or missing item"),L"Open Clipboard Pro",MB_OK|MB_ICONWARNING);}return 0;}
 if(LOWORD(w)==3){if(e->floating){auto n=noteById(e->id);bool on=n?!n->floating:false;if(n)n->floating=on;InvalidateRect(GetDlgItem(h,3),nullptr,FALSE);SetWindowPos(h,on?HWND_TOPMOST:HWND_NOTOPMOST,0,0,0,0,SWP_NOMOVE|SWP_NOSIZE|SWP_NOACTIVATE);syncEditor(h,e);}else DestroyWindow(h);return 0;}
 if(e->floating&&LOWORD(w)==5){auto n=noteById(e->id);if(n){HMENU menu=CreatePopupMenu();const wchar_t* namesVI[]={L"Vàng",L"Xanh bạc hà",L"Xanh dương",L"Hồng",L"Tím",L"Trắng"};const wchar_t* namesEN[]={L"Yellow",L"Mint",L"Blue",L"Pink",L"Purple",L"White"};for(UINT i=0;i<6;i++)AppendMenuW(menu,MF_STRING|(i==n->color?MF_CHECKED:0),i+1,vietnamese?namesVI[i]:namesEN[i]);RECT r;GetWindowRect(GetDlgItem(h,5),&r);UINT id=TrackPopupMenu(menu,TPM_RETURNCMD|TPM_RIGHTBUTTON,r.left,r.bottom,0,h,nullptr);DestroyMenu(menu);if(id){n->color=id-1;auto old=e->paper;e->paper=CreateSolidBrush(noteColor(n->color));if(old)DeleteObject(old);RedrawWindow(h,nullptr,nullptr,RDW_INVALIDATE|RDW_ERASE|RDW_ALLCHILDREN);saveNotes();}}return 0;}
 if(e->floating&&LOWORD(w)==7){SendMessageW(h,WM_CLOSE,0,0);return 0;}
 if(e->floating&&LOWORD(w)==6){if(MessageBoxW(h,tr(L"Delete this note?"),tr(L"Delete note"),MB_YESNO|MB_ICONQUESTION)==IDYES){uint32_t id=e->id;notes.erase(remove_if(notes.begin(),notes.end(),[&](const Note& n){return n.id==id;}),notes.end());saveNotes();DestroyWindow(h);}return 0;}break;
 case WM_CLOSE:if(e&&e->floating){KillTimer(h,1);syncEditor(h,e,false);if(auto n=noteById(e->id))n->visible=false;saveNotes();}DestroyWindow(h);return 0;
 case WM_NCDESTROY:if(e){e->done=true;if(e->paper)DeleteObject(e->paper);if(e->floating){noteWindows.erase(e->id);delete e;}SetWindowLongPtrW(h,GWLP_USERDATA,0);}break;
 }
 return DefWindowProcW(h,m,w,l);
}
static void registerEditor(){WNDCLASSW wc{};wc.lpfnWndProc=editProc;wc.hInstance=GetModuleHandleW(nullptr);wc.lpszClassName=editorClass;wc.hCursor=LoadCursorW(nullptr,IDC_ARROW);wc.hbrBackground=(HBRUSH)(COLOR_WINDOW+1);RegisterClassW(&wc);}
static void showNote(uint32_t id,bool activate=true){auto n=noteById(id);if(!n)return;auto found=noteWindows.find(id);if(found!=noteWindows.end()){ShowWindow(found->second,SW_SHOW);if(activate)SetForegroundWindow(found->second);return;}registerEditor();Editor* e=new Editor;e->floating=true;e->id=id;
 RECT r=n->rect;bool saved=r.right-r.left>=335&&r.bottom-r.top>=220&&MonitorFromRect(&r,MONITOR_DEFAULTTONULL)!=nullptr;
 HWND h=CreateWindowExW((n->floating?WS_EX_TOPMOST:0)|WS_EX_TOOLWINDOW,editorClass,tr(L"Notes"),WS_POPUP|WS_THICKFRAME|WS_SYSMENU|WS_CLIPCHILDREN,saved?r.left:CW_USEDEFAULT,saved?r.top:CW_USEDEFAULT,saved?r.right-r.left:350,saved?r.bottom-r.top:290,nullptr,nullptr,GetModuleHandleW(nullptr),e);if(!h)return;applyWindowChrome(h);noteWindows[id]=h;n=noteById(id);if(n)n->visible=true;ShowWindow(h,activate?SW_SHOW:SW_SHOWNOACTIVATE);if(activate)SetFocus(e->field);saveNotes();}
static void createNote(const Clip* clip){if(!notesReadable||notes.size()>=200){MessageBoxW(window,tr(L"Could not save notes"),L"Open Clipboard Pro",MB_OK);return;}Note n;n.id=++noteCounter;if(clip){wstring text=clipText(*clip);if(auto p=imagePart(*clip))n.content.parts.push_back(*p);if(text.empty()&&n.content.parts.empty())text=label(*clip);n.content.parts.insert(n.content.parts.begin(),textPart(text));}else n.content.parts={textPart(L"")};notes.push_back(move(n));if(!saveNotes()){notes.pop_back();return;}showNote(notes.back().id);}
static void openEditor(int i,bool floating){if(i<0||(size_t)i>=history.size())return;if(floating){createNote(&history[i]);return;}if(!canEdit(history[i])){MessageBoxW(window,tr(L"Text only for editing"),L"Open Clipboard Pro",MB_OK);return;}registerEditor();Editor stack;stack.original=history[i];HWND h=CreateWindowExW(WS_EX_DLGMODALFRAME,editorClass,tr(L"Edit content"),WS_OVERLAPPED|WS_CAPTION|WS_SYSMENU|WS_THICKFRAME,CW_USEDEFAULT,CW_USEDEFAULT,470,370,window,nullptr,GetModuleHandleW(nullptr),&stack);if(!h)return;applyWindowChrome(h);ShowWindow(h,SW_SHOW);SetFocus(stack.field);EnableWindow(window,FALSE);MSG msg;while(!stack.done&&GetMessageW(&msg,nullptr,0,0)>0){TranslateMessage(&msg);DispatchMessageW(&msg);}EnableWindow(window,TRUE);SetForegroundWindow(window);}
static void notesMenu(){POINT p;GetCursorPos(&p);HMENU m=CreatePopupMenu();AppendMenuW(m,MF_STRING,1,tr(L"New note"));AppendMenuW(m,MF_SEPARATOR,0,nullptr);vector<uint32_t> ids;for(const auto& n:notes){wstring title=n.title.empty()?clipText(n.content):n.title;if(title.empty())title=tr(L"Notes");for(auto& c:title)if(c==L'\r'||c==L'\n')c=L' ';if(title.size()>60)title.resize(60);ids.push_back(n.id);AppendMenuW(m,MF_STRING,(UINT)ids.size()+1,title.c_str());}UINT cmd=TrackPopupMenu(m,TPM_RETURNCMD|TPM_RIGHTBUTTON,p.x,p.y,0,window,nullptr);DestroyMenu(m);if(cmd==1)createNote(nullptr);else if(cmd>1&&cmd-2<ids.size())showNote(ids[cmd-2]);}
static void closeNotesForQuit(){quitting=true;auto snapshot=noteWindows;for(const auto& x:snapshot){auto e=(Editor*)GetWindowLongPtrW(x.second,GWLP_USERDATA);syncEditor(x.second,e,false);}saveNotes();for(const auto& x:snapshot)DestroyWindow(x.second);}
static void drawPin(HDC dc,int x,int y,COLORREF color,bool filled){glyph(dc,x,y,6,color,filled);}
static void toggleRowFavorite(int i){
 if(!historyReadable||i<0||(size_t)i>=history.size())return;
 bool old=history[i].fav;history[i].fav=!old;
 if(!save()){history[i].fav=old;SetWindowTextW(status,tr(L"Could not save history"));return;}
 refresh();
}
static constexpr int rowActionWidth=64;
static void deselectAllRows(HWND h){explicitlyDeselected=true;listSel.assign(filtered.size(),0);listCaret=-1;listAnchor=-1;details();SetWindowTextW(status,local(L"Đã bỏ chọn tất cả",L"All items deselected"));if(h)InvalidateRect(h,nullptr,FALSE);}
static void invalidateHoverRow(HWND h,int row){RECT r{};if(row>=0&&SendMessageW(h,LB_GETITEMRECT,row,(LPARAM)&r)!=LB_ERR)InvalidateRect(h,&r,FALSE);}
static void paintListboxUnusedBg(HWND h,HDC dc){
 RECT rc{};GetClientRect(h,&rc);
 LRESULT count=SendMessageW(h,LB_GETCOUNT,0,0);
 int bottom=0;
 if(count>0){RECT last{};if(SendMessageW(h,LB_GETITEMRECT,count-1,(LPARAM)&last)!=LB_ERR)bottom=max(0,(int)last.bottom);}
 if(bottom<rc.bottom){RECT unused{rc.left,bottom,rc.right,rc.bottom};wallpaperSurface(dc,unused,h);}
}
static void stepSmoothListScroll(HWND h,int& pending){
 if(pending==0){KillTimer(h,91);return;}
 int count=(int)SendMessageW(h,LB_GETCOUNT,0,0);
 if(count<=0){pending=0;KillTimer(h,91);return;}
 int top=(int)SendMessageW(h,LB_GETTOPINDEX,0,0);
 RECT rc{};GetClientRect(h,&rc);
 int itemH=max(1,(int)SendMessageW(h,LB_GETITEMHEIGHT,0,0));
 int visibleRows=max(1,(int)(rc.bottom-rc.top)/itemH);
 int maxTop=max(0,count-visibleRows);
 int step=(pending>0)?(pending>4?2:1):(pending<-4?-2:-1);
 int nextTop=max(0,min(maxTop,top-step));
 pending-=step;
 if(nextTop!=top){
  SendMessageW(h,LB_SETTOPINDEX,nextTop,0);
  InvalidateRect(h,nullptr,FALSE);
 }else{
  pending=0;
 }
 if(pending==0)KillTimer(h,91);
}
static void handleSmoothListWheel(HWND h,WPARAM w,int& carry){
 int delta=GET_WHEEL_DELTA_WPARAM(w);
 if(!delta)return;
 if((delta>0&&carry<0)||(delta<0&&carry>0))carry=0;
 carry+=delta;
 constexpr int kStepDelta=60;int steps=carry/kStepDelta;
 if(steps==0)return;
 carry-=steps*kStepDelta;
 steps=max(-3,min(3,steps));
 int count=(int)SendMessageW(h,LB_GETCOUNT,0,0);
 if(count<=0)return;
 int top=(int)SendMessageW(h,LB_GETTOPINDEX,0,0);
 RECT rc{};GetClientRect(h,&rc);
 int itemH=max(1,(int)SendMessageW(h,LB_GETITEMHEIGHT,0,0));
 int visibleRows=max(1,(int)(rc.bottom-rc.top)/itemH);
 int maxTop=max(0,count-visibleRows);
 int nextTop=max(0,min(maxTop,top-steps));
 if(nextTop!=top){
  SendMessageW(h,LB_SETTOPINDEX,nextTop,0);
  InvalidateRect(h,nullptr,FALSE);
 }
}
static void handleSmoothListWheel(HWND h,WPARAM w,int& carry,int& pending){
 int delta=GET_WHEEL_DELTA_WPARAM(w);
 if(!delta)return;
 if((delta>0&&carry<0)||(delta<0&&carry>0)){carry=0;pending=0;}
 carry+=delta;
 constexpr int kStepDelta=60;
 int steps=carry/kStepDelta;
 if(steps==0)return;
 carry-=steps*kStepDelta;
 bool wasIdle=(pending==0);
 pending=max(-12,min(12,pending+steps));
 if(wasIdle)stepSmoothListScroll(h,pending);
 if(pending!=0)SetTimer(h,91,16,nullptr);
}
static int clipListMaxScroll(HWND h){
 if(!h)return 0;
 RECT rc{};GetClientRect(h,&rc);
 int viewH=max(1,(int)(rc.bottom-rc.top));
 int total=(int)filtered.size()*max(1,rowHeight);
 return max(0,total-viewH);
}
static void syncClipListScrollBar(HWND h){
 if(!h)return;
 RECT rc{};GetClientRect(h,&rc);
 int viewH=max(1,(int)(rc.bottom-rc.top));
 int total=(int)filtered.size()*max(1,rowHeight);
 int maxS=max(0,total-viewH);
 listScrollY=max(0.0,min((double)maxS,listScrollY));
 SCROLLINFO si{sizeof(si),SIF_RANGE|SIF_PAGE|SIF_POS,0,max(0,total-1),(UINT)viewH,(int)round(listScrollY),0};
 SetScrollInfo(h,SB_VERT,&si,TRUE);
}
static void clipListEnsureVisible(HWND h,int row){
 if(!h||row<0||(size_t)row>=filtered.size())return;
 RECT rc{};GetClientRect(h,&rc);
 int viewH=max(1,(int)(rc.bottom-rc.top));
 int rh=max(1,rowHeight);
 double topY=(double)row*rh,botY=(double)(row+1)*rh;
 if(topY<listScrollY)listScrollY=topY;
 else if(botY>listScrollY+viewH)listScrollY=botY-viewH;
 syncClipListScrollBar(h);
 InvalidateRect(h,nullptr,FALSE);
}
static int clipListRowAt(int y){
 int rh=max(1,rowHeight);
 int idx=(int)floor((y+listScrollY)/rh);
 return (idx>=0&&(size_t)idx<filtered.size())?idx:-1;
}
static void invalidateClipRow(HWND h,int row){
 if(!h||row<0||(size_t)row>=filtered.size())return;
 RECT rc{};GetClientRect(h,&rc);
 int rh=max(1,rowHeight),sy=(int)round(listScrollY);
 RECT r{0,row*rh-sy,rc.right,(row+1)*rh-sy};
 if(r.bottom>0&&r.top<rc.bottom)InvalidateRect(h,&r,FALSE);
}
static void paintClipList(HWND h){
 PAINTSTRUCT ps;HDC hdc=BeginPaint(h,&ps);
 RECT rc{};GetClientRect(h,&rc);
 if(rc.right<=0||rc.bottom<=0){EndPaint(h,&ps);return;}
 {
  DoubleBuf db(hdc,rc);HDC dc=db.dc();
  wallpaperSurface(dc,rc,h);
  int rh=max(1,rowHeight),sy=(int)round(listScrollY);
  int n=(int)min(filtered.size(),filteredMeta.size());
  if(n>0){
   int first=max(0,sy/rh);
   int last=min(n-1,(sy+(int)rc.bottom)/rh+1);
   bool wp=hasWallpaper(),lt=lightTheme();
   COLORREF acc=accent(),pan=panelColor(),ink=inkColor(),mut=muted();
   COLORREF selC=blendColor(blendColor(pan,ink,lt?0.07:0.11),acc,0.08);
   COLORREF hovC=blendColor(pan,ink,lt?0.04:0.05);
   BYTE selA=wp?225:255,hovA=wp?200:240,defA=wp?172:215,thA=lt?12:18;
   {
    using namespace Gdiplus;
    Graphics g(dc);
    g.SetSmoothingMode(SmoothingModeHighQuality);
    g.SetPixelOffsetMode(PixelOffsetModeHighQuality);
    g.SetCompositingQuality(CompositingQualityHighQuality);
    for(int idx=first;idx<=last;idx++){
     int top=idx*rh-sy;
     RECT q{2,top+4,rc.right-2,top+rh-4};
     bool chosen=(size_t)idx<listSel.size()&&listSel[idx]!=0;
     bool hover=(idx==hoverRow);
     if(chosen)fillRoundedG(g,q,selC,selA,13);
     else fillRoundedG(g,q,hover?hovC:pan,hover?hovA:defA,13);
     int mid=top+rh/2;
     RECT thumb{12,mid-20,52,mid+20};
     fillRoundedG(g,thumb,ink,thA,10);
    }
   }
   for(int idx=first;idx<=last;idx++){
    int top=idx*rh-sy;
    bool hover=(idx==hoverRow);
    int mid=top+rh/2;
    RECT thumb{12,mid-20,52,mid+20};
    const auto& c=history[filtered[idx]];
    const auto& rm=filteredMeta[idx];
    if(rm.hasImage||rm.hasFile){RECT inner=thumb;InflateRect(&inner,-3,-3);if(!drawThumb(dc,inner,c))glyph(dc,32,mid,rm.hasImage?33:35,mut,false,rm.hasImage?0.92f:0.90f);}
    else glyph(dc,32,mid,34,mut,false,0.90f);
    bool twoLine=(rh>=78);
    int kindTop=top+10, metaBot=top+rh-9;
    textAt(dc,{62,kindTop,rc.right-138,kindTop+14},rm.kind,smallFont,mut);
    if(c.fav){
     auto oldF=SelectObject(dc,smallFont);SIZE ks{};GetTextExtentPoint32W(dc,rm.kind.c_str(),(int)rm.kind.size(),&ks);SelectObject(dc,oldF);
     glyph(dc,min((int)rc.right-142,62+(int)ks.cx+10),kindTop+7,4,RGB(245,200,66),true,0.52f);
    }
    wstring age=relativeAge(c);
    if(!age.empty())textAt(dc,{rc.right-138,kindTop,rc.right-14,kindTop+14},age,smallFont,mut,DT_RIGHT|DT_SINGLELINE|DT_VCENTER|DT_NOPREFIX);
    if(twoLine){
     textAt(dc,{62,kindTop+15,rc.right-64,metaBot-16},rm.title,rowFont,ink,DT_LEFT|DT_WORDBREAK|DT_END_ELLIPSIS|DT_NOPREFIX);
    }else{
     textAt(dc,{62,mid-9,rc.right-64,mid+9},rm.title,rowFont,ink);
    }
    textAt(dc,{62,metaBot-14,rc.right-64,metaBot},rm.meta,smallFont,mut);
    int actY=twoLine?(mid+4):(mid+10);
    if(c.fav||hover)glyph(dc,rc.right-46,actY,4,c.fav?RGB(245,200,66):mut,c.fav,0.74f);
    if(c.pin||hover)glyph(dc,rc.right-18,actY,6,c.pin?ink:mut,c.pin!=0,0.74f);
   }
  }
 }
 EndPaint(h,&ps);
}
static LRESULT CALLBACK clipListProc(HWND h,UINT m,WPARAM w,LPARAM l){
 static bool suppressPasteUp=false,actionPress=false,modifiedClick=false;
 switch(m){
 case WM_ERASEBKGND:return 1;
 case LB_GETCOUNT:return (LRESULT)filtered.size();
 case LB_GETCURSEL:case LB_GETCARETINDEX:return (LRESULT)listCaret;
 case LB_SETCARETINDEX:if((int)w>=0&&(size_t)w<filtered.size())listCaret=(int)w;return 0;
 case LB_GETSEL:return ((int)w>=0&&(size_t)w<listSel.size())?(listSel[w]?1:0):LB_ERR;
 case LB_GETSELCOUNT:{LRESULT c=0;for(size_t j=0;j<min(listSel.size(),filtered.size());j++)if(listSel[j])c++;return c;}
 case LB_SETSEL:{if(listSel.size()!=filtered.size())listSel.assign(filtered.size(),0);BYTE v=w?1:0;int idx=(int)l;if(idx==-1){listSel.assign(filtered.size(),v);if(!v){listCaret=-1;listAnchor=-1;}else if(!filtered.empty()){listCaret=0;listAnchor=0;}}else if(idx>=0&&(size_t)idx<listSel.size()){listSel[idx]=v;if(v){listCaret=idx;listAnchor=idx;}}explicitlyDeselected=false;details();InvalidateRect(h,nullptr,FALSE);return 0;}
 case WM_PAINT:paintClipList(h);return 0;
 case WM_SIZE:syncClipListScrollBar(h);InvalidateRect(h,nullptr,FALSE);return 0;
 case WM_MOUSEWHEEL:{
  int delta=GET_WHEEL_DELTA_WPARAM(w);
  if(!delta)return 0;
  UINT sysLines=3;SystemParametersInfoW(SPI_GETWHEELSCROLLLINES,0,&sysLines,0);
  RECT rc{};GetClientRect(h,&rc);
  double pxPerNotch=(sysLines==WHEEL_PAGESCROLL)?(double)max(1,(int)(rc.bottom-rc.top)):(double)max(1U,sysLines)*28.0;
  int maxS=clipListMaxScroll(h);
  double nextY=max(0.0,min((double)maxS,listScrollY-(double)delta*pxPerNotch/(double)WHEEL_DELTA));
  if(nextY!=listScrollY){
   listScrollY=nextY;
   syncClipListScrollBar(h);
   InvalidateRect(h,nullptr,FALSE);
  }
  return 0;
 }
 case WM_VSCROLL:{
  SCROLLINFO si{sizeof(si),SIF_ALL};GetScrollInfo(h,SB_VERT,&si);
  int maxS=clipListMaxScroll(h);
  int rh=max(1,rowHeight);
  RECT rc{};GetClientRect(h,&rc);
  int page=max(rh,(int)(rc.bottom-rc.top)-rh);
  double nextY=listScrollY;
  switch(LOWORD(w)){
  case SB_THUMBTRACK:case SB_THUMBPOSITION:nextY=max(0.0,min((double)maxS,(double)si.nTrackPos));break;
  case SB_LINEUP:nextY=max(0.0,listScrollY-rh);break;
  case SB_LINEDOWN:nextY=min((double)maxS,listScrollY+rh);break;
  case SB_PAGEUP:nextY=max(0.0,listScrollY-page);break;
  case SB_PAGEDOWN:nextY=min((double)maxS,listScrollY+page);break;
  case SB_TOP:nextY=0.0;break;
  case SB_BOTTOM:nextY=(double)maxS;break;
  default:return 0;
  }
  if(nextY!=listScrollY){listScrollY=nextY;syncClipListScrollBar(h);InvalidateRect(h,nullptr,FALSE);}
  return 0;
 }
 case WM_MOUSEMOVE:{
  TRACKMOUSEEVENT t{sizeof(t),TME_LEAVE,h,0};TrackMouseEvent(&t);
  int row=clipListRowAt((short)HIWORD(l));
  if(row!=hoverRow){int old=hoverRow;hoverRow=row;invalidateClipRow(h,old);invalidateClipRow(h,row);}
  return 0;
 }
 case WM_MOUSELEAVE:{int old=hoverRow;hoverRow=-1;invalidateClipRow(h,old);return 0;}
 case WM_LBUTTONDOWN:case WM_LBUTTONDBLCLK:{
  SetFocus(h);
  int x=(short)LOWORD(l),y=(short)HIWORD(l);
  int row=clipListRowAt(y);
  RECT rc{};GetClientRect(h,&rc);
  explicitlyDeselected=false;
  bool ctrl=(w&MK_CONTROL)!=0,shift=(w&MK_SHIFT)!=0;
  if(m==WM_LBUTTONDOWN){suppressPasteUp=false;actionPress=false;modifiedClick=ctrl||shift;}
  if(m==WM_LBUTTONDBLCLK&&singleClickPaste)suppressPasteUp=true;
  if(row<0)return 0;
  if(!ctrl&&!shift&&x>=rc.right-rowActionWidth&&x<rc.right){
   actionPress=true;
   if(m==WM_LBUTTONDOWN){int i=(int)filtered[row];if(x<rc.right-32)toggleRowFavorite(i);else togglePin(i);}
   return 0;
  }
  if(listSel.size()!=filtered.size())listSel.assign(filtered.size(),0);
  if(shift){
   int anchor=(listAnchor>=0&&(size_t)listAnchor<filtered.size())?listAnchor:row;
   if(!ctrl)listSel.assign(filtered.size(),0);
   for(int k=min(anchor,row);k<=max(anchor,row);k++)listSel[k]=1;
   listCaret=row;listAnchor=anchor;
  }else if(ctrl){
   listSel[row]=listSel[row]?0:1;listCaret=row;listAnchor=row;
  }else{
   if(m==WM_LBUTTONDBLCLK&&!singleClickPaste){
    if(!listSel[row])selectOne(h,row);
    copySelection(true);
    return 0;
   }
   if(!(listSel[row]&&selectedIndices().size()>1))selectOne(h,row);
  }
  details();InvalidateRect(h,nullptr,FALSE);
  return 0;
 }
 case WM_LBUTTONUP:{
  if(modifiedClick||(w&(MK_CONTROL|MK_SHIFT))){modifiedClick=false;details();InvalidateRect(h,nullptr,FALSE);return 0;}
  if(actionPress){actionPress=false;return 0;}
  int x=(short)LOWORD(l),y=(short)HIWORD(l);
  int row=clipListRowAt(y);
  RECT rc{};GetClientRect(h,&rc);
  if(row>=0&&x<rc.right-rowActionWidth&&IsWindowVisible(window)){
   if(singleClickPaste){if(!suppressPasteUp)paste((int)filtered[row]);}
   else if(copyClip((int)filtered[row]))SetWindowTextW(status,tr(L"Copied"));
  }
  return 0;
 }
 case WM_RBUTTONUP:{
  int row=clipListRowAt((short)HIWORD(l));
  if(row>=0){
   if((size_t)row>=listSel.size()||!listSel[row])selectOne(h,row);
   else listCaret=row;
   details();InvalidateRect(h,nullptr,FALSE);
   int i=selected();
   if(i>=0){
    POINT p;GetCursorPos(&p);HMENU menu=CreatePopupMenu();bool hasText=!clipText(history[i]).empty();
    AppendMenuW(menu,MF_STRING,COPY,tr(L"Copy"));AppendMenuW(menu,MF_STRING,PASTE,tr(L"Direct paste"));
    if(hasText)AppendMenuW(menu,MF_STRING,PASTE_PLAIN,local(L"Dán văn bản thuần",L"Paste as plain text"));
    AppendMenuW(menu,MF_STRING,UI_PREVIEW,tr(L"Preview"));
    if(hasText){HMENU tf=CreatePopupMenu();AppendMenuW(tf,MF_STRING,COPY_TRIM,local(L"Sao chép đã bỏ khoảng trắng thừa",L"Copy trimmed"));AppendMenuW(tf,MF_STRING,COPY_UPPER,local(L"Sao chép CHỮ HOA",L"Copy UPPERCASE"));AppendMenuW(tf,MF_STRING,COPY_LOWER,local(L"Sao chép chữ thường",L"Copy lowercase"));AppendMenuW(menu,MF_POPUP,(UINT_PTR)tf,local(L"Biến đổi văn bản",L"Transform text"));}
    AppendMenuW(menu,MF_SEPARATOR,0,nullptr);
    AppendMenuW(menu,MF_STRING|(canEdit(history[i])?0:MF_GRAYED),EDIT_CONTENT,tr(L"Edit content"));
    AppendMenuW(menu,MF_STRING,UI_RENAME,local(L"Đổi tên gợi nhớ",L"Rename clipping"));
    AppendMenuW(menu,MF_STRING,PIN,tr(history[i].pin?L"Unpin":L"Pin to top"));
    AppendMenuW(menu,MF_STRING,FAV,tr(L"Favorite"));
    AppendMenuW(menu,MF_STRING,FLOAT_NOTE,tr(L"Open floating window"));
    AppendMenuW(menu,MF_SEPARATOR,0,nullptr);
    AppendMenuW(menu,MF_STRING,QUEUE_ADD,tr(L"Add to queue"));AppendMenuW(menu,MF_STRING,QUEUE_VIEW,tr(L"Queue"));AppendMenuW(menu,MF_STRING,QUEUE_NEXT,tr(L"Paste next"));AppendMenuW(menu,MF_STRING,QUEUE_CLEAR,tr(L"Clear queue"));
    AppendMenuW(menu,MF_SEPARATOR,0,nullptr);
    AppendMenuW(menu,MF_STRING,BULK_DELETE,local(L"Chọn nhiều mục để xóa…",L"Select multiple to delete…"));
    AppendMenuW(menu,MF_STRING,DEL,tr(L"Delete"));
    UINT cmd=TrackPopupMenu(menu,TPM_RETURNCMD|TPM_RIGHTBUTTON,p.x,p.y,0,window,nullptr);DestroyMenu(menu);
    if(cmd)SendMessageW(window,WM_COMMAND,cmd,0);
   }
  }
  return 0;
 }
 case WM_KEYDOWN:{
  if(w==VK_RETURN){copySelection(true);return 0;}
  if(w=='D'&&(GetKeyState(VK_CONTROL)&0x8000)&&!(GetKeyState(VK_MENU)&0x8000)&&!(GetKeyState(VK_SHIFT)&0x8000)){deselectAllRows(h);return 0;}
  if(w=='A'&&(GetKeyState(VK_CONTROL)&0x8000)){explicitlyDeselected=false;listSel.assign(filtered.size(),1);if(!filtered.empty()){listCaret=0;listAnchor=0;}details();InvalidateRect(h,nullptr,FALSE);return 0;}
  if(!filtered.empty()&&(w==VK_UP||w==VK_DOWN||w==VK_PRIOR||w==VK_NEXT||w==VK_HOME||w==VK_END)){
   int cur=listCaret>=0?listCaret:0;
   RECT rc{};GetClientRect(h,&rc);int pageRows=max(1,(int)(rc.bottom-rc.top)/max(1,rowHeight));
   int next=cur;
   if(w==VK_UP)next=max(0,cur-1);
   else if(w==VK_DOWN)next=min((int)filtered.size()-1,cur+1);
   else if(w==VK_PRIOR)next=max(0,cur-pageRows);
   else if(w==VK_NEXT)next=min((int)filtered.size()-1,cur+pageRows);
   else if(w==VK_HOME)next=0;
   else if(w==VK_END)next=(int)filtered.size()-1;
   selectOne(h,next);clipListEnsureVisible(h,next);details();return 0;
  }
  break;
 }
 }
 return DefWindowProcW(h,m,w,l);
}
static void registerClipListClass(){
 static bool done=false;if(done)return;done=true;
 WNDCLASSW wc{};wc.style=CS_DBLCLKS;wc.lpfnWndProc=clipListProc;wc.hInstance=GetModuleHandleW(nullptr);
 wc.lpszClassName=L"OCPClipList";wc.hCursor=LoadCursorW(nullptr,IDC_ARROW);
 RegisterClassW(&wc);
}
static LRESULT CALLBACK inlineQueueProc(HWND h,UINT m,WPARAM w,LPARAM l,UINT_PTR,DWORD_PTR){
 static int wheelCarry=0,wheelPending=0;
 if(m==WM_ERASEBKGND){paintListboxUnusedBg(h,(HDC)w);return 1;}
 if(m==WM_MOUSEWHEEL){handleSmoothListWheel(h,w,wheelCarry,wheelPending);return 0;}if(m==WM_TIMER&&w==91){stepSmoothListScroll(h,wheelPending);return 0;}
 if(m==WM_MOUSEMOVE){TRACKMOUSEEVENT t{sizeof(t),TME_LEAVE,h,0};TrackMouseEvent(&t);LRESULT hit=SendMessageW(h,LB_ITEMFROMPOINT,0,l);int row=HIWORD(hit)?-1:LOWORD(hit);if(row!=queueHoverRow){int old=queueHoverRow;queueHoverRow=row;invalidateHoverRow(h,old);invalidateHoverRow(h,row);}}
 if(m==WM_MOUSELEAVE){int old=queueHoverRow;queueHoverRow=-1;invalidateHoverRow(h,old);}
 if(m==WM_LBUTTONDBLCLK){LRESULT i=SendMessageW(h,LB_GETCURSEL,0,0);if(i>=0&&(size_t)i<serialQueue.size())pastePayload(serialQueue[(size_t)i]);return 0;}
 if(m==WM_NCDESTROY){KillTimer(h,91);wheelCarry=0;wheelPending=0;RemoveWindowSubclass(h,inlineQueueProc,2);}
 return DefSubclassProc(h,m,w,l);
}
static LRESULT CALLBACK statusSubclass(HWND h,UINT m,WPARAM w,LPARAM l,UINT_PTR,DWORD_PTR){
 LRESULT r=DefSubclassProc(h,m,w,l);
 if(m==WM_SETTEXT&&window&&IsWindow(window)){RECT rc{};GetClientRect(window,&rc);if(rc.bottom>36){RECT ft{0,rc.bottom-38,rc.right,rc.bottom};InvalidateRect(window,&ft,FALSE);}}
 if(m==WM_NCDESTROY)RemoveWindowSubclass(h,statusSubclass,3);
 return r;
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
static wstring scAction(const Shortcut& s){if(s.id==1)return vietnamese?L"Mở / ẩn clipboard":L"Show / hide clipboard";if(s.id==4)return vietnamese?L"Sao chép (phím tắt tùy chọn)":L"Copy (custom shortcut)";if(s.id==5)return vietnamese?L"Dán (phím tắt tùy chọn)":L"Paste (custom shortcut)";if(s.id==6)return vietnamese?L"Cắt (phím tắt tùy chọn)":L"Cut (custom shortcut)";if(s.id==7)return vietnamese?L"Chọn tất cả (phím tắt tùy chọn)":L"Select All (custom shortcut)";if(s.id==2)return tr(L"Plain text");if(s.id==3)return tr(L"Paste next");return (s.id<20?(vietnamese?L"Mục gần đây ":L"Recent "):(vietnamese?L"Yêu thích ":L"Favorite "))+to_wstring(s.id%10+1);}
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
 case WM_GETMINMAXINFO:((MINMAXINFO*)l)->ptMinTrackSize={430,320};return 0;
 case WM_SIZE:{int x=LOWORD(l),y=HIWORD(l);if(GetDlgItem(h,OCP_SC_ACTION)){MoveWindow(GetDlgItem(h,OCP_SC_ACTION),12,34,max(180,x-24),280,TRUE);MoveWindow(GetDlgItem(h,OCP_SC_KEY),12,73,max(150,x/2-20),260,TRUE);MoveWindow(GetDlgItem(h,OCP_SC_RECORD),x/2+5,72,max(150,x/2-17),28,TRUE);MoveWindow(GetDlgItem(h,OCP_SC_INFO),12,223,max(180,x-24),max(40,y-235),TRUE);}return 0;}
 case WM_COMMAND:{int id=LOWORD(w),i=scSelection(h);if(id==OCP_SC_ACTION&&HIWORD(w)==CBN_SELCHANGE&&i>=0){stopRecord(h);scSetFields(h,shortcuts[i]);}
 if(id==OCP_SC_RECORD){if(recordingShortcut)stopRecord(h);else{suspendShortcuts();recordingShortcut=true;SetDlgItemTextW(h,OCP_SC_RECORD,vietnamese?L"Nhấn tổ hợp…":L"Press keys…");SetFocus(GetDlgItem(h,OCP_SC_RECORD));}return 0;}
 if(id==OCP_SC_SAVE&&i>=0&&(size_t)i<shortcuts.size()){stopRecord(h);int j=(int)SendDlgItemMessageW(h,OCP_SC_KEY,CB_GETCURSEL,0,0);if(j<0)return 0;Shortcut s{shortcuts[i].id,0,(UINT)SendDlgItemMessageW(h,OCP_SC_KEY,CB_GETITEMDATA,j,0),IsDlgButtonChecked(h,OCP_SC_ENABLED)==BST_CHECKED};if(IsDlgButtonChecked(h,OCP_SC_CTRL)==BST_CHECKED)s.mods|=MOD_CONTROL;if(IsDlgButtonChecked(h,OCP_SC_ALT)==BST_CHECKED)s.mods|=MOD_ALT;if(IsDlgButtonChecked(h,OCP_SC_SHIFT)==BST_CHECKED)s.mods|=MOD_SHIFT;if(IsDlgButtonChecked(h,OCP_SC_WIN)==BST_CHECKED)s.mods|=MOD_WIN;bool ok=applyShortcut(i,s);SetDlgItemTextW(h,OCP_SC_INFO,ok?(vietnamese?L"Đã lưu":L"Saved"):(vietnamese?L"Trùng hoặc không khả dụng; giữ phím cũ":L"Conflict or unavailable; old shortcut kept"));refresh();return 0;}
 if(id==OCP_SC_RESET){stopRecord(h);suspendShortcuts();shortcuts=defaultShortcuts();registerShortcuts();saveShortcuts();if(i>=0)scSetFields(h,shortcuts[i]);refresh();return 0;}
 if(id==OCP_SC_CLOSE){DestroyWindow(h);return 0;}break;}
 case WM_CLOSE:DestroyWindow(h);return 0;
 case WM_DESTROY:stopRecord(h);shortcutWindow=nullptr;return 0;
 }return DefWindowProcW(h,m,w,l);}
static void openShortcuts(){if(shortcutWindow){SetForegroundWindow(shortcutWindow);return;}WNDCLASSW wc{};wc.lpfnWndProc=shortcutProc;wc.hInstance=GetModuleHandleW(nullptr);wc.lpszClassName=L"OCPShortcutSettings";wc.hCursor=LoadCursorW(nullptr,IDC_ARROW);wc.hbrBackground=(HBRUSH)(COLOR_BTNFACE+1);RegisterClassW(&wc);shortcutWindow=CreateWindowExW(WS_EX_TOOLWINDOW,wc.lpszClassName,tr(L"Shortcuts"),WS_OVERLAPPED|WS_CAPTION|WS_SYSMENU|WS_THICKFRAME|WS_MAXIMIZEBOX,CW_USEDEFAULT,CW_USEDEFAULT,430,320,window,nullptr,wc.hInstance,nullptr);if(shortcutWindow){styleLegacyWindow(shortcutWindow);ShowWindow(shortcutWindow,SW_SHOW);}}
enum { Q_LIST=800,Q_UP,Q_DOWN,Q_REMOVE,Q_NEXT,Q_CLEAR,Q_CLOSE };
static void refreshQueue(){
 for(HWND list : {queueList,inlineQueue}){if(!list||!IsWindow(list))continue;
 LRESULT selected=SendMessageW(list,LB_GETCURSEL,0,0);
 SendMessageW(list,WM_SETREDRAW,FALSE,0);SendMessageW(list,LB_RESETCONTENT,0,0);
 for(size_t i=0;i<serialQueue.size();i++){wstring s=displayLabel(serialQueue[i]);for(auto& c:s)if(c==L'\r'||c==L'\n'||c==L'\t')c=L' ';if(s.size()>180)s.resize(180);s=to_wstring(i+1)+L". "+s;SendMessageW(list,LB_ADDSTRING,0,(LPARAM)s.c_str());}
 if(!serialQueue.empty())SendMessageW(list,LB_SETCURSEL,min((size_t)max((LRESULT)0,selected),serialQueue.size()-1),0);
 SendMessageW(list,WM_SETREDRAW,TRUE,0);InvalidateRect(list,nullptr,TRUE);
}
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
static void openQueue(){if(queueWindow){ShowWindow(queueWindow,SW_RESTORE);SetForegroundWindow(queueWindow);return;}WNDCLASSW wc{};wc.lpfnWndProc=queueProc;wc.hInstance=GetModuleHandleW(nullptr);wc.lpszClassName=L"OCPQueueWindow";wc.hCursor=LoadCursorW(nullptr,IDC_ARROW);wc.hbrBackground=(HBRUSH)(COLOR_BTNFACE+1);RegisterClassW(&wc);queueWindow=CreateWindowExW(WS_EX_TOOLWINDOW,wc.lpszClassName,tr(L"Queue"),WS_OVERLAPPED|WS_CAPTION|WS_SYSMENU|WS_THICKFRAME,CW_USEDEFAULT,CW_USEDEFAULT,455,355,window,nullptr,wc.hInstance,nullptr);if(queueWindow){styleLegacyWindow(queueWindow);ShowWindow(queueWindow,SW_SHOW);}}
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
 if(merged.size()<=10000&&estimatedEncodedSize(merged)<=cap){Bytes enc=encode(merged);if(enc.size()<=cap&&writeEncrypted(path,enc)){history.swap(merged);pinCounter=nextPin;ok=true;refresh();}}
 }}
 MessageBoxW(window,ok?(vietnamese?L"Hoàn thành":L"Completed"):(vietnamese?L"Thất bại. Kiểm tra dung lượng và tài khoản Windows.":L"Failed. Check storage limits and Windows account."),L"Open Clipboard Pro",MB_OK|(ok?MB_ICONINFORMATION:MB_ICONWARNING));
}
enum { SO_ENABLE=900,SO_THEME,SO_VOLUME,SO_COPY,SO_PASTE,SO_DIRECT,SO_SELECT_ALL,SO_CUT,SO_LISTEN_COPY,SO_LISTEN_PASTE,SO_LISTEN_DIRECT,SO_LISTEN_SELECT_ALL,SO_LISTEN_CUT,SO_DONE,SO_INFO,SO_VOLUME_LABEL,SO_SYSTEM };
static void soundStatus(HWND h,bool ok=true){SetDlgItemTextW(h,SO_INFO,ok?(vietnamese?L"Âm phím tắt nhận biết Ctrl+X, Ctrl+A, Ctrl+V / Shift+Insert, không xác nhận thao tác thành công. Không lưu phím hay văn bản.":L"Shortcut cues observe Ctrl+X, Ctrl+A, Ctrl+V / Shift+Insert, not action completion. No keys or text stored."):(vietnamese?L"Không bật được nhận biết phím tắt.":L"Could not enable shortcut sound observer."));}
static LRESULT CALLBACK soundProc(HWND h,UINT m,WPARAM w,LPARAM l){switch(m){
 case WM_CREATE:{
 scControl(h,L"BUTTON",local(L"Bật âm thanh",L"Enable sounds"),BS_AUTOCHECKBOX,SO_ENABLE,14,12,350,24);CheckDlgButton(h,SO_ENABLE,soundEnabled?BST_CHECKED:BST_UNCHECKED);
 scControl(h,L"STATIC",local(L"Chủ đề",L"Theme"),0,0,14,43,90,24);
 HWND cb=scControl(h,L"COMBOBOX",L"",CBS_DROPDOWNLIST|WS_VSCROLL,SO_THEME,110,40,290,220);
 const wchar_t* en[]={L"Minimal",L"Mechanical",L"Digital",L"Water",L"Bell",L"Wood",L"Glass",L"Bubble",L"Retro 8-bit",L"Soft Piano",L"Marimba",L"Crystal",L"Space",L"Zen",L"Typewriter",L"Camera",L"Rubber Pop",L"Cyber",L"Soft Chime",L"Bamboo",L"Starship Console",L"Warp Jump",L"Hologram",L"Alien Signal",L"Neon Grid",L"Arcade Coin",L"Pixel Quest",L"Combo Bonus",L"Tiny Robot",L"Synth Bass",L"Mechanical Keyboard",L"Film Shutter",L"Clockwork",L"Magnetic Snap",L"Ceramic Tap",L"Paper Fold",L"Rain on Glass",L"Deep Ocean",L"Bamboo Forest",L"Firefly",L"Velvet Rhodes",L"Kalimba",L"Harp Glissando",L"Music Box",L"Temple Bowl",L"Steel Tongue Drum",L"Luxury Chime",L"Magic Spark",L"Cartoon Bounce",L"Jelly Pop"};const wchar_t* vi[]={L"Tối giản",L"Cơ học",L"Kỹ thuật số",L"Giọt nước",L"Chuông nhẹ",L"Gõ gỗ",L"Thủy tinh",L"Bong bóng",L"Game 8-bit",L"Piano nhẹ",L"Marimba",L"Pha lê",L"Không gian",L"Thiền",L"Máy đánh chữ",L"Máy ảnh",L"Bật nảy",L"Cyber",L"Chuông gió",L"Ống tre",L"Bảng điều khiển tàu vũ trụ",L"Nhảy siêu không gian",L"Hologram",L"Tín hiệu ngoài hành tinh",L"Lưới neon",L"Xu arcade",L"Phiêu lưu pixel",L"Thưởng combo",L"Robot tí hon",L"Bass điện tử",L"Bàn phím cơ",L"Màn trập phim",L"Bánh răng đồng hồ",L"Chốt nam châm",L"Gõ gốm",L"Gấp giấy",L"Mưa trên kính",L"Đại dương sâu",L"Rừng tre",L"Đom đóm",L"Piano điện Rhodes",L"Đàn ngón Kalimba",L"Đàn hạc lướt",L"Hộp nhạc",L"Chuông thiền",L"Trống thép",L"Chuông sang trọng",L"Tia phép thuật",L"Nảy hoạt hình",L"Thạch bật nảy"};
 static_assert(sizeof(en)/sizeof(en[0])==soundThemeCount&&sizeof(vi)/sizeof(vi[0])==soundThemeCount,"sound theme labels");for(int i=0;i<soundThemeCount;i++)SendMessageW(cb,CB_ADDSTRING,0,(LPARAM)local(vi[i],en[i]));SendMessageW(cb,CB_SETCURSEL,soundTheme,0);
 scControl(h,L"STATIC",vietnamese?L"Âm lượng":L"Volume",0,0,14,83,90,24);
 HWND vol=scControl(h,TRACKBAR_CLASSW,L"",TBS_AUTOTICKS,SO_VOLUME,110,79,235,30);SendMessageW(vol,TBM_SETRANGE,TRUE,MAKELPARAM(0,100));SendMessageW(vol,TBM_SETPOS,TRUE,soundVolume);SendMessageW(vol,TBM_SETTICFREQ,10,0);scControl(h,L"STATIC",(to_wstring(soundVolume)+L"%").c_str(),0,SO_VOLUME_LABEL,350,83,50,25);
 const wchar_t* lab[]={local(L"Âm sao chép",L"Copy sound"),local(L"Âm phím tắt dán",L"Paste shortcut sound"),local(L"Âm dán trực tiếp",L"Direct paste sound"),local(L"Âm chọn tất cả (Ctrl+A)",L"Select all sound (Ctrl+A)"),local(L"Âm cắt (Ctrl+X)",L"Cut sound (Ctrl+X)")};bool enabled[]={soundCopy,soundPaste,soundDirect,soundSelectAll,soundCut};
 for(int i=0;i<5;i++){scControl(h,L"BUTTON",lab[i],BS_AUTOCHECKBOX,SO_COPY+i,14,125+i*36,260,28);CheckDlgButton(h,SO_COPY+i,enabled[i]?BST_CHECKED:BST_UNCHECKED);scControl(h,L"BUTTON",local(L"Nghe thử",L"Listen"),BS_PUSHBUTTON,SO_LISTEN_COPY+i,292,125+i*36,108,28);}
 scControl(h,L"STATIC",L"",0,SO_INFO,14,312,386,65);soundStatus(h,configurePasteHook());
 scControl(h,L"BUTTON",vietnamese?L"Âm thanh hệ thống…":L"System sounds…",BS_PUSHBUTTON,SO_SYSTEM,14,384,230,28);scControl(h,L"BUTTON",local(L"Xong",L"Done"),BS_PUSHBUTTON,SO_DONE,292,384,108,28);return 0;}
 case WM_GETMINMAXINFO:((MINMAXINFO*)l)->ptMinTrackSize={435,462};return 0;
 case WM_SIZE:{int x=LOWORD(l),y=HIWORD(l);if(GetDlgItem(h,SO_THEME)){MoveWindow(GetDlgItem(h,SO_THEME),110,40,max(150,x-124),220,TRUE);MoveWindow(GetDlgItem(h,SO_VOLUME),110,79,max(90,x-175),30,TRUE);MoveWindow(GetDlgItem(h,SO_VOLUME_LABEL),x-64,83,50,25,TRUE);for(int i=0;i<5;i++)MoveWindow(GetDlgItem(h,SO_LISTEN_COPY+i),x-122,125+i*36,108,28,TRUE);MoveWindow(GetDlgItem(h,SO_INFO),14,312,max(180,x-28),65,TRUE);MoveWindow(GetDlgItem(h,SO_DONE),x-122,max(384,y-40),108,28,TRUE);}return 0;}
 case WM_HSCROLL:if((HWND)l==GetDlgItem(h,SO_VOLUME)){soundVolume=(int)SendDlgItemMessageW(h,SO_VOLUME,TBM_GETPOS,0,0);SetDlgItemTextW(h,SO_VOLUME_LABEL,(to_wstring(soundVolume)+L"%").c_str());writePrefs();}return 0;
 case WM_COMMAND:{int id=LOWORD(w);if(id==SO_DONE){DestroyWindow(h);return 0;}if(id==SO_SYSTEM){MessageBoxW(h,vietnamese?L"Windows không có công tắc chung chỉ tắt âm copy/paste. Nếu nghe âm kép, hãy tắt âm trong ứng dụng nguồn hoặc trình quản lý clipboard khác. App không tự tắt âm cảnh báo hệ thống.":L"Windows has no universal copy/paste-only mute. Disable sounds in the source app or another clipboard manager. This app does not automatically mute system alerts.",L"Open Clipboard Pro",MB_OK|MB_ICONINFORMATION);ShellExecuteW(h,L"open",L"control.exe",L"mmsys.cpl,,2",nullptr,SW_SHOWNORMAL);return 0;}if(id>=SO_LISTEN_COPY&&id<=SO_LISTEN_CUT){playCue(id-SO_LISTEN_COPY,true);return 0;}if(id==SO_THEME&&HIWORD(w)==CBN_SELCHANGE)soundTheme=max(0,(int)SendDlgItemMessageW(h,SO_THEME,CB_GETCURSEL,0,0));else if(id==SO_ENABLE){soundEnabled=IsDlgButtonChecked(h,id)==BST_CHECKED;if(!soundEnabled)PlaySoundW(nullptr,nullptr,0);}else if(id==SO_COPY)soundCopy=IsDlgButtonChecked(h,id)==BST_CHECKED;else if(id==SO_PASTE)soundPaste=IsDlgButtonChecked(h,id)==BST_CHECKED;else if(id==SO_DIRECT)soundDirect=IsDlgButtonChecked(h,id)==BST_CHECKED;else if(id==SO_SELECT_ALL)soundSelectAll=IsDlgButtonChecked(h,id)==BST_CHECKED;else if(id==SO_CUT)soundCut=IsDlgButtonChecked(h,id)==BST_CHECKED;else return 0;if(id==SO_ENABLE||id==SO_PASTE||id==SO_SELECT_ALL||id==SO_CUT)soundStatus(h,configurePasteHook());writePrefs();return 0;}
 case WM_CLOSE:DestroyWindow(h);return 0;case WM_DESTROY:soundWindow=nullptr;return 0;
 }return DefWindowProcW(h,m,w,l);}
static void openSounds(){if(soundWindow){SetForegroundWindow(soundWindow);return;}WNDCLASSW wc{};wc.lpfnWndProc=soundProc;wc.hInstance=GetModuleHandleW(nullptr);wc.lpszClassName=L"OCPSoundSettings";wc.hCursor=LoadCursorW(nullptr,IDC_ARROW);wc.hbrBackground=(HBRUSH)(COLOR_BTNFACE+1);RegisterClassW(&wc);soundWindow=CreateWindowExW(WS_EX_TOOLWINDOW,wc.lpszClassName,local(L"Âm thanh",L"Sounds"),WS_OVERLAPPED|WS_CAPTION|WS_SYSMENU|WS_THICKFRAME,CW_USEDEFAULT,CW_USEDEFAULT,455,477,window,nullptr,wc.hInstance,nullptr);if(soundWindow){styleLegacyWindow(soundWindow);ShowWindow(soundWindow,SW_SHOW);}}

static constexpr size_t syncCap=4*1024*1024;
static bool syncGcm(const Bytes& key,const Bytes& in,Bytes& out,bool encrypting,size_t limit=syncCap){
 if(key.size()!=32||in.empty()||in.size()>limit+32)return false;
 Bytes magic={79,67,80,49},nonce(12),tag(16),body;
 if(encrypting){if(in.size()>limit||BCryptGenRandom(nullptr,nonce.data(),12,BCRYPT_USE_SYSTEM_PREFERRED_RNG)<0)return false;body=in;}
 else {if(in.size()<=32||!equal(magic.begin(),magic.end(),in.begin()))return false;copy(in.begin()+4,in.begin()+16,nonce.begin());copy(in.end()-16,in.end(),tag.begin());body.assign(in.begin()+16,in.end()-16);}
 BCRYPT_ALG_HANDLE alg=nullptr;BCRYPT_KEY_HANDLE handle=nullptr;Bytes object,result(body.size()),secret=key;DWORD n=0,got=0;bool ok=false;
 if(BCryptOpenAlgorithmProvider(&alg,BCRYPT_AES_ALGORITHM,nullptr,0)>=0){
  if(BCryptSetProperty(alg,BCRYPT_CHAINING_MODE,(PUCHAR)BCRYPT_CHAIN_MODE_GCM,sizeof(BCRYPT_CHAIN_MODE_GCM),0)>=0&&BCryptGetProperty(alg,BCRYPT_OBJECT_LENGTH,(PUCHAR)&n,sizeof(n),&got,0)>=0&&n>0&&n<1024*1024){
   object.resize(n);
   if(BCryptGenerateSymmetricKey(alg,&handle,object.data(),n,secret.data(),32,0)>=0){
    BCRYPT_AUTHENTICATED_CIPHER_MODE_INFO info;BCRYPT_INIT_AUTH_MODE_INFO(info);
    info.pbNonce=nonce.data();info.cbNonce=12;info.pbAuthData=magic.data();info.cbAuthData=4;info.pbTag=tag.data();info.cbTag=16;
    NTSTATUS rc=encrypting?BCryptEncrypt(handle,body.data(),(ULONG)body.size(),&info,nullptr,0,result.data(),(ULONG)result.size(),&got,0):BCryptDecrypt(handle,body.data(),(ULONG)body.size(),&info,nullptr,0,result.data(),(ULONG)result.size(),&got,0);
    ok=rc>=0&&got==result.size();
   }
  }
 }
 if(handle)BCryptDestroyKey(handle);if(alg)BCryptCloseAlgorithmProvider(alg,0);
 SecureZeroMemory(secret.data(),secret.size());if(!object.empty())SecureZeroMemory(object.data(),object.size());
 if(!ok)return false;
 if(encrypting){out=magic;out.insert(out.end(),nonce.begin(),nonce.end());out.insert(out.end(),result.begin(),result.end());out.insert(out.end(),tag.begin(),tag.end());}else out.swap(result);
 return true;
}
static bool syncEncode(const vector<wstring>& texts,Bytes& out){
 if(texts.empty()||texts.size()>1000)return false;Bytes b;
 for(const auto& t:texts){if(t.empty()||t.find(L'\0')!=wstring::npos||t.size()>syncCap/2-2||b.size()>syncCap-4-t.size()*2)return false;putText(b,t);}
 out.swap(b);return true;
}
static bool syncDecode(const Bytes& b,vector<wstring>& out){
 if(b.empty()||b.size()>syncCap)return false;Reader r{b};vector<wstring> v;
 while(r.i<b.size()){if(v.size()>=1000)return false;auto d=r.data(syncCap);if(!r.ok||d.empty()||d.size()%2)return false;wstring t=asText(d);if(t.empty()||t.size()*2!=d.size())return false;
 for(size_t i=0;i<t.size();i++){unsigned c=t[i];if(c>=0xd800&&c<=0xdbff){if(++i>=t.size()||t[i]<0xdc00||t[i]>0xdfff)return false;}else if(c>=0xdc00&&c<=0xdfff)return false;}
 v.push_back(move(t));}out.swap(v);return true;
}
static bool syncRead(const wstring& p,size_t maxSize,Bytes& data){
 HANDLE h=CreateFileW(p.c_str(),GENERIC_READ,FILE_SHARE_READ,nullptr,OPEN_EXISTING,FILE_ATTRIBUTE_NORMAL,nullptr);if(h==INVALID_HANDLE_VALUE)return false;
 LARGE_INTEGER size{};bool ok=GetFileSizeEx(h,&size)&&size.QuadPart>0&&size.QuadPart<=(LONGLONG)maxSize;
 if(ok){data.resize((size_t)size.QuadPart);DWORD got=0;ok=ReadFile(h,data.data(),(DWORD)data.size(),&got,nullptr)&&got==data.size();}CloseHandle(h);return ok;
}
static bool syncWriteNew(const wstring& p,const Bytes& data){
 HANDLE h=CreateFileW(p.c_str(),GENERIC_WRITE,0,nullptr,CREATE_NEW,FILE_ATTRIBUTE_NORMAL,nullptr);if(h==INVALID_HANDLE_VALUE)return false;
 DWORD n=0;bool ok=WriteFile(h,data.data(),(DWORD)data.size(),&n,nullptr)&&n==data.size()&&FlushFileBuffers(h);CloseHandle(h);if(!ok)DeleteFileW(p.c_str());return ok;
}
static wstring syncChoose(bool saveFile,bool key){
 wchar_t name[32768]{};if(saveFile)lstrcpyW(name,key?L"OpenClipboard-private.ocpkey":L"OpenClipboard-favorites.ocpsync");
 OPENFILENAMEW f{};f.lStructSize=sizeof(f);f.hwndOwner=window;f.lpstrFile=name;f.nMaxFile=32768;f.lpstrFilter=key?L"Private key (*.ocpkey)\0*.ocpkey\0\0":L"Encrypted exchange (*.ocpsync)\0*.ocpsync\0\0";f.lpstrDefExt=key?L"ocpkey":L"ocpsync";f.Flags=OFN_EXPLORER|OFN_NOCHANGEDIR|OFN_PATHMUSTEXIST|(saveFile?0:OFN_FILEMUSTEXIST);
 return (saveFile?GetSaveFileNameW(&f):GetOpenFileNameW(&f))?wstring(name):L"";
}
static void portableExchange(int mode){
 if(!historyReadable)return;
 bool ok=false;Bytes key(32),data,packet;
 if(mode==0){
  if(MessageBoxW(window,vietnamese?L"Lưu khóa riêng ở vị trí cục bộ, không đặt cùng thư mục chia sẻ.":L"Keep the private key locally, outside the shared folder.",L"Open Clipboard Pro",MB_OKCANCEL|MB_ICONINFORMATION)!=IDOK)return;
  auto p=syncChoose(true,true);if(p.empty())return;ok=BCryptGenRandom(nullptr,key.data(),32,BCRYPT_USE_SYSTEM_PREFERRED_RNG)>=0&&syncWriteNew(p,key);
 }else{
  auto kp=syncChoose(false,true);if(kp.empty())return;
  if(syncRead(kp,32,key)&&key.size()==32){
   auto p=syncChoose(mode==1,false);if(p.empty()){SecureZeroMemory(key.data(),key.size());return;}
   if(mode==1){vector<wstring> texts;for(const auto& c:history)if(c.fav&&c.parts.size()==1&&c.parts[0].name==L"text"){auto t=asText(c.parts[0].data);if(!t.empty())texts.push_back(t);}
    ok=syncEncode(texts,data)&&syncGcm(key,data,packet,true)&&syncWriteNew(p,packet);
   }else{vector<wstring> texts;
    if(syncRead(p,syncCap+32,packet)&&syncGcm(key,packet,data,false)&&syncDecode(data,texts)){
     auto merged=history;
     for(const auto& t:texts){auto found=find_if(merged.begin(),merged.end(),[&](const Clip& c){return c.parts.size()==1&&c.parts[0].name==L"text"&&asText(c.parts[0].data)==t;});if(found!=merged.end())found->fav=true;else{Clip c;c.uid=makeUUID();c.fav=true;c.captured=nowStamp();c.updated=c.captured;c.source=L"Open Clipboard Sync";Bytes raw;for(auto ch:t){raw.push_back((BYTE)ch);raw.push_back((BYTE)(ch>>8));}raw.push_back(0);raw.push_back(0);c.parts.push_back({L"text",move(raw)});merged.push_back(move(c));}}
     if(merged.size()<=10000&&estimatedEncodedSize(merged)<=cap){Bytes enc=encode(merged);if(enc.size()<=cap&&writeEncrypted(path,enc)){history.swap(merged);refresh();ok=true;}}
    }
   }
  }
 }
 if(!key.empty())SecureZeroMemory(key.data(),key.size());
 MessageBoxW(window,ok?(vietnamese?L"Hoàn thành":L"Completed"):(vietnamese?L"Thất bại: kiểm tra khóa, nội dung, dung lượng và tên tệp chưa tồn tại.":L"Failed: check key, contents, size and choose a new output filename."),L"Open Clipboard Pro",MB_OK|(ok?MB_ICONINFORMATION:MB_ICONWARNING));
}


// Native Windows crypto bridge and pairing window.
struct LANKey { BCRYPT_ALG_HANDLE alg=nullptr; BCRYPT_KEY_HANDLE key=nullptr; ~LANKey(){if(key)BCryptDestroyKey(key);if(alg)BCryptCloseAlgorithmProvider(alg,0);} };
extern "C" void* ocp_crypto_generate(uint8_t* out){
 auto k=new LANKey;DWORD n=0;BYTE b[72]{};
 if(BCryptOpenAlgorithmProvider(&k->alg,BCRYPT_ECDH_P256_ALGORITHM,nullptr,0)<0||BCryptGenerateKeyPair(k->alg,&k->key,256,0)<0||BCryptFinalizeKeyPair(k->key,0)<0||BCryptExportKey(k->key,nullptr,BCRYPT_ECCPUBLIC_BLOB,b,sizeof(b),&n,0)<0||n!=72){delete k;return nullptr;}
 out[0]=4;memcpy(out+1,b+8,64);return k;
}
extern "C" int ocp_crypto_derive(void* p,const uint8_t* pub,uint8_t* out){
 auto k=(LANKey*)p;if(!k||pub[0]!=4)return 0;BYTE b[72]{};BCRYPT_ECCKEY_BLOB hdr{BCRYPT_ECDH_PUBLIC_P256_MAGIC,32};memcpy(b,&hdr,8);memcpy(b+8,pub+1,64);
 BCRYPT_KEY_HANDLE peer=nullptr;BCRYPT_SECRET_HANDLE secret=nullptr;DWORD n=0;
 bool ok=BCryptImportKeyPair(k->alg,nullptr,BCRYPT_ECCPUBLIC_BLOB,&peer,b,sizeof(b),0)>=0&&BCryptSecretAgreement(k->key,peer,&secret,0)>=0&&BCryptDeriveKey(secret,L"TRUNCATE",nullptr,out,32,&n,0)>=0&&n==32;
 if(secret)BCryptDestroySecret(secret);if(peer)BCryptDestroyKey(peer);if(ok)reverse(out,out+32);return ok?1:0;
}
extern "C" void ocp_crypto_free(void* p){delete (LANKey*)p;}
extern "C" int ocp_crypto_hash(const uint8_t* p,int n,uint8_t* out){
 BCRYPT_ALG_HANDLE a=nullptr;BCRYPT_HASH_HANDLE h=nullptr;DWORD size=0,got=0;Bytes obj;
 bool ok=BCryptOpenAlgorithmProvider(&a,BCRYPT_SHA256_ALGORITHM,nullptr,0)>=0&&BCryptGetProperty(a,BCRYPT_OBJECT_LENGTH,(PUCHAR)&size,4,&got,0)>=0&&size>0&&size<65536;
 if(ok){obj.resize(size);ok=BCryptCreateHash(a,&h,obj.data(),size,nullptr,0,0)>=0&&BCryptHashData(h,(PUCHAR)p,n,0)>=0&&BCryptFinishHash(h,out,32,0)>=0;}
 if(h)BCryptDestroyHash(h);if(a)BCryptCloseAlgorithmProvider(a,0);return ok?1:0;
}
extern "C" int ocp_crypto_random(uint8_t* p,int n){return BCryptGenRandom(nullptr,p,n,BCRYPT_USE_SYSTEM_PREFERRED_RNG)>=0?1:0;}
extern "C" int ocp_crypto_box(int enc,const uint8_t* key,const uint8_t* p,int n,uint8_t* out,int cap){Bytes d;if(!syncGcm(Bytes(key,key+32),Bytes(p,p+n),d,enc!=0,size_t(1024)*1024*1024+131072)||d.size()>(size_t)cap)return 0;memcpy(out,d.data(),d.size());return (int)d.size();}
static bool livePaired=false;
static wstring livePath(){return path.empty()?L"":path.substr(0,path.find_last_of(L"\\")+1)+L"lan-trust-v2.dat";}
static void startLive(){Bytes encrypted,record;if(syncRead(livePath(),4096,encrypted)&&crypt(encrypted,record,false)&&record.size()==33&&ocp_live_start(record.data(),(int)record.size())){livePaired=true;ocp_live_pause(paused?1:0);}if(!record.empty())SecureZeroMemory(record.data(),record.size());}
static bool persistLive(Bytes& record){if(record.size()!=33||!writeEncrypted(livePath(),record))return false;liveOutbox.clear();saveLiveOutbox();startLive();return livePaired;}
static bool forgetLive(){auto p=livePath();if(!DeleteFileW(p.c_str())&&GetLastError()!=ERROR_FILE_NOT_FOUND)return false;ocp_live_stop();livePaired=false;liveOutbox.clear();saveLiveOutbox();return true;}
static size_t liveWireLimit(){return size_t(ocp_live_receive_limit())+65536;}
static void flushLive(){
 if(!livePaired||paused||liveOutbox.empty()||ocp_live_status()!=2)return;
 const auto before=liveOutbox.size();
 while(!liveOutbox.empty()){
  auto& b=liveOutbox.front();if(!ocp_live_offer(b.data(),(int)b.size()))break;liveOutbox.erase(liveOutbox.begin());
 }
 if(liveOutbox.size()!=before)saveLiveOutbox();
}
static bool validLANName(const wstring& s){
 if(s.empty()||s.size()>120||s==L"."||s==L".."||s.back()==L'.'||s.back()==L' ')return false;
 for(wchar_t c:s)if(c<32||wcschr(L"/\\:*?\"<>|",c))return false;
 auto b=lower(s.substr(0,s.find(L'.')));if(b==L"con"||b==L"prn"||b==L"aux"||b==L"nul"||b==L"conin$"||b==L"conout$")return false;
 if(b.size()==4&&(b.substr(0,3)==L"com"||b.substr(0,3)==L"lpt")&&wcschr(L"123456789¹²³",b[3]))return false;return true;
}
static bool validLANPNG(const Bytes& b){
 const BYTE sig[]={137,80,78,71,13,10,26,10};if(b.size()<33||memcmp(b.data(),sig,8)||memcmp(b.data()+12,"IHDR",4))return false;
 auto n=[&](int i){return (uint32_t(b[i])<<24)|(uint32_t(b[i+1])<<16)|(uint32_t(b[i+2])<<8)|b[i+3];};uint32_t width=n(16),height=n(20);
 return width&&height&&width<=8192&&height<=8192&&uint64_t(width)*height<=16000000;
}
static bool pngFromPart(const Part& p,Bytes& png,size_t limit){
 if(p.name==L"PNG"){png=p.data;return validLANPNG(png);}
 if(p.data.size()<sizeof(BITMAPINFOHEADER))return false;BITMAPINFOHEADER bh{};memcpy(&bh,p.data.data(),sizeof(bh));
 if(bh.biSize<sizeof(bh)||bh.biSize>p.data.size()||bh.biWidth<=0||bh.biWidth>8192||bh.biHeight==0||bh.biHeight>8192||bh.biHeight<-8192||bh.biPlanes!=1)return false;
 size_t colors=bh.biClrUsed?bh.biClrUsed:(bh.biBitCount<=8?(1u<<bh.biBitCount):0u),off=bh.biSize+colors*4+(bh.biSize==40&&bh.biCompression==BI_BITFIELDS?12:0);
 if(off>=p.data.size())return false;BITMAPFILEHEADER f{};f.bfType=0x4d42;f.bfSize=(DWORD)(sizeof(f)+p.data.size());f.bfOffBits=(DWORD)(sizeof(f)+off);
 Bytes bmp(sizeof(f));memcpy(bmp.data(),&f,sizeof(f));bmp.insert(bmp.end(),p.data.begin(),p.data.end());
 HGLOBAL h=GlobalAlloc(GMEM_MOVEABLE,bmp.size());if(!h)return false;void* ptr=GlobalLock(h);if(!ptr){GlobalFree(h);return false;}memcpy(ptr,bmp.data(),bmp.size());GlobalUnlock(h);IStream* in=nullptr;if(FAILED(CreateStreamOnHGlobal(h,TRUE,&in))){GlobalFree(h);return false;}
 bool ok=false;
 {Gdiplus::Bitmap image(in);if(image.GetLastStatus()==Gdiplus::Ok&&uint64_t(image.GetWidth())*image.GetHeight()<=16000000){
 UINT count=0,size=0;Gdiplus::GetImageEncodersSize(&count,&size);if(count&&size){Bytes enc(size);auto* codecs=(Gdiplus::ImageCodecInfo*)enc.data();if(Gdiplus::GetImageEncoders(count,size,codecs)==Gdiplus::Ok)for(UINT i=0;i<count;i++)if(wcscmp(codecs[i].MimeType,L"image/png")==0){IStream* out=nullptr;if(SUCCEEDED(CreateStreamOnHGlobal(nullptr,TRUE,&out))){if(image.Save(out,&codecs[i].Clsid,nullptr)==Gdiplus::Ok){STATSTG st{};LARGE_INTEGER zero{};if(SUCCEEDED(out->Stat(&st,STATFLAG_NONAME))&&st.cbSize.QuadPart>0&&st.cbSize.QuadPart<=limit&&SUCCEEDED(out->Seek(zero,STREAM_SEEK_SET,nullptr))){png.resize((size_t)st.cbSize.QuadPart);ULONG read=0;ok=SUCCEEDED(out->Read(png.data(),(ULONG)png.size(),&read))&&read==png.size()&&validLANPNG(png);}}out->Release();}break;}}}}
 in->Release();return ok;
}
static bool smallFilePacket(const Part& p,Bytes& b){
 if(p.data.size()<sizeof(DROPFILES))return false;HGLOBAL mem=GlobalAlloc(GMEM_MOVEABLE,p.data.size());if(!mem)return false;void* q=GlobalLock(mem);if(!q){GlobalFree(mem);return false;}memcpy(q,p.data.data(),p.data.size());GlobalUnlock(mem);HDROP drop=(HDROP)mem;
 UINT count=DragQueryFileW(drop,0xFFFFFFFF,nullptr,0);bool ok=count>0&&count<=32;size_t total=0;b={79,67,80,77,2};
 for(UINT i=0;ok&&i<count;i++){
 UINT n=DragQueryFileW(drop,i,nullptr,0);if(!n||n>=32767){ok=false;break;}vector<wchar_t> pathBuffer(n+1);DragQueryFileW(drop,i,pathBuffer.data(),n+1);wstring file=pathBuffer.data(),name=file.substr(file.find_last_of(L"\\/")+1);
 DWORD attr=GetFileAttributesW(file.c_str());if(!validLANName(name)||attr==INVALID_FILE_ATTRIBUTES||(attr&(FILE_ATTRIBUTE_DIRECTORY|FILE_ATTRIBUTE_REPARSE_POINT))){ok=false;break;}
 HANDLE f=CreateFileW(file.c_str(),GENERIC_READ,FILE_SHARE_READ,nullptr,OPEN_EXISTING,FILE_FLAG_OPEN_REPARSE_POINT,nullptr);if(f==INVALID_HANDLE_VALUE){ok=false;break;}LARGE_INTEGER size{};BY_HANDLE_FILE_INFORMATION info{};
 ok=GetFileInformationByHandle(f,&info)&&!(info.dwFileAttributes&(FILE_ATTRIBUTE_DIRECTORY|FILE_ATTRIBUTE_REPARSE_POINT))&&GetFileSizeEx(f,&size)&&size.QuadPart>=0&&(uint64_t)size.QuadPart<=liveLimitBytes()-total;
 Bytes data;if(ok){data.resize((size_t)size.QuadPart);DWORD got=0;ok=data.empty()||(ReadFile(f,data.data(),(DWORD)data.size(),&got,nullptr)&&got==data.size());}CloseHandle(f);
 if(ok){total+=data.size();putText(b,name);putBytes(b,data);}
 }GlobalFree(mem);return ok&&b.size()<=liveWireLimit();
}
static bool receiveMedia(const Bytes& b,Clip& c){
 if(b.size()<=5||memcmp(b.data(),"OCPM",4))return false;
 if(b[4]==1){Bytes png(b.begin()+5,b.end());if(!validLANPNG(png))return false;c.parts={{L"PNG",std::move(png)}};return true;}
 if(b[4]!=2)return false;
 Reader rd{b};rd.i=5;vector<pair<wstring,Bytes>> files;while(rd.i<b.size()){
 if(files.size()>=32)return false;Bytes raw=rd.data(240);if(!rd.ok||raw.empty()||raw.size()%2)return false;wstring name=asText(raw);if(name.size()*2!=raw.size()||!validLANName(name))return false;Bytes bytes=rd.data(liveWireLimit());if(!rd.ok)return false;files.push_back({std::move(name),std::move(bytes)});
 }
 if(files.empty()||path.empty())return false;
 wstring root=path.substr(0,path.find_last_of(L"\\")+1)+L"LAN Received";CreateDirectoryW(root.c_str(),nullptr);
 DWORD attrs=GetFileAttributesW(root.c_str());if(attrs==INVALID_FILE_ATTRIBUTES||!(attrs&FILE_ATTRIBUTE_DIRECTORY)||(attrs&FILE_ATTRIBUTE_REPARSE_POINT))return false;
 BYTE id[16];if(BCryptGenRandom(nullptr,id,sizeof(id),BCRYPT_USE_SYSTEM_PREFERRED_RNG)<0)return false;wstring folder=root+L"\\";for(BYTE x:id){const wchar_t* hex=L"0123456789abcdef";folder+=hex[x>>4];folder+=hex[x&15];}if(!CreateDirectoryW(folder.c_str(),nullptr))return false;
 vector<wstring> saved;
 for(auto& file:files){wstring target=folder+L"\\"+file.first;
 if(!syncWriteNew(target,file.second)){for(auto& s:saved)DeleteFileW(s.c_str());RemoveDirectoryW(folder.c_str());return false;}saved.push_back(target);}
 DROPFILES df{};df.pFiles=sizeof(df);df.fWide=TRUE;Bytes drop(sizeof(df));memcpy(drop.data(),&df,sizeof(df));for(auto& s:saved){for(wchar_t ch:s){drop.push_back(BYTE(ch));drop.push_back(BYTE(ch>>8));}drop.push_back(0);drop.push_back(0);}drop.push_back(0);drop.push_back(0);c.parts={{L"files",std::move(drop)}};return true;
}
static void offerLive(const Clip& c){
 if(!livePaired||paused)return;Bytes b;bool media=false,ok=false;
 for(const auto& p:c.parts)if(p.name==L"files"){media=true;ok=smallFilePacket(p,b);break;}
 const Part* transferImage=nullptr;if(!media){for(const auto& name:{L"PNG",L"dibv5",L"dib"}){for(const auto& p:c.parts)if(p.name==name){transferImage=&p;break;}if(transferImage)break;}}
 if(!media)if(auto p=transferImage){media=true;Bytes png;ok=pngFromPart(*p,png,liveLimitBytes())&&png.size()<=liveLimitBytes();if(ok){b={79,67,80,77,1};b.insert(b.end(),png.begin(),png.end());}}
 if(!media){auto item=find_if(c.parts.begin(),c.parts.end(),[](const Part& p){return p.name==L"text";});if(item==c.parts.end())return;wstring t=asText(item->data);ok=!t.empty()&&syncEncode({t},b)&&b.size()<=1024*1024;}
 if(!ok){if(media)SetWindowTextW(status,vietnamese?L"Ảnh/tệp vượt ngưỡng cài đặt/giới hạn kỹ thuật hoặc chưa đọc được":L"Image/file exceeds configured/technical limit or cannot be read");return;}
 if(!liveOutbox.empty()||!ocp_live_offer(b.data(),(int)b.size())){bool queued=queueLive(b);SetWindowTextW(status,queued?(vietnamese?L"Đã xếp hàng; sẽ tự đồng bộ khi kết nối lại":L"Queued for automatic sync when the other machine reconnects"):(vietnamese?L"Hàng đợi LAN đã đầy; mục này chưa gửi":L"LAN retry queue is full; item not sent"));}
}
static void liveTick(){
 if(!livePaired)return;ocp_live_pause(paused?1:0);if(paused||!historyReadable)return;
 flushLive();
 int n=ocp_live_take(nullptr,0);if(n<=0||n>(int)liveWireLimit())return;Bytes b(n);
 if(ocp_live_take(b.data(),n)!=n)return;bool canReplace=GetClipboardSequenceNumber()==sequence;
 Clip c;c.uid=makeUUID();c.source=L"Open Clipboard LAN";c.captured=nowStamp();c.updated=c.captured;if(!receiveMedia(b,c)){vector<wstring> texts;if(!syncDecode(b,texts)||texts.size()!=1)return;c.parts={textPart(texts[0])};}
 auto found=find_if(history.begin(),history.end(),[&](const Clip& x){return equal(x,c);});if(found!=history.end()){c.fav=found->fav;c.pin=found->pin;c.title=found->title;if(!found->uid.empty())c.uid=found->uid;history.erase(found);}
 history.insert(history.begin(),c);
 pruneHistory();
 save();refresh();bool copied=canReplace&&GetClipboardSequenceNumber()==sequence&&copyPayload(c,false,false);
 SetWindowTextW(status,copied?(vietnamese?L"Đã nhận clipboard LAN":L"LAN clipboard received"):(vietnamese?L"Đã lưu lịch sử LAN; giữ clipboard cục bộ":L"LAN history saved; local clipboard kept"));
}
static HWND lanWindow=nullptr;
enum{ LAN_HOST=960,LAN_SCAN,LAN_IP,LAN_CONNECT,LAN_CODE,LAN_SUBMIT,LAN_APPROVE,LAN_CANCEL,LAN_INFO,LAN_PEERS,LAN_FORGET,LAN_LIMIT,LAN_LIMIT_SAVE };
static wstring lanString(int (*f)(char*,int)){char b[1024]{};f(b,sizeof(b));wstring s;for(char* p=b;*p;p++)s+=(wchar_t)(unsigned char)*p;return s;}
static bool lanPayload(Bytes& b){vector<wstring> texts;for(const auto& c:history)if(c.fav&&c.parts.size()==1&&c.parts[0].name==L"text"){auto t=asText(c.parts[0].data);if(!t.empty())texts.push_back(t);}return texts.empty()||syncEncode(texts,b);}
static bool lanMerge(const Bytes& data){if(!historyReadable)return false;if(data.empty())return true;vector<wstring> texts;if(!syncDecode(data,texts))return false;auto merged=history;for(const auto& t:texts){auto found=find_if(merged.begin(),merged.end(),[&](const Clip& c){return c.parts.size()==1&&c.parts[0].name==L"text"&&asText(c.parts[0].data)==t;});if(found!=merged.end())found->fav=true;else{Clip c;c.uid=makeUUID();c.fav=true;c.captured=nowStamp();c.updated=c.captured;c.source=L"Open Clipboard LAN";c.parts={textPart(t)};merged.push_back(move(c));}}if(merged.size()>10000||estimatedEncodedSize(merged)>cap)return false;Bytes enc=encode(merged);if(enc.size()>cap||!writeEncrypted(path,enc))return false;history.swap(merged);refresh();return true;}
static const wchar_t* lanTr(const wchar_t* vi,const wchar_t* en){return local(vi,en);}
static void lanTick(HWND h){
 int s=ocp_lan_state();wstring info=lanString(ocp_lan_text),code=lanString(ocp_lan_code),msg;
 bool idle=!livePaired&&(s==0||s==3||s==10);
 for(int id:{LAN_HOST,LAN_SCAN,LAN_IP,LAN_CONNECT})EnableWindow(GetDlgItem(h,id),idle);
 EnableWindow(GetDlgItem(h,LAN_CODE),s==6);EnableWindow(GetDlgItem(h,LAN_SUBMIT),s==6);EnableWindow(GetDlgItem(h,LAN_APPROVE),s==7);
 switch(s){
 case 0:if(livePaired){int a=ocp_live_status();SetDlgItemTextW(h,LAN_INFO,a==2?lanTr(L"Đã kết nối · Đồng bộ trực tiếp",L"Connected · Live sync"):a==3?lanTr(L"Không mở được cổng LAN",L"LAN port unavailable"):lanTr(L"Đã ghép đôi · Đang tự kết nối",L"Paired · Reconnecting"));}return;
 case 1:msg=lanTr(L"Đang chờ máy kia quét. Số lượt còn lại: ",L"Waiting for peer scan. Attempts left: ")+info;break;
 case 2:msg=lanTr(L"Đang quét mạng…",L"Scanning LAN…");break;
 case 3:{msg=info.empty()?lanTr(L"Không thấy thiết bị; nhập IP nội bộ.",L"No devices; enter local IP."):lanTr(L"Chọn thiết bị hoặc nhập IP.",L"Select device or enter IP.");HWND list=GetDlgItem(h,LAN_PEERS);if(SendMessageW(list,LB_GETCOUNT,0,0)==0){size_t p=0;while(p<info.size()){size_t e=info.find(L'\n',p);auto ip=info.substr(p,e-p);SendMessageW(list,LB_ADDSTRING,0,(LPARAM)ip.c_str());if(e==wstring::npos)break;p=e+1;}}break;}
 case 4:msg=lanTr(L"Đang kết nối…",L"Connecting…");break;
 case 5:case 7:msg=lanTr(L"Mã trên máy này: ",L"Code on this device: ")+code+L"\r\n"+lanTr(L"Nhập trên máy kia; chỉ duyệt thiết bị của bạn.",L"Enter on peer; approve only your own device.");break;
 case 6:msg=lanTr(L"Nhập mã 6 số từ máy kia. ",L"Enter the peer's 6-digit code. ")+info;break;
 case 8:msg=lanTr(L"Đang trao đổi mã hóa…",L"Encrypted exchange…");break;
 case 9:{Bytes trust(33);int trusted=ocp_lan_trust(trust.data(),33);int n=ocp_lan_take(nullptr,0);if(n<0||n>(int)syncCap){ocp_lan_stop();break;}Bytes b(max(1,n));int got=ocp_lan_take(b.data(),(int)b.size());b.resize(n);msg=got==n&&lanMerge(b)&&trusted==33&&persistLive(trust)?lanTr(L"Đã ghép đôi. Tự kết nối và đồng bộ văn bản mới.",L"Paired. Auto reconnect and sync new text."):lanTr(L"Không lưu được ghép đôi.",L"Could not save pairing.");SecureZeroMemory(trust.data(),trust.size());break;}
 default:msg=lanTr(L"Kết nối thất bại / hết hạn: ",L"Connection failed / expired: ")+info;
 }if(s==1||s==4||s==5||s==6||s==7||s==8){int n=ocp_lan_remaining();msg+=L"\r\n"+wstring(lanTr(L"Còn: ",L"Remaining: "))+to_wstring(n)+L"s";}SetDlgItemTextW(h,LAN_INFO,msg.c_str());
}
static LRESULT CALLBACK lanProc(HWND h,UINT m,WPARAM w,LPARAM l){
 switch(m){
 case WM_CREATE:
 scControl(h,L"STATIC",lanTr(L"Cùng LAN • tự đồng bộ văn bản, PNG và tệp nhỏ. Tệp lớn chưa tự gửi.",L"Same LAN • sync text, PNG and small files. Large files not sent yet."),0,0,12,12,430,40);
 scControl(h,L"BUTTON",lanTr(L"Cho phép ghép đôi",L"Allow pairing"),BS_PUSHBUTTON,LAN_HOST,12,56,190,30);
 scControl(h,L"BUTTON",lanTr(L"Quét thiết bị",L"Scan devices"),BS_PUSHBUTTON,LAN_SCAN,210,56,190,30);
 scControl(h,L"LISTBOX",L"",LBS_NOTIFY|WS_BORDER|WS_VSCROLL,LAN_PEERS,12,94,388,70);
 scControl(h,L"EDIT",L"",WS_BORDER|ES_AUTOHSCROLL,LAN_IP,12,173,235,28);
 scControl(h,L"BUTTON",lanTr(L"Kết nối",L"Connect"),BS_PUSHBUTTON,LAN_CONNECT,255,173,145,28);
 scControl(h,L"STATIC",L"",0,LAN_INFO,12,210,388,66);
 scControl(h,L"EDIT",L"",WS_BORDER|ES_NUMBER,LAN_CODE,12,284,110,28);SendDlgItemMessageW(h,LAN_CODE,EM_SETLIMITTEXT,6,0);
 scControl(h,L"BUTTON",lanTr(L"Xác nhận mã",L"Confirm code"),BS_PUSHBUTTON,LAN_SUBMIT,130,284,140,28);
 scControl(h,L"BUTTON",lanTr(L"Đồng ý trao đổi",L"Approve exchange"),BS_PUSHBUTTON,LAN_APPROVE,12,322,245,30);
 scControl(h,L"BUTTON",lanTr(L"Hủy",L"Cancel"),BS_PUSHBUTTON,LAN_CANCEL,270,322,130,30);scControl(h,L"BUTTON",lanTr(L"Quên thiết bị",L"Forget device"),BS_PUSHBUTTON,LAN_FORGET,12,358,180,28);scControl(h,L"STATIC",lanTr(L"Ngưỡng tự gửi ảnh/tệp:",L"Automatic image/file limit:"),0,0,12,400,230,24);{HWND field=scControl(h,L"EDIT",liveLimitMB.c_str(),WS_BORDER|ES_NUMBER|ES_AUTOHSCROLL,LAN_LIMIT,218,396,92,26);SendMessageW(field,EM_SETLIMITTEXT,32760,0);scControl(h,L"STATIC",L"MiB",0,0,312,400,30,24);scControl(h,L"BUTTON",lanTr(L"Lưu",L"Save"),BS_PUSHBUTTON,LAN_LIMIT_SAVE,332,396,68,26);}SetTimer(h,1,250,nullptr);lanTick(h);return 0;
 case WM_TIMER:lanTick(h);return 0;
 case WM_COMMAND:{int id=LOWORD(w);if(id==LAN_LIMIT_SAVE){wstring value;if(!parseLiveLimit(input(GetDlgItem(h,LAN_LIMIT)),value)){MessageBoxW(h,lanTr(L"Nhập số nguyên không âm; 0 = bỏ ngưỡng.",L"Enter a nonnegative integer; 0 = no configured threshold."),L"Open Clipboard Pro",MB_OK|MB_ICONWARNING);return 0;}liveLimitMB=value;writePrefs();SetDlgItemTextW(h,LAN_LIMIT,value.c_str());wstring msg=wstring(lanTr(L"Đã lưu. 0 = bỏ ngưỡng tự gửi. Giới hạn kỹ thuật hiện tại: ",L"Saved. 0 = no configured threshold. Current technical limit: "))+to_wstring(ocp_live_media_limit()/(1024*1024))+L" MiB";MessageBoxW(h,msg.c_str(),L"Open Clipboard Pro",MB_OK|MB_ICONINFORMATION);return 0;}if(id==LAN_PEERS&&HIWORD(w)==LBN_SELCHANGE){HWND list=GetDlgItem(h,LAN_PEERS);int i=(int)SendMessageW(list,LB_GETCURSEL,0,0);if(i>=0){wchar_t ip[64]{};SendMessageW(list,LB_GETTEXT,i,(LPARAM)ip);SetDlgItemTextW(h,LAN_IP,ip);}}
 if(id==LAN_FORGET){if(forgetLive())SetDlgItemTextW(h,LAN_INFO,L"");else SetDlgItemTextW(h,LAN_INFO,lanTr(L"Không xóa được khóa",L"Could not delete key"));}
 if(id==LAN_SCAN&&!livePaired){SendDlgItemMessageW(h,LAN_PEERS,LB_RESETCONTENT,0,0);ocp_lan_scan();}
 if(!livePaired&&(id==LAN_HOST||id==LAN_CONNECT)){Bytes b;if(!historyReadable||!lanPayload(b)){SetDlgItemTextW(h,LAN_INFO,lanTr(L"Không đọc được lịch sử hoặc dữ liệu quá lớn.",L"History unavailable or data too large."));return 0;}if(id==LAN_HOST)ocp_lan_host(b.data(),(int)b.size());else{auto p=input(GetDlgItem(h,LAN_IP));std::string ip(p.begin(),p.end());ocp_lan_connect(ip.c_str(),b.data(),(int)b.size());}}
 if(id==LAN_SUBMIT){auto p=input(GetDlgItem(h,LAN_CODE));std::string c(p.begin(),p.end());ocp_lan_submit(c.c_str());SetDlgItemTextW(h,LAN_CODE,L"");}
 if(id==LAN_APPROVE)ocp_lan_approve();if(id==LAN_CANCEL){ocp_lan_stop();SetDlgItemTextW(h,LAN_INFO,L"");}lanTick(h);return 0;}
 case WM_CLOSE:DestroyWindow(h);return 0;case WM_DESTROY:KillTimer(h,1);ocp_lan_stop();lanWindow=nullptr;return 0;
 }return DefWindowProcW(h,m,w,l);
}
static void openLAN(){if(lanWindow){SetForegroundWindow(lanWindow);return;}WNDCLASSW wc{};wc.lpfnWndProc=lanProc;wc.hInstance=GetModuleHandleW(nullptr);wc.lpszClassName=L"OCP-LAN-Pair";wc.hCursor=LoadCursorW(nullptr,IDC_ARROW);wc.hbrBackground=(HBRUSH)(COLOR_BTNFACE+1);RegisterClassW(&wc);lanWindow=CreateWindowExW(WS_EX_TOOLWINDOW,wc.lpszClassName,lanTr(L"Ghép đôi LAN",L"LAN pairing"),WS_OVERLAPPED|WS_CAPTION|WS_SYSMENU,CW_USEDEFAULT,CW_USEDEFAULT,438,485,window,nullptr,wc.hInstance,nullptr);if(lanWindow){styleLegacyWindow(lanWindow);ShowWindow(lanWindow,SW_SHOW);}}

// Separate selection window avoids triggering clipboard copy/paste while choosing rows.
// Snapshot the displayed clips; deletion matches content, not mutable history indices.
static HWND bulkWindow=nullptr;
static vector<Clip> bulkItems;
enum{BD_LIST=1000,BD_ALL,BD_NONE,BD_DELETE,BD_CANCEL,BD_COUNT};
static void bulkCount(HWND h){int n=(int)SendDlgItemMessageW(h,BD_LIST,LB_GETSELCOUNT,0,0);wstring t=(vietnamese?L"Đã chọn: ":L"Selected: ")+to_wstring(max(0,n));SetDlgItemTextW(h,BD_COUNT,t.c_str());EnableWindow(GetDlgItem(h,BD_DELETE),n>0);}
static LRESULT CALLBACK bulkProc(HWND h,UINT m,WPARAM w,LPARAM l){switch(m){
 case WM_CREATE:{
  HWND list=scControl(h,L"LISTBOX",L"",LBS_EXTENDEDSEL|LBS_NOTIFY|WS_BORDER|WS_VSCROLL|WS_TABSTOP,BD_LIST,12,48,430,270);
  for(auto& c:bulkItems){wstring s=label(c);for(auto& ch:s)if(ch==L'\r'||ch==L'\n'||ch==L'\t')ch=L' ';if(s.size()>200)s.resize(200);if(c.fav)s=L"[★] "+s;if(c.pin)s=L"[PIN] "+s;SendMessageW(list,LB_ADDSTRING,0,(LPARAM)s.c_str());}
  scControl(h,L"BUTTON",local(L"Chọn tất cả",L"Select all"),BS_PUSHBUTTON,BD_ALL,12,12,105,28);
  scControl(h,L"BUTTON",local(L"Bỏ chọn",L"Deselect all"),BS_PUSHBUTTON,BD_NONE,125,12,105,28);
  scControl(h,L"STATIC",L"",0,BD_COUNT,245,17,190,24);
  scControl(h,L"BUTTON",vietnamese?L"Xóa đã chọn":L"Delete selected",BS_PUSHBUTTON,BD_DELETE,190,330,145,30);
  scControl(h,L"BUTTON",local(L"Hủy",L"Cancel"),BS_PUSHBUTTON,BD_CANCEL,345,330,97,30);bulkCount(h);return 0;}
 case WM_GETMINMAXINFO:((MINMAXINFO*)l)->ptMinTrackSize={390,270};return 0;
 case WM_SIZE:{int x=LOWORD(l),y=HIWORD(l);MoveWindow(GetDlgItem(h,BD_LIST),12,48,max(100,x-24),max(70,y-100),TRUE);MoveWindow(GetDlgItem(h,BD_DELETE),x-264,y-42,145,30,TRUE);MoveWindow(GetDlgItem(h,BD_CANCEL),x-109,y-42,97,30,TRUE);return 0;}
 case WM_COMMAND:{int id=LOWORD(w);HWND list=GetDlgItem(h,BD_LIST);if(id==BD_ALL||id==BD_NONE){SendMessageW(list,LB_SETSEL,id==BD_ALL,-1);bulkCount(h);return 0;}if(id==BD_LIST){bulkCount(h);return 0;}if(id==BD_CANCEL){DestroyWindow(h);return 0;}if(id==BD_DELETE){
  int n=(int)SendMessageW(list,LB_GETSELCOUNT,0,0);if(n<=0)return 0;vector<int> rows(n);n=(int)SendMessageW(list,LB_GETSELITEMS,n,(LPARAM)rows.data());if(n<=0)return 0;rows.resize(n);
  wstring prompt=(vietnamese?L"Xóa khỏi lịch sử cục bộ số mục đã chọn: ":L"Delete selected local history items: ")+to_wstring(n)+(vietnamese?L"? Bao gồm mục ghim/yêu thích đã chọn.":L"? Includes selected pins/favorites.");
  if(MessageBoxW(h,prompt.c_str(),L"Open Clipboard Pro",MB_YESNO|MB_ICONWARNING|MB_DEFBUTTON2)!=IDYES)return 0;
  auto chosen=[&](const Clip& c){for(int row:rows)if(row>=0&&(size_t)row<bulkItems.size()&&equal(c,bulkItems[row]))return true;return false;};
  history.erase(remove_if(history.begin(),history.end(),chosen),history.end());serialQueue.erase(remove_if(serialQueue.begin(),serialQueue.end(),chosen),serialQueue.end());cleanupOrphanedFiles();save();flushPendingSave(true);scheduleStorage();refresh();DestroyWindow(h);return 0;}return 0;}
 case WM_CLOSE:DestroyWindow(h);return 0;case WM_DESTROY:bulkItems.clear();bulkWindow=nullptr;return 0;
 }return DefWindowProcW(h,m,w,l);}
static void openBulkDelete(){if(bulkWindow){SetForegroundWindow(bulkWindow);return;}bulkItems.clear();for(size_t i:filtered)if(i<history.size())bulkItems.push_back(history[i]);if(bulkItems.empty())return;WNDCLASSW wc{};wc.lpfnWndProc=bulkProc;wc.hInstance=GetModuleHandleW(nullptr);wc.lpszClassName=L"OCPBulkDelete";wc.hCursor=LoadCursorW(nullptr,IDC_ARROW);wc.hbrBackground=(HBRUSH)(COLOR_BTNFACE+1);RegisterClassW(&wc);bulkWindow=CreateWindowExW(WS_EX_TOOLWINDOW,wc.lpszClassName,local(L"Chọn nhiều mục để xóa",L"Select multiple to delete"),WS_OVERLAPPED|WS_CAPTION|WS_SYSMENU|WS_THICKFRAME,CW_USEDEFAULT,CW_USEDEFAULT,470,420,window,nullptr,wc.hInstance,nullptr);if(bulkWindow){styleLegacyWindow(bulkWindow);ShowWindow(bulkWindow,SW_SHOW);}else bulkItems.clear();}
static HWND ctrl(const wchar_t* k,const wchar_t* t,DWORD style,int id){HWND h=CreateWindowExW(0,k,t,WS_CHILD|WS_VISIBLE|style,0,0,100,25,window,(HMENU)(INT_PTR)id,GetModuleHandleW(nullptr),nullptr);SendMessageW(h,WM_SETFONT,(WPARAM)uiFont,TRUE);return h;}
static LRESULT CALLBACK searchPaint(HWND h,UINT m,WPARAM w,LPARAM l,UINT_PTR,DWORD_PTR){
 if(m==WM_PAINT||m==WM_PRINTCLIENT){auto result=DefSubclassProc(h,m,w,l);if(GetWindowTextLengthW(h)==0){HDC dc=m==WM_PRINTCLIENT?(HDC)w:GetDC(h);if(dc){RECT r;GetClientRect(h,&r);r.left+=2;textAt(dc,r,tr(L"Search clipboard..."),uiFont,muted());if(m==WM_PAINT)ReleaseDC(h,dc);}}return result;}
 if(m==WM_NCDESTROY)RemoveWindowSubclass(h,searchPaint,10);return DefSubclassProc(h,m,w,l);}
static HWND flatButton(int id){const wchar_t* name=id==UI_MENU?tr(L"Settings"):id==UI_MORE?local(L"Thao tác khác",L"More actions"):id==UI_LAN?L"QR":id==UI_TYPE?tr(L"All types"):id==UI_SORT?tr(L"Newest"):id==UI_SOURCE?tr(L"Any application"):id==UI_DATE?tr(L"Any time"):id==COPY?tr(L"Copy"):id==PASTE?tr(L"Paste"):id==UI_PREVIEW?tr(L"Preview"):id==FAV?tr(L"Favorite"):id==QUEUE_ADD?tr(L"Queue"):id==PIN?tr(L"Pin to top"):id==FLOAT_NOTE?tr(L"Open floating window"):id==PAUSE?local(L"Tạm dừng",L"Pause"):id==NOTES_MENU?tr(L"Notes"):id==UI_ALL?tr(L"All"):id==UI_FAVORITES?tr(L"Favorites"):id==UI_QUEUE?tr(L"Queue"):id==UI_CLOSE?tr(L"Close"):id==UI_MINIMIZE?local(L"Thu nhỏ",L"Minimize"):id==UI_SEARCH_CLEAR?local(L"Xóa tìm kiếm",L"Clear search"):id==UI_BATCH_PASTE?local(L"Dán đã chọn",L"Paste selected"):id==UI_BATCH_DESELECT?local(L"Bỏ chọn",L"Deselect"):L"";HWND h=ctrl(L"BUTTON",name,BS_OWNERDRAW|WS_TABSTOP,id);modernizeButton(h);return h;}

static DWORD mainThreadId=0;
static wstring makeUUID(){
 BYTE b[16]{};
 if(BCryptGenRandom(nullptr,b,16,BCRYPT_USE_SYSTEM_PREFERRED_RNG)<0){
  ULONGLONG t=GetTickCount64();for(int i=0;i<16;i++)b[i]=(BYTE)((t>>((i&7)*8))^(i*37+11));
 }
 b[6]=(b[6]&0x0F)|0x40;b[8]=(b[8]&0x3F)|0x80;
 wchar_t out[40]{};
 swprintf(out,40,L"%02X%02X%02X%02X-%02X%02X-%02X%02X-%02X%02X-%02X%02X%02X%02X%02X%02X",
  b[0],b[1],b[2],b[3],b[4],b[5],b[6],b[7],b[8],b[9],b[10],b[11],b[12],b[13],b[14],b[15]);
 return out;
}
static void runOnUIThread(std::function<void()> fn){
 if(!fn)return;
 if(GetCurrentThreadId()==mainThreadId||!window||!IsWindow(window)){fn();return;}
 SendMessageW(window,WM_APP+25,0,reinterpret_cast<LPARAM>(&fn));
}
static bool copyTextTransient(const wstring& text){
 if(text.empty())return false;
 size_t bytes=(text.size()+1)*sizeof(wchar_t);
 HGLOBAL mem=GlobalAlloc(GMEM_MOVEABLE,bytes);if(!mem)return false;
 void* p=GlobalLock(mem);if(!p){GlobalFree(mem);return false;}
 memcpy(p,text.c_str(),bytes);GlobalUnlock(mem);
 if(!openClipboardForCopy()){GlobalFree(mem);return false;}
 if(!EmptyClipboard()){CloseClipboard();GlobalFree(mem);return false;}
 bool ok=SetClipboardData(CF_UNICODETEXT,mem)!=nullptr;
 if(!ok)GlobalFree(mem);
 CloseClipboard();
 sequence=GetClipboardSequenceNumber();
 return ok;
}
static bool copyFilesToClipboardTransient(const wstring& filePath){
 if(filePath.empty())return false;
 DROPFILES df{};df.pFiles=sizeof(df);df.fWide=TRUE;
 size_t bytes=sizeof(df)+(filePath.size()+2)*sizeof(wchar_t);
 HGLOBAL mem=GlobalAlloc(GMEM_MOVEABLE,bytes);if(!mem)return false;
 BYTE* p=(BYTE*)GlobalLock(mem);if(!p){GlobalFree(mem);return false;}
 memcpy(p,&df,sizeof(df));
 memcpy(p+sizeof(df),filePath.c_str(),(filePath.size()+1)*sizeof(wchar_t));
 memset(p+sizeof(df)+(filePath.size()+1)*sizeof(wchar_t),0,sizeof(wchar_t));
 GlobalUnlock(mem);
 if(!openClipboardForCopy()){GlobalFree(mem);return false;}
 if(!EmptyClipboard()){CloseClipboard();GlobalFree(mem);return false;}
 bool ok=SetClipboardData(CF_HDROP,mem)!=nullptr;
 if(!ok)GlobalFree(mem);
 CloseClipboard();
 sequence=GetClipboardSequenceNumber();
 return ok;
}
static void removeDirRecursive(const wstring& dir){
 WIN32_FIND_DATAW d{};HANDLE h=FindFirstFileW((dir+L"\\*").c_str(),&d);
 if(h!=INVALID_HANDLE_VALUE){
  do{
   if(wcscmp(d.cFileName,L".")==0||wcscmp(d.cFileName,L"..")==0)continue;
   wstring child=dir+L"\\"+d.cFileName;
   if(d.dwFileAttributes&FILE_ATTRIBUTE_DIRECTORY)removeDirRecursive(child);
   else DeleteFileW(child.c_str());
  }while(FindNextFileW(h,&d));
  FindClose(h);
 }
 RemoveDirectoryW(dir.c_str());
}
static void cleanupOrphanedFiles(){
 if(path.empty())return;
 wstring baseDir=path.substr(0,path.find_last_of(L"\\"));
 vector<wstring> roots={baseDir+L"\\Phone Imports",baseDir+L"\\LAN Received"};
 vector<wstring> livePaths;
 auto collect=[&](const vector<Clip>& list){
  for(const auto& c:list)for(const auto& p:c.parts){
   if(p.name!=L"files"||p.data.size()<sizeof(DROPFILES))continue;
   HGLOBAL mem=GlobalAlloc(GMEM_MOVEABLE,p.data.size());if(!mem)continue;
   void* q=GlobalLock(mem);if(q){memcpy(q,p.data.data(),p.data.size());GlobalUnlock(mem);
    UINT n=DragQueryFileW((HDROP)mem,0xFFFFFFFF,nullptr,0);
    for(UINT i=0;i<n;i++){UINT len=DragQueryFileW((HDROP)mem,i,nullptr,0);if(len>0&&len<32767){wstring s(len,L'\0');DragQueryFileW((HDROP)mem,i,s.data(),len+1);livePaths.push_back(lower(s));}}
   }GlobalFree(mem);
  }
 };
 collect(history);collect(serialQueue);
 for(const auto& root:roots){
  WIN32_FIND_DATAW d{};HANDLE h=FindFirstFileW((root+L"\\*").c_str(),&d);
  if(h==INVALID_HANDLE_VALUE)continue;
  do{
   if(wcscmp(d.cFileName,L".")==0||wcscmp(d.cFileName,L"..")==0)continue;
   if(wcsncmp(d.cFileName,L".ocp-upload-",12)==0){
    ULONGLONG ft=(ULONGLONG(d.ftLastWriteTime.dwHighDateTime)<<32)|d.ftLastWriteTime.dwLowDateTime;
    ULONGLONG now=nowStamp();
    if(now>ft&&(now-ft)>600ULL*10000000ULL){
     wstring stale=root+L"\\"+d.cFileName;
     if(d.dwFileAttributes&FILE_ATTRIBUTE_DIRECTORY)removeDirRecursive(stale);
     else DeleteFileW(stale.c_str());
    }
    continue;
   }
   if(!(d.dwFileAttributes&FILE_ATTRIBUTE_DIRECTORY)){
    wstring fp=root+L"\\"+d.cFileName, fpLow=lower(fp);
    bool used=false;
    for(const auto& lp:livePaths){if(lp==fpLow){used=true;break;}}
    if(!used)DeleteFileW(fp.c_str());
    continue;
   }
   wstring sub=root+L"\\"+d.cFileName, subLow=lower(sub)+L"\\";
   bool used=false;
   for(const auto& lp:livePaths){if(lp.rfind(subLow,0)==0){used=true;break;}}
   if(!used)removeDirRecursive(sub);
  }while(FindNextFileW(h,&d));
  FindClose(h);
 }
}

static void mainHeader(HDC dc,RECT r){
 wallpaperSurface(dc,r,window);
 // Top header row matching macOS ContentView (app badge + title/version + soft action buttons)
 BYTE cardAlpha=hasWallpaper()?174:255;
 alphaRect(dc,{14,28,56,70},panelColor(),cardAlpha,13);
 glyph(dc,35,49,2,muted(),false,1.02f);
 textAt(dc,{66,28,r.right-136,51},L"Open Clipboard",titleFont,inkColor());
 textAt(dc,{66,51,r.right-136,70},L"v" OCP_VERSION L" · build " OCP_BUILD,smallFont,muted());
 int sy=(int)(INT_PTR)GetPropW(window,L"OCPSearchY"),fy=(int)(INT_PTR)GetPropW(window,L"OCPFilterY"),ly=(int)(INT_PTR)GetPropW(window,L"OCPListY"),my=(int)(INT_PTR)GetPropW(window,L"OCPMultiY");
 int typeW=(int)(INT_PTR)GetPropW(window,L"OCPTypeW");
 if(!queueTab){
  RECT searchCard{13,sy,r.right-13,sy+38};
  alphaRect(dc,searchCard,panelColor(),cardAlpha,13);
  glyph(dc,29,sy+19,16,muted(),false,0.82f);
  RECT filterCard{13,fy,r.right-13,fy+34};
  alphaRect(dc,filterCard,panelColor(),hasWallpaper()?174:217,11);
  if(my>0){
   RECT multiCard{13,my,r.right-13,my+36};
   alphaRect(dc,multiCard,accent(),lightTheme()?30:44,10);
   wstring selTxt=to_wstring(selectedIndices().size())+(vietnamese?L" mục đã chọn":L" items selected");
   textAt(dc,{24,my,r.right-230,my+36},selTxt,uiFont,inkColor());
  }
 }
 if(!queueTab&&filtered.empty()){
  int y=(r.bottom-36+ly)/2-36;
  alphaCircle(dc,r.right/2,y,24,panelColor(),hasWallpaper()?180:255);
  glyph(dc,r.right/2,y,2,muted(),false,1.15f);
  textAt(dc,{24,y+30,r.right-24,y+56},historyLoading?local(L"Đang tải lịch sử…",L"Loading history…"):local(L"Chưa có mục clipboard",L"No clippings"),titleFont,inkColor(),DT_CENTER|DT_SINGLELINE|DT_VCENTER|DT_NOPREFIX);
  textAt(dc,{24,y+56,r.right-24,y+78},historyLoading?local(L"Đang giải mã dữ liệu nền, app sẽ tự cập nhật.",L"Decrypting history in the background."):(input(searchBox).empty()&&!typeFilter&&!dateFilter&&sourceFilter.empty()?local(L"Sao chép văn bản, ảnh hoặc tệp để bắt đầu.",L"Copy text, an image or files to get started."):local(L"Thử tìm kiếm hoặc bộ lọc khác.",L"Try another search or filter.")),uiFont,muted(),DT_CENTER|DT_SINGLELINE|DT_VCENTER|DT_NOPREFIX);
 }else if(queueTab&&serialQueue.empty()){
  int qTop=(int)(INT_PTR)GetPropW(window,L"OCPQueueY");
  int y=(r.bottom-80+qTop)/2-34;
  alphaCircle(dc,r.right/2,y,24,panelColor(),hasWallpaper()?180:255);
  glyph(dc,r.right/2,y,5,muted(),false,1.15f);
  textAt(dc,{24,y+30,r.right-24,y+56},local(L"Hàng đợi trống",L"Queue is empty"),titleFont,inkColor(),DT_CENTER|DT_SINGLELINE|DT_VCENTER|DT_NOPREFIX);
  textAt(dc,{24,y+56,r.right-24,y+78},local(L"Chọn mục trong lịch sử rồi bấm Thêm vào hàng đợi.",L"Select items in history and click Add to queue."),uiFont,muted(),DT_CENTER|DT_SINGLELINE|DT_VCENTER|DT_NOPREFIX);
 }
 // Bottom macOS-style footer bar: status dot + text | Sync cloud | Storage drive | shortcut pill | ... button
 int fyBot=r.bottom-36;
 int midY=fyBot+18;
 COLORREF dotCol=paused?RGB(255,159,10):RGB(52,199,89);
 alphaCircle(dc,20,midY,4,dotCol,255);
 wstring st=status?input(status):tr(paused?L"Paused":L"Recording");
 int rightEdge=r.right-44;
 // Shortcut label (borderless like macOS footer)
 wstring scTxt=!shortcuts.empty()?shortcutLabel(shortcuts.front()):L"Ctrl+Shift+V";
 if(!scTxt.empty()&&scTxt!=L"—"&&r.right>=480){
  auto pf=SelectObject(dc,smallFont);SIZE ssz{};GetTextExtentPoint32W(dc,scTxt.c_str(),(int)scTxt.size(),&ssz);SelectObject(dc,pf);
  int pillW=ssz.cx+8;
  RECT pill{rightEdge-pillW,midY-10,rightEdge,midY+10};
  textAt(dc,pill,scTxt,smallFont,muted(),DT_RIGHT|DT_SINGLELINE|DT_VCENTER|DT_NOPREFIX);
  rightEdge-=pillW+10;
 }
 // Storage indicator (drive icon + size)
 wstring storeTxt=L"—";
 if(storageKnown){const wchar_t* unit=L"KB";double v=storageBytes/1024.;if(v>=1024){v/=1024;unit=L"MB";}if(v>=1024){v/=1024;unit=L"GB";}wchar_t b[48]{};swprintf(b,48,L"%.1f %ls",v,unit);storeTxt=b;}
 {
  auto pf=SelectObject(dc,smallFont);SIZE sz{};GetTextExtentPoint32W(dc,storeTxt.c_str(),(int)storeTxt.size(),&sz);SelectObject(dc,pf);
  int bx=rightEdge-sz.cx;
  textAt(dc,{bx,fyBot+1,rightEdge,r.bottom},storeTxt,smallFont,muted(),DT_RIGHT|DT_SINGLELINE|DT_VCENTER|DT_NOPREFIX);
  glyph(dc,bx-10,midY,30,muted(),false,0.62f);
  rightEdge=bx-22;
 }
 // Divider
 alphaRect(dc,{rightEdge,midY-7,rightEdge+1,midY+7},inkColor(),lightTheme()?26:34,0);
 rightEdge-=8;
 // Sync indicator (cloud icon + Sync)
 {
  bool synced=ocp_live_status()==2;
  wstring syncTxt=synced?L"Sync":L"Sync —";
  auto pf=SelectObject(dc,smallFont);SIZE sz{};GetTextExtentPoint32W(dc,syncTxt.c_str(),(int)syncTxt.size(),&sz);SelectObject(dc,pf);
  int bx=rightEdge-sz.cx;
  textAt(dc,{bx,fyBot+1,rightEdge,r.bottom},syncTxt,smallFont,synced?accent():muted(),DT_RIGHT|DT_SINGLELINE|DT_VCENTER|DT_NOPREFIX);
  glyph(dc,bx-11,midY,29,synced?accent():muted(),false,0.64f);
  rightEdge=bx-24;
 }
 textAt(dc,{30,fyBot+1,max(60,rightEdge),r.bottom},st,smallFont,muted());
}
static void paintMainHeader(HDC dc,RECT r){
 DoubleBuf db(dc,r);
 mainHeader(db.dc(),{0,0,r.right-r.left,r.bottom-r.top});
}
static ULONGLONG folderBytes(const wstring& root){
 WIN32_FIND_DATAW d{};HANDLE h=FindFirstFileW((root+L"\\*").c_str(),&d);if(h==INVALID_HANDLE_VALUE)return 0;ULONGLONG total=0;
 do{if(wcscmp(d.cFileName,L".")==0||wcscmp(d.cFileName,L"..")==0||(d.dwFileAttributes&FILE_ATTRIBUTE_REPARSE_POINT))continue;
 if(d.dwFileAttributes&FILE_ATTRIBUTE_DIRECTORY)total+=folderBytes(root+L"\\"+d.cFileName);else total+=(ULONGLONG(d.nFileSizeHigh)<<32)|d.nFileSizeLow;}while(FindNextFileW(h,&d));FindClose(h);return total;
}
struct StorageScan { HWND hwnd;wstring root; };
static DWORD WINAPI storageWorker(void* p){auto* scan=(StorageScan*)p;ULONGLONG bytes=folderBytes(scan->root);PostMessageW(scan->hwnd,WM_APP+12,(WPARAM)(DWORD)bytes,(LPARAM)(DWORD)(bytes>>32));delete scan;InterlockedExchange(&storageBusy,0);return 0;}
static void scheduleStorage(){if(path.empty()||InterlockedCompareExchange(&storageBusy,1,0)!=0)return;auto* scan=new StorageScan{window,path.substr(0,path.find_last_of(L"\\"))};if(!QueueUserWorkItem(storageWorker,scan,WT_EXECUTEDEFAULT)){delete scan;InterlockedExchange(&storageBusy,0);}}
static void updateStorageFooter(){if(!storageStatus)return;wstring label=ocp_live_status()==2?L"Sync  |  ":L"Sync —  |  ";if(storageKnown){const wchar_t* unit=L"KB";double v=storageBytes/1024.;if(v>=1024){v/=1024;unit=L"MB";}if(v>=1024){v/=1024;unit=L"GB";}wchar_t b[80]{};swprintf(b,80,L"%.1f %ls",v,unit);label+=b;}else label+=L"—";if(input(storageStatus)!=label)SetWindowTextW(storageStatus,label.c_str());}
static void layout(int w,int h){
 if(!window||w<=0||h<=0)return;
 int width=max(280,w-26);
 bool searchHas=!input(searchBox).empty();
 bool multi=(!queueTab&&selectedIndices().size()>1);
 bool listVis=(!queueTab&&!filtered.empty());
 lastListVisible=listVis;lastSearchHasText=searchHas;lastMultiBar=multi;
 HDWP dwp=BeginDeferWindowPos(36);
 auto place=[&](HWND ctrlHwnd,int x,int y,int cx,int cy,bool vis){
  if(!ctrlHwnd)return;
  UINT fl=SWP_NOZORDER|SWP_NOACTIVATE|SWP_NOCOPYBITS|(vis?SWP_SHOWWINDOW:SWP_HIDEWINDOW);
  if(dwp)dwp=DeferWindowPos(dwp,ctrlHwnd,nullptr,x,y,max(0,cx),max(0,cy),fl);
  else{SetWindowPos(ctrlHwnd,nullptr,x,y,max(0,cx),max(0,cy),fl);}
 };
 place(GetDlgItem(window,UI_MINIMIZE),w-70,4,28,22,true);
 place(GetDlgItem(window,UI_CLOSE),w-38,4,28,22,true);
 int top[]={PAUSE,NOTES_MENU,UI_MENU};
 for(int i=0;i<3;i++)place(GetDlgItem(window,top[i]),w-13-34-(2-i)*40,32,34,34,true);
 int actions[]={COPY,PASTE,UI_PREVIEW,FAV,QUEUE_ADD,PIN,FLOAT_NOTE,UI_LAN};
 int cols=w>=780?8:4, rows=8/cols, toolY=80, toolH=38, gap=6;
 int cellW=(width-(cols-1)*gap)/cols;
 for(int i=0;i<8;i++){
  int col=i%cols, row=i/cols;
  int x=13+col*(cellW+gap);
  int cw=(col==cols-1)?(13+width-x):cellW;
  place(GetDlgItem(window,actions[i]),x,toolY+row*(toolH+gap),cw,toolH,true);
 }
 int tabY=toolY+rows*(toolH+gap)+4;
 int tabs[]={UI_ALL,UI_FAVORITES,UI_QUEUE};
 int tabW=(width-2*gap)/3;
 for(int i=0;i<3;i++){
  int x=13+i*(tabW+gap);
  int cw=(i==2)?(13+width-x):tabW;
  place(GetDlgItem(window,tabs[i]),x,tabY,cw,38,true);
 }
 int searchY=tabY+46,filterY=searchY+44,multiY=multi?(filterY+40):0,listY=multi?(multiY+42):(filterY+40);
 SetPropW(window,L"OCPSearchY",(HANDLE)(INT_PTR)searchY);
 SetPropW(window,L"OCPFilterY",(HANDLE)(INT_PTR)filterY);
 SetPropW(window,L"OCPMultiY",(HANDLE)(INT_PTR)multiY);
 SetPropW(window,L"OCPListY",(HANDLE)(INT_PTR)listY);
 SetPropW(window,L"OCPQueueY",(HANDLE)(INT_PTR)(tabY+46));
 int typeW=max(108,min(150,width/4));
 SetPropW(window,L"OCPTypeW",(HANDLE)(INT_PTR)typeW);
 int clearW=searchHas?26:0;
 place(searchBox,44,searchY+9,max(60,width-typeW-44-clearW-8),22,!queueTab);
 place(GetDlgItem(window,UI_SEARCH_CLEAR),w-16-typeW-8-26,searchY+7,24,24,!queueTab&&searchHas);
 place(GetDlgItem(window,UI_TYPE),w-16-typeW,searchY+4,typeW,30,!queueTab);
 int filters[]={UI_SORT,UI_SOURCE,UI_DATE};
 int fw=width-6;
 for(int i=0;i<3;i++){
  int x=16+i*fw/3;
  int cw=(i==2)?(16+fw-x):(fw/3-4);
  place(GetDlgItem(window,filters[i]),x,filterY+3,cw,28,!queueTab);
 }
 place(GetDlgItem(window,UI_BATCH_PASTE),w-13-112-94-12,multiY+4,112,28,multi);
 place(GetDlgItem(window,UI_BATCH_DESELECT),w-13-94-6,multiY+4,94,28,multi);
 int avail=max(60,h-listY-40),ph=previewVisible?max(72,avail/3):0;
 place(listbox,13,listY,width,max(45,avail-ph),listVis);
 place(preview,13,listY+avail-ph+4,width,max(0,ph-4),!queueTab&&previewVisible);
 int qY=tabY+46;
 place(inlineQueue,13,qY,width,max(60,h-qY-84),queueTab&&!serialQueue.empty());
 int qIds[]={UI_QUEUE_UP,UI_QUEUE_DOWN,UI_QUEUE_REMOVE,UI_QUEUE_NEXT,UI_QUEUE_CLEAR};
 // Weighted widths so longer labels like "Paste next" / "Clear queue" never truncate
 int qWeights[]={17,17,18,26,22};
 int qX=13;
 for(int i=0;i<5;i++){
  int cw=(i==4)?(13+width-qX):((width-4*gap)*qWeights[i]/100);
  place(GetDlgItem(window,qIds[i]),qX,h-76,cw,32,queueTab);
  qX+=cw+gap;
 }
 place(GetDlgItem(window,UI_MORE),w-40,h-32,28,28,true);
 if(dwp)EndDeferWindowPos(dwp);
 RedrawWindow(window,nullptr,nullptr,RDW_INVALIDATE|RDW_NOERASE|RDW_ALLCHILDREN|RDW_UPDATENOW);
}
static void applyPrefs(bool doRefresh=true);
static void chooseAccent(){static COLORREF colors[16]{};CHOOSECOLORW c{};c.lStructSize=sizeof(c);c.hwndOwner=window;c.rgbResult=accent();c.lpCustColors=colors;c.Flags=CC_RGBINIT|CC_FULLOPEN;if(ChooseColorW(&c)){customAccent=c.rgbResult;writePrefs();applyPrefs();}}
static Gdiplus::Bitmap* wallpaper=nullptr;
static bool hasWallpaper(){return wallpaper!=nullptr;}
static wstring wallpaperPath(){return path.empty()?L"":path.substr(0,path.find_last_of(L"\\")+1)+L"wallpaper.img";}
struct BgCache{
 HDC dc=nullptr;HBITMAP bmp=nullptr,old=nullptr;
 int w=0,h=0,th=-1,op=-1;COLORREF base=0;bool hasWp=false;
 void clear(){if(dc){SelectObject(dc,old);DeleteObject(bmp);DeleteDC(dc);dc=nullptr;bmp=nullptr;old=nullptr;w=h=0;}}
} gBgCache;
static void invalidateBgCache(){gBgCache.clear();}
static void loadWallpaper(){delete wallpaper;wallpaper=nullptr;invalidateBgCache();auto file=wallpaperPath();if(file.empty())return;Gdiplus::Bitmap src(file.c_str());if(src.GetLastStatus()==Gdiplus::Ok&&src.GetWidth()>0&&src.GetHeight()>0&&src.GetWidth()<=12000&&src.GetHeight()<=12000){UINT width=src.GetWidth(),height=src.GetHeight();double scale=min(1.,1800./max(width,height));wallpaper=new Gdiplus::Bitmap(max(1u,(UINT)(width*scale)),max(1u,(UINT)(height*scale)),PixelFormat32bppARGB);Gdiplus::Graphics g(wallpaper);g.SetInterpolationMode(Gdiplus::InterpolationModeHighQualityBicubic);g.DrawImage(&src,0,0,wallpaper->GetWidth(),wallpaper->GetHeight());}}
static void chooseWallpaper(){wchar_t file[MAX_PATH]{};OPENFILENAMEW o{};o.lStructSize=sizeof(o);o.hwndOwner=window;o.lpstrFile=file;o.nMaxFile=MAX_PATH;o.lpstrFilter=L"Images\0*.png;*.jpg;*.jpeg;*.bmp\0\0";o.Flags=OFN_FILEMUSTEXIST|OFN_PATHMUSTEXIST;if(!GetOpenFileNameW(&o))return;WIN32_FILE_ATTRIBUTE_DATA d{};if(!GetFileAttributesExW(file,GetFileExInfoStandard,&d)||d.nFileSizeHigh||d.nFileSizeLow>40*1024*1024)return;{Gdiplus::Bitmap img(file);if(img.GetLastStatus()!=Gdiplus::Ok||!img.GetWidth()||!img.GetHeight()||img.GetWidth()>12000||img.GetHeight()>12000)return;}auto p=wallpaperPath();if(p.empty())return;if(CopyFileW(file,p.c_str(),FALSE)){loadWallpaper();applyPrefs();}}
static void removeWallpaper(){auto p=wallpaperPath();if(!p.empty()&&DeleteFileW(p.c_str())){delete wallpaper;wallpaper=nullptr;invalidateBgCache();applyPrefs();}}
static void ensureBgCache(HDC refDC,int width,int height){
 COLORREF bc=baseColor();
 bool wp=(wallpaper!=nullptr);
 if(gBgCache.dc&&gBgCache.w==width&&gBgCache.h==height&&gBgCache.th==paletteIndex()&&gBgCache.op==wallpaperOpacity&&gBgCache.base==bc&&gBgCache.hasWp==wp)return;
 gBgCache.clear();
 if(width<=0||height<=0||(uint64_t)width*height>16000000ULL)return;
 gBgCache.dc=CreateCompatibleDC(refDC);if(!gBgCache.dc)return;
 gBgCache.bmp=CreateCompatibleBitmap(refDC,width,height);
 if(!gBgCache.bmp){DeleteDC(gBgCache.dc);gBgCache.dc=nullptr;return;}
 gBgCache.old=(HBITMAP)SelectObject(gBgCache.dc,gBgCache.bmp);
 gBgCache.w=width;gBgCache.h=height;gBgCache.th=paletteIndex();gBgCache.op=wallpaperOpacity;gBgCache.base=bc;gBgCache.hasWp=wp;
 // Subtle vertical surface gradient matching macOS window background
 Gdiplus::Graphics g(gBgCache.dc);
 COLORREF topC=lightTheme()?blendColor(bc,RGB(255,255,255),0.25):(paletteIndex()==2?bc:blendColor(bc,RGB(40,46,58),0.22));
 COLORREF botC=bc;
 Gdiplus::LinearGradientBrush grad(Gdiplus::Point(0,0),Gdiplus::Point(0,height),
  Gdiplus::Color(255,GetRValue(topC),GetGValue(topC),GetBValue(topC)),
  Gdiplus::Color(255,GetRValue(botC),GetGValue(botC),GetBValue(botC)));
 g.FillRectangle(&grad,0,0,width,height);
 if(wallpaper){
  float scale=max((float)width/wallpaper->GetWidth(),(float)height/wallpaper->GetHeight());
  float dw=wallpaper->GetWidth()*scale,dh=wallpaper->GetHeight()*scale;
  Gdiplus::ColorMatrix matrix={{{1,0,0,0,0},{0,1,0,0,0},{0,0,1,0,0},{0,0,0,(float)wallpaperOpacity/100.f,0},{0,0,0,0,1}}};
  Gdiplus::ImageAttributes attr;attr.SetColorMatrix(&matrix);
  g.SetInterpolationMode(Gdiplus::InterpolationModeHighQualityBicubic);
  g.DrawImage(wallpaper,Gdiplus::RectF((width-dw)/2.f,(height-dh)/2.f,dw,dh),0,0,(float)wallpaper->GetWidth(),(float)wallpaper->GetHeight(),Gdiplus::UnitPixel,&attr);
 }
}
static void wallpaperSurface(HDC dc,RECT r,HWND control,int ctrlOffX,int ctrlOffY){
 if(!window){solid(dc,r,baseColor());return;}
 RECT full{};GetClientRect(window,&full);
 int width=full.right,height=full.bottom;
 if(width<=0||height<=0){solid(dc,r,baseColor());return;}
 ensureBgCache(dc,width,height);
 if(!gBgCache.dc){solid(dc,r,baseColor());return;}
 POINT origin{0,0};
 if(control&&control!=window)MapWindowPoints(control,window,&origin,1);
 BitBlt(dc,r.left,r.top,r.right-r.left,r.bottom-r.top,gBgCache.dc,origin.x+ctrlOffX+r.left,origin.y+ctrlOffY+r.top,SRCCOPY);
}
static void applyPrefs(bool doRefresh){
 invalidateBgCache();
 if(baseBrush)DeleteObject(baseBrush);if(panelBrush)DeleteObject(panelBrush);baseBrush=CreateSolidBrush(baseColor());panelBrush=CreateSolidBrush(panelColor());
 if(listbox){syncClipListScrollBar(listbox);applyDarkScrollbar(listbox);InvalidateRect(listbox,nullptr,FALSE);}
 if(inlineQueue)applyDarkScrollbar(inlineQueue);
 if(preview)applyDarkScrollbar(preview);
 HFONT old=rowFont;rowFont=CreateFontW(-textSize,0,0,0,FW_MEDIUM,FALSE,FALSE,FALSE,DEFAULT_CHARSET,OUT_DEFAULT_PRECIS,CLIP_DEFAULT_PRECIS,CLEARTYPE_QUALITY,DEFAULT_PITCH,L"Segoe UI");if(old)DeleteObject(old);SetWindowPos(window,keepOnTop?HWND_TOPMOST:HWND_NOTOPMOST,0,0,0,0,SWP_NOMOVE|SWP_NOSIZE|SWP_NOACTIVATE);LONG_PTR ex=GetWindowLongPtrW(window,GWL_EXSTYLE);if(windowOpacity<100){SetWindowLongPtrW(window,GWL_EXSTYLE,ex|WS_EX_LAYERED);SetLayeredWindowAttributes(window,0,(BYTE)(255*windowOpacity/100),LWA_ALPHA);}else SetWindowLongPtrW(window,GWL_EXSTYLE,ex&~WS_EX_LAYERED);InvalidateRect(searchBox,nullptr,TRUE);if(doRefresh)refresh();EnumThreadWindows(GetCurrentThreadId(),repaintOCPWindow,0);
}
static NOTIFYICONDATAW tray{};
static UINT taskbarCreated=0;
static bool trayAdded=false;
static void applyTrayVisibility(){
 if(showTrayIcon&&!trayAdded){trayAdded=Shell_NotifyIconW(NIM_ADD,&tray)!=FALSE;}
 else if(!showTrayIcon&&trayAdded){Shell_NotifyIconW(NIM_DELETE,&tray);trayAdded=false;}
}
static void setTrayVisibility(bool visible){showTrayIcon=visible;applyTrayVisibility();writePrefs();}
static void traySettings(){
 int result=MessageBoxW(window,vietnamese?L"Hiện icon Open Clipboard Pro trong khay hệ thống?\n\nCó: hiện icon. Không: ẩn icon (ứng dụng tiếp tục chạy).\nMở lại bằng phím tắt hoặc chạy lại EXE.":L"Show the Open Clipboard Pro tray icon?\n\nYes: show. No: hide (app keeps running).\nReopen using the shortcut or launch the EXE again.",vietnamese?L"Cài đặt icon khay hệ thống":L"Tray icon settings",MB_YESNOCANCEL|MB_ICONQUESTION|(showTrayIcon?MB_DEFBUTTON1:MB_DEFBUTTON2));
 if(result==IDYES||result==IDNO)setTrayVisibility(result==IDYES);
}

struct OCPDiscoverApp { const wchar_t *name,*repo,*mac,*win; };
static const OCPDiscoverApp ocpDiscoverApps[] = {
 {L"Open Media Player",L"open-media-player",L"/bin/bash -c 'set -e; p=$(mktemp); trap \"rm -f \\\"$p\\\"\" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/open-media-player/main/open-media-player/install-mac-stable.sh -o \"$p\"; /bin/bash \"$p\"'",L"powershell.exe -NoProfile -Command \"& ([scriptblock]::Create((Invoke-WebRequest -UseBasicParsing 'https://raw.githubusercontent.com/trisanghy/open-media-player/main/open-media-player/install-windows-stable.ps1').Content))\""},
 {L"Open IPTV Pro",L"open-iptv-pro",L"/bin/bash -c 'set -e; p=$(mktemp); trap \"rm -f \\\"$p\\\"\" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/open-iptv-pro/main/scripts/install-mac-stable.sh -o \"$p\"; /bin/bash \"$p\" electron'",L"powershell.exe -NoProfile -Command \"& ([scriptblock]::Create((Invoke-WebRequest -UseBasicParsing 'https://raw.githubusercontent.com/trisanghy/open-iptv-pro/main/scripts/install-windows-stable.ps1').Content)) -Edition electron\""},
 {L"Keep Screen On",L"keep-screen-on-apps-schedule",L"/bin/bash -c 'set -e; p=$(mktemp); trap \"rm -f \\\"$p\\\"\" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/keep-screen-on-apps-schedule/main/scripts/INSTALL_MAC_STABLE.sh -o \"$p\"; /bin/bash \"$p\"'",L"powershell.exe -NoProfile -Command \"& ([scriptblock]::Create((Invoke-WebRequest -UseBasicParsing 'https://raw.githubusercontent.com/trisanghy/keep-screen-on-apps-schedule/main/scripts/INSTALL_WINDOWS_STABLE.ps1').Content))\""},
 {L"UE BOOM Control",L"ue-boom-control",L"/bin/bash -c 'set -e; p=$(mktemp); trap \"rm -f \\\"$p\\\"\" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/ue-boom-control/main/ue-boom-control/scripts/install-mac-stable.sh -o \"$p\"; /bin/bash \"$p\"'",nullptr},
 {L"Open Clipboard Pro",L"open-clipboard-pro",L"/bin/bash -c 'set -e; p=$(mktemp); trap \"rm -f \\\"$p\\\"\" EXIT; curl -fsSL https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/macos.sh -o \"$p\"; /bin/bash \"$p\" --stable'",L"powershell.exe -NoProfile -Command \"& ([scriptblock]::Create((Invoke-WebRequest -UseBasicParsing 'https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/windows.ps1').Content))\""}
};
static void ocpDiscoverMenu(HMENU root) {
 HMENU about=CreatePopupMenu();
 AppendMenuW(about,MF_STRING|MF_GRAYED,0,L"Open Clipboard Pro - Trisanghy - MIT");
 AppendMenuW(about,MF_STRING|MF_GRAYED,0,L"Swift / SwiftUI / AppKit / C++ / Win32");
 AppendMenuW(about,MF_STRING,1830,L"GitHub");
 AppendMenuW(about,MF_STRING,1831,local(L"Trang chủ",L"Homepage"));
 for(int i=0;i<5;i++){
  const auto& a=ocpDiscoverApps[i]; HMENU sub=CreatePopupMenu();
  AppendMenuW(sub,MF_STRING|(a.mac?0:MF_GRAYED),1800+i*5,a.mac?local(L"macOS - Sao chép lệnh Stable",L"macOS - Copy Stable command"):local(L"macOS - Chưa phát hành",L"macOS - Not released on this platform"));
  AppendMenuW(sub,MF_STRING|(a.win?0:MF_GRAYED),1801+i*5,a.win?local(L"Windows - Sao chép lệnh Stable",L"Windows - Copy Stable command"):local(L"Windows - Chưa phát hành",L"Windows - Not released on this platform"));
  AppendMenuW(sub,MF_STRING,1802+i*5,L"GitHub Releases");
  AppendMenuW(sub,MF_STRING,1803+i*5,L"GitHub");
  AppendMenuW(sub,MF_STRING,1804+i*5,local(L"Trang chủ",L"Homepage"));
  AppendMenuW(about,MF_POPUP,(UINT_PTR)sub,a.name);
 }
 AppendMenuW(root,MF_POPUP,(UINT_PTR)about,local(L"Giới thiệu & ứng dụng",L"About & Apps"));
}
static bool openExternalUrl(HWND h,const wstring& url){
 if(url.empty())return false;
 HRESULT hr=CoInitializeEx(nullptr,COINIT_APARTMENTTHREADED|COINIT_DISABLE_OLE1DDE);
 bool didInit=(hr==S_OK);
 INT_PTR r=(INT_PTR)ShellExecuteW(h,L"open",url.c_str(),nullptr,nullptr,SW_SHOWNORMAL);
 if(r<=32)r=(INT_PTR)ShellExecuteW(nullptr,nullptr,url.c_str(),nullptr,nullptr,SW_SHOWNORMAL);
 if(r<=32&&(url.rfind(L"https://",0)==0||url.rfind(L"http://",0)==0)){
  wstring cmd=L"rundll32.exe url.dll,FileProtocolHandler \""+url+L"\"";
  vector<wchar_t> buf(cmd.begin(),cmd.end());buf.push_back(0);
  STARTUPINFOW si{};si.cb=sizeof(si);si.dwFlags=STARTF_USESHOWWINDOW;si.wShowWindow=SW_SHOWNORMAL;PROCESS_INFORMATION pi{};
  if(CreateProcessW(nullptr,buf.data(),nullptr,nullptr,FALSE,CREATE_NO_WINDOW,nullptr,nullptr,&si,&pi)){CloseHandle(pi.hThread);CloseHandle(pi.hProcess);r=33;}
 }
 if(didInit)CoUninitialize();
 return r>32;
}
static bool ocpDiscoverCommand(HWND h,int id) {
 if(id==1830||id==1831){openExternalUrl(h,id==1830?L"https://github.com/trisanghy":L"https://trisanghy.github.io/");return true;}
 if(id<1800||id>=1825)return false;
 const int index=(id-1800)/5;const auto& a=ocpDiscoverApps[index]; int action=(id-1800)%5;
 if(action==3||action==4){const wchar_t* homes[]={L"https://trisanghy.github.io/#du-an",L"https://trisanghy.github.io/projects/open-iptv-pro/",L"https://trisanghy.github.io/projects/open-awake/",L"https://trisanghy.github.io/ue/",L"https://trisanghy.github.io/projects/open-clipboard-pro/"};wstring url=action==3?wstring(L"https://github.com/trisanghy/")+a.repo:wstring(homes[index]);openExternalUrl(h,url);return true;}
 if(action==2){wstring url=wstring(L"https://github.com/trisanghy/")+a.repo+L"/releases";openExternalUrl(h,url);return true;}
 const wchar_t* cmd=action==0?a.mac:a.win;if(!cmd)return true;
 size_t bytes=(wcslen(cmd)+1)*sizeof(wchar_t); HGLOBAL mem=GlobalAlloc(GMEM_MOVEABLE,bytes);
 bool copied=false;
 if(mem){void* p=GlobalLock(mem);if(p){memcpy(p,cmd,bytes);GlobalUnlock(mem);if(OpenClipboard(h)){if(EmptyClipboard()&&SetClipboardData(CF_UNICODETEXT,mem)){mem=nullptr;copied=true;}CloseClipboard();}}if(mem)GlobalFree(mem);}
 MessageBoxW(h,copied?(action==0?local(L"Đã sao chép. Trên máy Mac: mở Terminal bằng ⌘ + Space, chuyển lệnh sang Mac, dán bằng ⌘ + V, nhấn Return và làm theo hướng dẫn.",L"Copied. On your Mac: open Terminal with Command + Space, transfer the command, paste with Command + V, press Return and follow the prompts."):local(L"Đã sao chép. Mở Start, tìm Windows PowerShell, dán bằng Ctrl + V, nhấn Enter và làm theo hướng dẫn.",L"Copied. Open Start, search for Windows PowerShell, paste with Ctrl + V, press Enter and follow the prompts.")):local(L"Không sao chép được.",L"Copy failed."),L"Open Clipboard Pro",MB_OK|(copied?MB_ICONINFORMATION:MB_ICONWARNING));
 return true;
}

static LONG updateBusy=0;
static void requestUpdateCheck(bool silent,bool lab=false);
static void openPhoneManager();
#include "settings.inc"
#include "phone_manager.inc"
static void openPhoneManager(){ocpphone::open();}


struct UpdateResult{bool silent=false,lab=false,success=false,newer=false;wstring version,buildLabel,error;};
static bool parseVersion(const wstring& value,int out[3]){
 size_t a=value.find_first_not_of(L"vV");if(a==wstring::npos)return false;
 wstring s=value.substr(a),part;size_t p=0;
 for(int i=0;i<3;i++){size_t e=s.find(L'.',p);part=s.substr(p,e==wstring::npos?s.size()-p:e-p);if(part.empty()||part.size()>3||any_of(part.begin(),part.end(),[](wchar_t c){return c<L'0'||c>L'9';}))return false;out[i]=_wtoi(part.c_str());if(e==wstring::npos)return i==2;p=e+1;}return false;
}
static bool newerVersion(const wstring& candidate){
 int a[3]{},b[3]{};if(!parseVersion(candidate,a)||!parseVersion(OCP_VERSION,b))return false;
 for(int i=0;i<3;i++)if(a[i]!=b[i])return a[i]>b[i];return false;
}
static bool fetchLatestStable(wstring& version,wstring& error){
 HINTERNET session=WinHttpOpen(L"OpenClipboardPro/" OCP_VERSION,WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY,WINHTTP_NO_PROXY_NAME,WINHTTP_NO_PROXY_BYPASS,0);
 if(!session){error=L"Không mở được kết nối cập nhật.";return false;}
 HINTERNET conn=WinHttpConnect(session,L"api.github.com",INTERNET_DEFAULT_HTTPS_PORT,0);
 HINTERNET req=conn?WinHttpOpenRequest(conn,L"GET",L"/repos/trisanghy/open-clipboard-pro/releases/latest",nullptr,WINHTTP_NO_REFERER,WINHTTP_DEFAULT_ACCEPT_TYPES,WINHTTP_FLAG_SECURE):nullptr;
 bool ok=false;vector<BYTE> body;
 if(req){
  WinHttpAddRequestHeaders(req,L"Accept: application/vnd.github+json\r\nUser-Agent: OpenClipboardPro\r\n",-1,WINHTTP_ADDREQ_FLAG_ADD|WINHTTP_ADDREQ_FLAG_REPLACE);
  if(WinHttpSendRequest(req,WINHTTP_NO_ADDITIONAL_HEADERS,0,WINHTTP_NO_REQUEST_DATA,0,0,0)&&WinHttpReceiveResponse(req,nullptr)){
   DWORD status=0,size=sizeof(status);
   if(WinHttpQueryHeaders(req,WINHTTP_QUERY_STATUS_CODE|WINHTTP_QUERY_FLAG_NUMBER,WINHTTP_HEADER_NAME_BY_INDEX,&status,&size,WINHTTP_NO_HEADER_INDEX)&&status==200){
    for(;;){DWORD available=0;if(!WinHttpQueryDataAvailable(req,&available)||!available)break;size_t old=body.size();body.resize(old+available);DWORD read=0;if(!WinHttpReadData(req,body.data()+old,available,&read)){body.clear();break;}body.resize(old+read);if(read==0)break;}
    if(!body.empty()){int n=MultiByteToWideChar(CP_UTF8,0,(LPCCH)body.data(),(int)body.size(),nullptr,0);if(n>0){wstring json(n,L'\0');MultiByteToWideChar(CP_UTF8,0,(LPCCH)body.data(),(int)body.size(),json.data(),n);size_t k=json.find(L"\"tag_name\"");if(k!=wstring::npos){size_t colon=json.find(L':',k),q=json.find(L'\"',colon+1),e=q==wstring::npos?wstring::npos:json.find(L'\"',q+1);if(q!=wstring::npos&&e!=wstring::npos){version=json.substr(q+1,e-q-1);if(!version.empty()&&(version[0]==L'v'||version[0]==L'V'))version.erase(0,1);int parsed[3]{};ok=parseVersion(version,parsed);}}}}}
  }
  WinHttpCloseHandle(req);
 }
 if(conn)WinHttpCloseHandle(conn);WinHttpCloseHandle(session);if(!ok)error=L"Không đọc được bản Stable mới nhất.";return ok;
}
static bool fetchLatestLab(wstring& buildLabel,wstring& sha7Out,wstring& error){
 HINTERNET session=WinHttpOpen(L"OpenClipboardPro/" OCP_VERSION,WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY,WINHTTP_NO_PROXY_NAME,WINHTTP_NO_PROXY_BYPASS,0);
 if(!session){error=L"Không mở được kết nối cập nhật.";return false;}
 HINTERNET conn=WinHttpConnect(session,L"raw.githubusercontent.com",INTERNET_DEFAULT_HTTPS_PORT,0);
 HINTERNET req=conn?WinHttpOpenRequest(conn,L"GET",L"/trisanghy/open-clipboard-pro/windows-preview-builds/windows/latest.json",nullptr,WINHTTP_NO_REFERER,WINHTTP_DEFAULT_ACCEPT_TYPES,WINHTTP_FLAG_SECURE):nullptr;
 bool ok=false;vector<BYTE> body;
 if(req){
  WinHttpAddRequestHeaders(req,L"Cache-Control: no-cache\r\nUser-Agent: OpenClipboardPro\r\n",-1,WINHTTP_ADDREQ_FLAG_ADD|WINHTTP_ADDREQ_FLAG_REPLACE);
  if(WinHttpSendRequest(req,WINHTTP_NO_ADDITIONAL_HEADERS,0,WINHTTP_NO_REQUEST_DATA,0,0,0)&&WinHttpReceiveResponse(req,nullptr)){
   DWORD status=0,size=sizeof(status);
   if(WinHttpQueryHeaders(req,WINHTTP_QUERY_STATUS_CODE|WINHTTP_QUERY_FLAG_NUMBER,WINHTTP_HEADER_NAME_BY_INDEX,&status,&size,WINHTTP_NO_HEADER_INDEX)&&status==200){
    for(;;){DWORD available=0;if(!WinHttpQueryDataAvailable(req,&available)||!available)break;size_t old=body.size();body.resize(old+available);DWORD read=0;if(!WinHttpReadData(req,body.data()+old,available,&read)){body.clear();break;}body.resize(old+read);if(read==0)break;}
    if(!body.empty()){
     int n=MultiByteToWideChar(CP_UTF8,0,(LPCCH)body.data(),(int)body.size(),nullptr,0);
     if(n>0){
      wstring json(n,L'\0');MultiByteToWideChar(CP_UTF8,0,(LPCCH)body.data(),(int)body.size(),json.data(),n);
      wstring sha,macBuild;
      size_t ks=json.find(L"\"source_sha\"");
      if(ks!=wstring::npos){size_t c=json.find(L':',ks),q=json.find(L'\"',c+1),e=q==wstring::npos?wstring::npos:json.find(L'\"',q+1);if(q!=wstring::npos&&e!=wstring::npos)sha=json.substr(q+1,e-q-1);}
      size_t kb=json.find(L"\"mac_build\"");
      if(kb!=wstring::npos){size_t c=json.find(L':',kb);if(c!=wstring::npos){size_t a=json.find_first_of(L"0123456789",c+1);if(a!=wstring::npos){size_t b=json.find_first_not_of(L"0123456789",a);macBuild=json.substr(a,b==wstring::npos?json.size()-a:b-a);}}}
      if(sha.size()>=7){sha7Out=sha.substr(0,7);buildLabel=macBuild.empty()?sha7Out:(L"build "+macBuild+L"-"+sha7Out);ok=true;}
     }
    }
   }
  }
  WinHttpCloseHandle(req);
 }
 if(conn)WinHttpCloseHandle(conn);WinHttpCloseHandle(session);if(!ok)error=L"Không đọc được bản Lab mới nhất.";return ok;
}
static void launchSilentUpdater(const wchar_t* scriptUrl){
 wstring cmd=L"powershell.exe -NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -Command \"[Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12; Start-Sleep -Milliseconds 900; & ([scriptblock]::Create((Invoke-WebRequest -UseBasicParsing '";
 cmd+=scriptUrl;
 cmd+=L"').Content))\"";
 STARTUPINFOW si{sizeof(si)};
 si.dwFlags=STARTF_USESHOWWINDOW;
 si.wShowWindow=SW_HIDE;
 PROCESS_INFORMATION pi{};
 vector<wchar_t> buf(cmd.begin(),cmd.end());buf.push_back(L'\0');
 if(CreateProcessW(nullptr,buf.data(),nullptr,nullptr,FALSE,CREATE_NO_WINDOW,nullptr,nullptr,&si,&pi)){
  CloseHandle(pi.hThread);
  CloseHandle(pi.hProcess);
  quitting=true;
  DestroyWindow(window);
 }else{
  MessageBoxW(window,local(L"Không thể khởi chạy trình cập nhật tự động.",L"Could not start automatic updater."),L"Open Clipboard Pro",MB_OK|MB_ICONWARNING);
 }
}
static void launchStableUpdater(){launchSilentUpdater(L"https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/windows.ps1");}
static void launchLabUpdater(){launchSilentUpdater(L"https://raw.githubusercontent.com/trisanghy/open-clipboard-pro/main/install/windows-preview.ps1");}
static DWORD WINAPI updateWorker(void* p){
 INT_PTR flags=(INT_PTR)p;bool silent=(flags&1)!=0,lab=(flags&2)!=0;auto* result=new UpdateResult;result->silent=silent;result->lab=lab;
 if(lab){
  wstring sha7;result->success=fetchLatestLab(result->buildLabel,sha7,result->error);
  wstring curBuild=OCP_BUILD;result->newer=result->success&&(curBuild.find(sha7)==wstring::npos);
 }else{
  result->success=fetchLatestStable(result->version,result->error);result->newer=result->success&&newerVersion(result->version);
 }
 InterlockedExchange(&updateBusy,0);if(window)PostMessageW(window,WM_APP+20,0,(LPARAM)result);else delete result;return 0;
}
static void requestUpdateCheck(bool silent,bool lab){if(InterlockedCompareExchange(&updateBusy,1,0)!=0)return;INT_PTR flags=(silent?1:0)|(lab?2:0);if(!QueueUserWorkItem(updateWorker,(void*)flags,WT_EXECUTEDEFAULT))InterlockedExchange(&updateBusy,0);}


static LRESULT CALLBACK proc(HWND h,UINT m,WPARAM w,LPARAM l){if(taskbarCreated&&m==taskbarCreated){trayAdded=false;applyTrayVisibility();return 0;}switch(m){
case WM_NCCALCSIZE:return 0;
case WM_NCPAINT:return 0;
case WM_NCACTIVATE:return TRUE;
case WM_ACTIVATE:if(LOWORD(w)!=WA_INACTIVE)RedrawWindow(h,nullptr,nullptr,RDW_INVALIDATE|RDW_ALLCHILDREN);return DefWindowProcW(h,m,w,l);
case WM_NCHITTEST:return borderHit(h,l,33);
case WM_GESTURE:{
 GESTUREINFO gi{sizeof(gi)};
 if(GetGestureInfo((HGESTUREINFO)l,&gi)){
  if(gi.dwID==GID_PAN){
   LONG previousY=(LONG)(LONG_PTR)GetPropW(h,L"OCPPanY"),carry=(LONG)(LONG_PTR)GetPropW(h,L"OCPPanCarry");
   if(gi.dwFlags&GF_BEGIN){previousY=gi.ptsLocation.y;carry=0;}
   carry+=previousY-gi.ptsLocation.y;int unit=max(12,rowHeight/3);int lines=max(-8,min(8,(int)(carry/unit)));carry-=lines*unit;
   HWND scroll=queueTab?inlineQueue:listbox;if(scroll)for(int i=0;i<abs(lines);++i)SendMessageW(scroll,WM_VSCROLL,lines>0?SB_LINEDOWN:SB_LINEUP,0);
   SetPropW(h,L"OCPPanY",(HANDLE)(LONG_PTR)gi.ptsLocation.y);SetPropW(h,L"OCPPanCarry",(HANDLE)(LONG_PTR)carry);
   if(gi.dwFlags&GF_END){RemovePropW(h,L"OCPPanY");RemovePropW(h,L"OCPPanCarry");}
  }
  CloseGestureInfoHandle((HGESTUREINFO)l);
 }
 return 0;
}
case WM_PAINT:{PAINTSTRUCT ps;HDC dc=BeginPaint(h,&ps);RECT r;GetClientRect(h,&r);paintMainHeader(dc,r);EndPaint(h,&ps);return 0;}
case WM_CREATE:window=h;mainThreadId=GetCurrentThreadId();applyBorderless(h);{GESTURECONFIG g{GID_PAN,GC_PAN|GC_PAN_WITH_INERTIA,0};SetGestureConfig(h,0,1,&g,sizeof(g));}makeFonts();migrateLanguageDefault();migratePasteSoundDefaults();readPrefs();readVisualPrefs();searchBox=ctrl(L"EDIT",L"",ES_AUTOHSCROLL|WS_TABSTOP,SEARCH);SetWindowSubclass(searchBox,searchPaint,10,0);
{int buttons[]={COPY,PASTE,UI_PREVIEW,FAV,QUEUE_ADD,PIN,FLOAT_NOTE,PAUSE,NOTES_MENU,UI_MENU,UI_ALL,UI_FAVORITES,UI_QUEUE,UI_CLOSE,UI_MINIMIZE,UI_TYPE,UI_SORT,UI_SOURCE,UI_DATE,UI_MORE,UI_LAN,UI_QUEUE_UP,UI_QUEUE_DOWN,UI_QUEUE_REMOVE,UI_QUEUE_NEXT,UI_QUEUE_CLEAR,UI_SEARCH_CLEAR,UI_BATCH_PASTE,UI_BATCH_DESELECT};for(int id:buttons)flatButton(id);}
registerClipListClass();listbox=ctrl(L"OCPClipList",L"",WS_VSCROLL|WS_TABSTOP,LIST);applyDarkScrollbar(listbox);
inlineQueue=ctrl(L"LISTBOX",L"",LBS_NOTIFY|LBS_OWNERDRAWFIXED|LBS_HASSTRINGS|LBS_NOINTEGRALHEIGHT|WS_VSCROLL|WS_TABSTOP,UI_QUEUE_LIST);SetWindowSubclass(inlineQueue,inlineQueueProc,2,0);SendMessageW(inlineQueue,LB_SETITEMHEIGHT,0,54);applyDarkScrollbar(inlineQueue);
preview=ctrl(L"EDIT",L"",ES_MULTILINE|ES_READONLY|ES_AUTOVSCROLL|WS_VSCROLL,PREVIEW);applyDarkScrollbar(preview);
status=ctrl(L"STATIC",L"",SS_ENDELLIPSIS,0);ShowWindow(status,SW_HIDE);SetWindowSubclass(status,statusSubclass,3,0);
storageStatus=ctrl(L"STATIC",L"",SS_RIGHT,0);ShowWindow(storageStatus,SW_HIDE);SetWindowSubclass(storageStatus,statusSubclass,3,0);
load();loadNotes();loadWallpaper();applyPrefs(false);startLive();tray.cbSize=sizeof(tray);tray.hWnd=h;tray.uID=1;tray.uFlags=NIF_MESSAGE|NIF_ICON|NIF_TIP;tray.uCallbackMessage=WM_APP+1;tray.hIcon=loadAppIcon(true);lstrcpynW(tray.szTip,L"Open Clipboard Pro",ARRAYSIZE(tray.szTip));taskbarCreated=RegisterWindowMessageW(L"TaskbarCreated");applyTrayVisibility();sequence=GetClipboardSequenceNumber();AddClipboardFormatListener(h);SetTimer(h,1,350,nullptr);SetTimer(h,3,3000,nullptr);SetTimer(h,4,900000,nullptr);scheduleStorage();updateStorageFooter();loadShortcuts();registerShortcuts();configurePasteHook();refresh();return 0;
case WM_DRAWITEM:{auto d=(DRAWITEMSTRUCT*)l;RECT r=d->rcItem;
 if(d->CtlID==UI_QUEUE_LIST){
  DoubleBuf db(d->hDC,r);HDC dc=db.dc();RECT lr{0,0,r.right-r.left,r.bottom-r.top};
  wallpaperSurface(dc,lr,inlineQueue,r.left,r.top);
  if(d->itemID==(UINT)-1||d->itemID>=serialQueue.size())return TRUE;
  const auto& c=serialQueue[d->itemID];
  bool chosen=(d->itemState&ODS_SELECTED)!=0,hover=(int)d->itemID==queueHoverRow;
  RECT q=lr;InflateRect(&q,-2,-3);
  if(chosen)alphaRect(dc,q,accent(),hasWallpaper()?78:56,12);
  else alphaRect(dc,q,hover?blendColor(panelColor(),accent(),0.08):panelColor(),hover?(hasWallpaper()?196:210):(hasWallpaper()?168:174),12);
  int mid=lr.bottom/2;
  RECT badge{12,mid-14,40,mid+14};
  alphaRect(dc,badge,accent(),chosen?220:54,9);
  textAt(dc,badge,to_wstring(d->itemID+1),uiFont,chosen?RGB(255,255,255):accent(),DT_CENTER|DT_SINGLELINE|DT_VCENTER|DT_NOPREFIX);
  wstring t=displayLabelPreview(c,180);for(auto& ch:t)if(ch==L'\r'||ch==L'\n'||ch==L'\t')ch=L' ';
  textAt(dc,{50,mid-18,lr.right-14,mid+2},t,rowFont,inkColor());
  wstring sub=c.source==L"Unknown"&&vietnamese?L"Không rõ ứng dụng":c.source;
  textAt(dc,{50,mid+3,lr.right-14,mid+18},sub,smallFont,muted());
  return TRUE;
 }
 if(d->CtlID!=LIST){
  int icon=0,badge=-1;bool stack=false,active=false,dropdown=false,chromeless=false,useMainBg=true;
  wstring label;COLORREF bg=baseColor(),fg=inkColor();
  int selIdx=selected();
  switch(d->CtlID){
  case COPY:icon=1;label=tr(L"Copy");stack=true;fg=muted();break;
  case PASTE:icon=2;label=local(L"Dán",L"Paste");stack=true;fg=muted();break;
  case UI_PREVIEW:icon=3;label=local(L"Xem trước",L"Preview");stack=true;active=previewVisible;fg=active?inkColor():muted();break;
  case FAV:icon=4;label=tr(L"Favorite");stack=true;active=(selIdx>=0&&(size_t)selIdx<history.size()&&history[selIdx].fav);fg=active?RGB(245,200,66):muted();break;
  case QUEUE_ADD:icon=5;label=tr(L"Queue");stack=true;fg=muted();break;
  case PIN:icon=6;active=(selIdx>=0&&(size_t)selIdx<history.size()&&history[selIdx].pin!=0);label=active?local(L"Bỏ ghim",L"Unpin"):local(L"Ghim",L"Pin");stack=true;fg=active?inkColor():muted();break;
  case FLOAT_NOTE:icon=7;label=vietnamese?L"Cửa sổ nổi":L"Floating window";stack=true;fg=muted();break;
  case UI_LAN:icon=17;label=L"QR";stack=true;fg=muted();break;
  case PAUSE:icon=paused?20:8;active=paused;fg=paused?RGB(255,159,10):muted();break;
  case NOTES_MENU:icon=13;fg=muted();break;
  case UI_MENU:icon=9;fg=muted();break;
  case UI_CLOSE:icon=10;chromeless=true;fg=muted();break;
  case UI_MINIMIZE:icon=11;chromeless=true;fg=muted();break;
  case UI_MORE:icon=12;chromeless=true;fg=muted();break;
  case UI_SEARCH_CLEAR:icon=10;chromeless=true;useMainBg=false;bg=panelColor();fg=muted();break;
  case SHORTCUT_SETTINGS:icon=12;fg=accent();break;
  case UI_TYPE:label=typeLabel(typeFilter);dropdown=true;useMainBg=false;bg=panelColor();break;
  case UI_SORT:label=sortLabel(sortFilter);dropdown=true;useMainBg=false;bg=panelColor();break;
  case UI_SOURCE:label=sourceFilter.empty()?tr(L"Any application"):sourceFilter;dropdown=true;useMainBg=false;bg=panelColor();break;
  case UI_DATE:label=dateLabel(dateFilter);dropdown=true;useMainBg=false;bg=panelColor();break;
  case UI_BATCH_PASTE:label=local(L"Dán đã chọn",L"Paste selected");active=true;fg=accent();break;
  case UI_BATCH_DESELECT:label=local(L"Bỏ chọn",L"Deselect");fg=inkColor();break;
  case UI_QUEUE_UP:label=tr(L"Move up");break;
  case UI_QUEUE_DOWN:label=tr(L"Move down");break;
  case UI_QUEUE_REMOVE:label=tr(L"Remove");break;
  case UI_QUEUE_NEXT:label=tr(L"Paste next");active=!serialQueue.empty();fg=active?accent():inkColor();break;
  case UI_QUEUE_CLEAR:label=tr(L"Clear queue");break;
  case UI_ALL:icon=18;label=vietnamese?L"Tất cả":L"All";badge=(int)history.size();active=!favorites&&!queueTab;fg=active?accent():inkColor();break;
  case UI_FAVORITES:icon=4;label=vietnamese?L"Yêu thích":L"Favorites";badge=(int)count_if(history.begin(),history.end(),[](const Clip& c){return c.fav;});active=favorites&&!queueTab;fg=active?accent():inkColor();break;
  case UI_QUEUE:icon=5;label=vietnamese?L"Hàng đợi":L"Queue";badge=(int)serialQueue.size();active=queueTab;fg=active?accent():inkColor();break;
  default:return FALSE;}
  buttonFace(d,label,icon,stack,active,bg,fg,selectedColor(),useMainBg,badge,dropdown,chromeless);
  return TRUE;
 }
 DoubleBuf db(d->hDC,r);HDC dc=db.dc();RECT lr{0,0,r.right-r.left,r.bottom-r.top};
 wallpaperSurface(dc,lr,listbox,r.left,r.top);
 if(d->itemID==(UINT)-1||d->itemID>=filtered.size())return TRUE;
 auto& c=history[filtered[d->itemID]];bool chosen=(d->itemState&ODS_SELECTED)!=0,hover=(int)d->itemID==hoverRow;
 RECT q=lr;InflateRect(&q,-2,-3);
 if(chosen)alphaRect(dc,q,accent(),hasWallpaper()?78:56,12);
 else alphaRect(dc,q,hover?blendColor(panelColor(),accent(),0.08):panelColor(),hover?(hasWallpaper()?196:210):(hasWallpaper()?168:174),12);
 int mid=lr.bottom/2;
 RECT thumb{11,mid-20,51,mid+20};
 alphaRect(dc,thumb,inkColor(),lightTheme()?12:16,10);
 bool hasImage=imagePart(c)!=nullptr,hasFile=any_of(c.parts.begin(),c.parts.end(),[](const Part& p){return p.name==L"files";});
 if(hasImage||hasFile){RECT inner=thumb;InflateRect(&inner,-3,-3);if(!drawThumb(dc,inner,c))glyph(dc,31,mid,hasImage?33:35,accent(),false,hasImage?0.92f:0.90f);}
 else glyph(dc,31,mid,34,accent(),false,0.90f);
 bool rich=any_of(c.parts.begin(),c.parts.end(),[](const Part& p){return p.name==L"HTML Format"||p.name==L"Rich Text Format";});
 wstring kind=hasImage?(vietnamese?L"HÌNH ẢNH":L"IMAGE"):hasFile?(vietnamese?L"TỆP":L"FILES"):rich?(vietnamese?L"VĂN BẢN ĐỊNH DẠNG":L"RICH TEXT"):(vietnamese?L"VĂN BẢN":L"TEXT");
 textAt(dc,{60,mid-24,lr.right-138,mid-10},kind,smallFont,muted());
 wstring age=relativeAge(c);
 if(!age.empty())textAt(dc,{lr.right-138,mid-24,lr.right-12,mid-10},age,smallFont,muted(),DT_RIGHT|DT_SINGLELINE|DT_VCENTER|DT_NOPREFIX);
 wstring t=displayLabelPreview(c,200);for(auto& ch:t)if(ch==L'\r'||ch==L'\n'||ch==L'\t')ch=L' ';
 textAt(dc,{60,mid-10,lr.right-68,mid+10},t,rowFont,inkColor());
 wstring meta=c.source==L"Unknown"&&vietnamese?L"Không rõ ứng dụng":c.source;
 if(!hasImage&&!hasFile){size_t chars=clipTextLen(c);if(chars>0)meta+=L" · "+to_wstring(chars)+(vietnamese?L" ký tự":L" chars");}
 textAt(dc,{60,mid+10,lr.right-68,mid+24},meta,smallFont,muted());
 int actY=mid+12;
 if(c.fav||hover)glyph(dc,lr.right-46,actY,4,c.fav?RGB(255,190,45):muted(),c.fav,0.72f);
 if(c.pin||hover)glyph(dc,lr.right-18,actY,6,c.pin?accent():muted(),c.pin!=0,0.72f);
 return TRUE;}
case WM_ERASEBKGND:return 1;
case WM_CTLCOLORLISTBOX:{HDC dc=(HDC)w;SetTextColor(dc,inkColor());SetBkColor(dc,baseColor());return (LRESULT)baseBrush;}
case WM_CTLCOLOREDIT:case WM_CTLCOLORSTATIC:case WM_CTLCOLORBTN:{HDC dc=(HDC)w;SetTextColor(dc,inkColor());bool footer=(HWND)l==status||(HWND)l==storageStatus;SetBkColor(dc,footer?baseColor():panelColor());return (LRESULT)(footer?baseBrush:panelBrush);}
case WM_SIZE:if(w!=SIZE_MINIMIZED&&listbox){int nw=LOWORD(l),nh=HIWORD(l);if(gBgCache.w!=nw||gBgCache.h!=nh)invalidateBgCache();layout(nw,nh);}return 0;
case WM_GETMINMAXINFO:((MINMAXINFO*)l)->ptMinTrackSize={460,550};return 0;
case WM_CLIPBOARDUPDATE:capturePending=true;KillTimer(h,5);SetTimer(h,5,180,nullptr);return 0;
case WM_APP+12:storageBytes=(ULONGLONG(DWORD(l))<<32)|DWORD(w);storageKnown=true;updateStorageFooter();if(window&&IsWindowVisible(window))InvalidateRect(window,nullptr,FALSE);return 0;
case WM_APP+20:{auto* result=(UpdateResult*)l;if(result){if(result->lab){if(result->success&&result->newer){wstring msg=local(L"Có bản Lab mới (",L"A new Lab build (")+result->buildLabel+local(L"). Cài ngay?",L") is available. Install now?");if(MessageBoxW(h,msg.c_str(),L"Open Clipboard Pro",MB_YESNO|MB_ICONINFORMATION)==IDYES)launchLabUpdater();}else if(!result->silent){wstring msg=result->success?(local(L"Bạn đang dùng bản Lab mới nhất (",L"You are using the latest Lab build (")+result->buildLabel+L")."):result->error;MessageBoxW(h,msg.c_str(),L"Open Clipboard Pro",MB_OK|(result->success?MB_ICONINFORMATION:MB_ICONWARNING));}}else{if(result->success&&result->newer){wstring msg=local(L"Có bản Stable mới v",L"A new Stable release v")+result->version+local(L". Cài ngay?",L" is available. Install now?");if(MessageBoxW(h,msg.c_str(),L"Open Clipboard Pro",MB_YESNO|MB_ICONINFORMATION)==IDYES)launchStableUpdater();}else if(!result->silent){if(result->success){wstring msg=local(L"Bản Stable mới nhất là v",L"Latest Stable release is v")+result->version+local(L". Cài / chuyển sang bản Stable này ngay?",L". Install / switch to this Stable release now?");if(MessageBoxW(h,msg.c_str(),L"Open Clipboard Pro",MB_YESNO|MB_ICONINFORMATION)==IDYES)launchStableUpdater();}else{MessageBoxW(h,result->error.c_str(),L"Open Clipboard Pro",MB_OK|MB_ICONWARNING);}}}delete result;}return 0;}
case WM_APP+25:{if(l){(*reinterpret_cast<std::function<void()>*>(l))();}return 0;}
case WM_APP+26:drainReadyThumbs();ocpphone::onThumbReady();return 0;
case WM_APP+27:ocpphone::onWakeRestartRequested();return 0;
case WM_APP+28:{auto* res=(HistoryLoadResult*)l;if(res){bool migrate=res->readable&&res->migratedFromLegacy;historyLoading=false;historyReadable=res->readable;if(res->readable){history.swap(res->clips);pinCounter=max(pinCounter,res->maxPin);}delete res;refresh();RedrawWindow(h,nullptr,nullptr,RDW_INVALIDATE|RDW_ALLCHILDREN);if(migrate)save();if(capturePending)capture();}return 0;}
case WM_POWERBROADCAST:if(w==PBT_APMRESUMEAUTOMATIC||w==PBT_APMRESUMESUSPEND){ocpphone::onPowerResume();}return TRUE;
case WM_MOUSEWHEEL:{HWND targetList=queueTab?inlineQueue:listbox;if(targetList&&IsWindowVisible(targetList)){SendMessageW(targetList,WM_MOUSEWHEEL,w,l);return 0;}return DefWindowProcW(h,m,w,l);}

case WM_TIMER:if(w==5){KillTimer(h,5);capture();}else if(w==4){if(automaticUpdates&&!IsWindowVisible(h))requestUpdateCheck(true);}else if(w==3){scheduleStorage();if(soundEnabled&&(soundPaste||soundSelectAll||soundCut)&&InterlockedCompareExchange(&hookRunning,1,1)==0)configurePasteHook();}else if(w==2)pasteKeys();else if(w==1){if(capturePending&&GetTickCount()-lastClipRetryTick>=400)capture();if(creativeDeferPending&&(GetTickCount()-creativeDeferTick>=1800||!isCreativeDelayedRenderApp(source())))capture(true);liveTick();updateStorageFooter();HWND f=GetForegroundWindow();if(externalWindow(f))previous=f;}return 0;
case WM_HOTKEY:if(w==1){if(IsWindowVisible(window)&&GetForegroundWindow()==window)ShowWindow(window,SW_HIDE);else show();}else if(w==4){sendSystemEditShortcut('C',CueCopy);}else if(w==5){sendSystemEditShortcut('V',CuePaste);}else if(w==6){sendSystemEditShortcut('X',CueCut);}else if(w==7){sendSystemEditShortcut('A',CueSelectAll);}else if(w==2){plain=!plain;writeVisualPrefs();CheckDlgButton(window,PLAIN,plain?BST_CHECKED:BST_UNCHECKED);}else if(w==3){HWND f=GetForegroundWindow();if(externalWindow(f))previous=f;pasteNext();}else{int i=-1;if(w>=10&&w<20)i=(int)w-10;else if(w>=20&&w<30){int n=(int)w-20;for(size_t j=0;j<history.size();j++)if(history[j].fav&&n--==0){i=(int)j;break;}}HWND f=GetForegroundWindow();if(externalWindow(f))previous=f;paste(i);}return 0;
case WM_COMMAND:{if(ocpDiscoverCommand(h,LOWORD(w)))return 0;int i=selected();switch(LOWORD(w)){case SEARCH:if(HIWORD(w)==EN_CHANGE){explicitlyDeselected=false;refresh();}break;case UI_SEARCH_CLEAR:SetWindowTextW(searchBox,L"");SetFocus(searchBox);break;case UI_BATCH_PASTE:copySelection(true);break;case UI_BATCH_DESELECT:deselectAllRows(listbox);break;case LIST:if(HIWORD(w)==LBN_DBLCLK){if(!singleClickPaste&&GetKeyState(VK_CONTROL)>=0&&GetKeyState(VK_SHIFT)>=0)copySelection(true);}else if(HIWORD(w)==LBN_SELCHANGE){explicitlyDeselected=selectedIndices().empty();details();}break;case QUEUE_VIEW:openQueue();break;case LAN_PAIR:openLAN();break;case BACKUP_EXPORT:backupDialog(true);break;case BACKUP_IMPORT:backupDialog(false);break;case UI_ALL:{if(!queueTab&&!favorites)break;bool wasQ=queueTab;SendMessageW(h,WM_SETREDRAW,FALSE,0);queueTab=false;favorites=false;refresh();if(wasQ){RECT rc{};GetClientRect(h,&rc);layout(rc.right,rc.bottom);}SendMessageW(h,WM_SETREDRAW,TRUE,0);RedrawWindow(h,nullptr,nullptr,RDW_INVALIDATE|RDW_UPDATENOW|RDW_ALLCHILDREN);break;}case UI_FAVORITES:{if(!queueTab&&favorites)break;bool wasQ=queueTab;SendMessageW(h,WM_SETREDRAW,FALSE,0);queueTab=false;favorites=true;refresh();if(wasQ){RECT rc{};GetClientRect(h,&rc);layout(rc.right,rc.bottom);}SendMessageW(h,WM_SETREDRAW,TRUE,0);RedrawWindow(h,nullptr,nullptr,RDW_INVALIDATE|RDW_UPDATENOW|RDW_ALLCHILDREN);break;}case UI_QUEUE:{if(queueTab)break;SendMessageW(h,WM_SETREDRAW,FALSE,0);queueTab=true;refresh();{RECT rc{};GetClientRect(h,&rc);layout(rc.right,rc.bottom);}SendMessageW(h,WM_SETREDRAW,TRUE,0);RedrawWindow(h,nullptr,nullptr,RDW_INVALIDATE|RDW_UPDATENOW|RDW_ALLCHILDREN);break;}case UI_PREVIEW:openNativePreview();break;case TRAY_TOGGLE:setTrayVisibility(!showTrayIcon);break;case TRAY_SETTINGS:traySettings();break;case UI_MENU:openSettings();break;case UI_MORE:footerMenu();break;case UI_LAN:ocpphone::open();break;case UI_TYPE:case UI_SORT:case UI_SOURCE:case UI_DATE:filterMenu(LOWORD(w));break;case UI_QUEUE_UP:case UI_QUEUE_DOWN:case UI_QUEUE_REMOVE:case UI_QUEUE_NEXT:case UI_QUEUE_CLEAR:{inlineQueueCommand(LOWORD(w));RECT rc{};GetClientRect(h,&rc);layout(rc.right,rc.bottom);break;}case UI_RENAME:renameSelected();break;case UI_CLOSE:ShowWindow(h,SW_HIDE);break;case UI_MINIMIZE:ShowWindow(h,SW_MINIMIZE);break;case NOTES_MENU:openNotesManager();break;case CUSTOM_COLOR:chooseAccent();break;case RESET_COLOR:customAccent=0xFFFFFFFF;writePrefs();applyPrefs();break;case WALLPAPER_CHOOSE:chooseWallpaper();break;case WALLPAPER_REMOVE:removeWallpaper();break;case SOUND_SETTINGS:openSounds();break;case SHORTCUT_SETTINGS:openShortcuts();break;case QUEUE_ADD:{auto ids=selectedIndices();if(queueTab||ids.empty())break;if(serialQueue.size()+ids.size()>200){SetWindowTextW(status,local(L"Hàng đợi đã đầy",L"Queue full"));break;}for(int index:ids)serialQueue.push_back(history[index]);refresh();break;}case QUEUE_NEXT:pasteNext();break;case QUEUE_CLEAR:serialQueue.clear();refresh();break;case PIN:togglePin(i);break;case EDIT_CONTENT:openEditor(i,false);break;case FLOAT_NOTE:openEditor(i,true);break;case COPY:if(copySelection(false))SetWindowTextW(status,tr(L"Copied"));else SetWindowTextW(status,vietnamese?L"Không sao chép được; thử lại":L"Copy failed; retry");break;case PASTE:copySelection(true);break;case PASTE_PLAIN:if(i>=0&&(size_t)i<history.size()){wstring t=clipText(history[i]);if(!t.empty()){Clip c;c.parts={textPart(t)};pastePayload(c,false);}}break;case COPY_TRIM:case COPY_UPPER:case COPY_LOWER:if(i>=0&&(size_t)i<history.size()){wstring t=clipText(history[i]);if(!t.empty()){if(LOWORD(w)==COPY_TRIM){size_t a=t.find_first_not_of(L" \t\r\n"),b=t.find_last_not_of(L" \t\r\n");t=(a==wstring::npos)?L"":t.substr(a,b-a+1);}else if(LOWORD(w)==COPY_UPPER){CharUpperBuffW(t.data(),(DWORD)t.size());}else{CharLowerBuffW(t.data(),(DWORD)t.size());}if(!t.empty()){Clip c;c.parts={textPart(t)};if(copyPayload(c,false))SetWindowTextW(status,tr(L"Copied"));}}}break;case FAV:toggleRowFavorite(i);break;case BULK_DELETE:openBulkDelete();break;case DEL:if(i>=0){history.erase(history.begin()+i);cleanupOrphanedFiles();save();flushPendingSave(true);scheduleStorage();refresh();}break;case FAVS:favorites=IsDlgButtonChecked(h,FAVS)==BST_CHECKED;refresh();break;case PAUSE:paused=!paused;ocp_live_pause(paused?1:0);sequence=GetClipboardSequenceNumber();refresh();InvalidateRect(GetDlgItem(h,PAUSE),nullptr,FALSE);break;case PLAIN:plain=!plain;writeVisualPrefs();break;case SINGLE_CLICK_PASTE:singleClickPaste=!singleClickPaste;writePrefs();break;case CLEAR:if(MessageBoxW(h,tr(L"Clear non-favorite clips?"),L"Open Clipboard Pro",MB_YESNO)==IDYES){history.erase(remove_if(history.begin(),history.end(),[](const Clip& c){return !c.fav&&!c.pin;}),history.end());clearThumbCache();cleanupOrphanedFiles();save();flushPendingSave(true);scheduleStorage();refresh();}break;case LANG_VI:case LANG_EN:case 710:case 711:case 712:case 713:case 714:case 715:uiLanguage=LOWORD(w)==LANG_VI?0:LOWORD(w)==LANG_EN?1:LOWORD(w)-708;vietnamese=uiLanguage==0;writePrefs();applyPrefs();break;case THEME_LIGHT:case THEME_DARK:case THEME_AMOLED:theme=LOWORD(w)-THEME_LIGHT;writePrefs();applyPrefs();break;case QUIT:DestroyWindow(h);break;}return 0;}
case WM_APP+9:if(w==CuePaste||w==CueSelectAll||w==CueCut)playCue((int)w);return 0;
case WM_APP+1:if(l==WM_LBUTTONUP||l==WM_LBUTTONDBLCLK)show();else if(l==WM_RBUTTONUP){POINT p;GetCursorPos(&p);HMENU menu=CreatePopupMenu();AppendMenuW(menu,MF_STRING,1,tr(L"Open clipboard"));AppendMenuW(menu,MF_STRING,UI_MENU,tr(L"Settings"));AppendMenuW(menu,MF_STRING,TRAY_TOGGLE,showTrayIcon?(local(L"Ẩn icon khay hệ thống",L"Hide tray icon")):(local(L"Hiện icon khay hệ thống",L"Show tray icon")));AppendMenuW(menu,MF_STRING,TRAY_SETTINGS,vietnamese?L"Cài đặt icon khay hệ thống…":L"Tray icon settings…");AppendMenuW(menu,MF_SEPARATOR,0,nullptr);{HMENU languages=CreatePopupMenu();const wchar_t* names[]={L"Tiếng Việt",L"English",L"简体中文",L"日本語",L"한국어",L"Русский",L"Español",L"Français"};for(int j=0;j<8;j++)AppendMenuW(languages,MF_STRING|(uiLanguage==j?MF_CHECKED:0),j==0?LANG_VI:j==1?LANG_EN:708+j,names[j]);AppendMenuW(menu,MF_POPUP,(UINT_PTR)languages,tr(L"Language"));}AppendMenuW(menu,MF_SEPARATOR,0,nullptr);AppendMenuW(menu,MF_STRING|(theme==0?MF_CHECKED:0),THEME_LIGHT,local(L"Sáng",L"Light"));AppendMenuW(menu,MF_STRING|(theme==1?MF_CHECKED:0),THEME_DARK,local(L"Tối",L"Dark"));AppendMenuW(menu,MF_STRING|(theme==2?MF_CHECKED:0),THEME_AMOLED,L"AMOLED");AppendMenuW(menu,MF_SEPARATOR,0,nullptr);AppendMenuW(menu,MF_STRING,SHORTCUT_SETTINGS,tr(L"Shortcuts"));AppendMenuW(menu,MF_STRING|(plain?MF_CHECKED:0),PLAIN,tr(L"Plain text"));AppendMenuW(menu,MF_STRING|(singleClickPaste?MF_CHECKED:0),SINGLE_CLICK_PASTE,local(L"Bấm một lần để dán trực tiếp",L"Single click to paste directly"));AppendMenuW(menu,MF_STRING,BULK_DELETE,local(L"Chọn nhiều mục để xóa…",L"Select multiple to delete…"));AppendMenuW(menu,MF_STRING,CLEAR,tr(L"Clear history"));AppendMenuW(menu,MF_STRING,NOTES_MENU,tr(L"Notes"));AppendMenuW(menu,MF_STRING,QUEUE_VIEW,tr(L"Queue"));AppendMenuW(menu,MF_STRING,QUEUE_NEXT,tr(L"Paste next"));AppendMenuW(menu,MF_STRING,QUEUE_CLEAR,tr(L"Clear queue"));AppendMenuW(menu,MF_SEPARATOR,0,nullptr);AppendMenuW(menu,MF_STRING,LAN_PAIR,local(L"Ghép đôi Wi-Fi / LAN",L"Pair Wi-Fi / LAN"));AppendMenuW(menu,MF_SEPARATOR,0,nullptr);AppendMenuW(menu,MF_STRING,BACKUP_EXPORT,tr(L"Export backup"));AppendMenuW(menu,MF_STRING,BACKUP_IMPORT,tr(L"Import backup"));ocpDiscoverMenu(menu);AppendMenuW(menu,MF_STRING,QUIT,tr(L"Quit"));SetForegroundWindow(h);UINT cmd=TrackPopupMenu(menu,TPM_RETURNCMD|TPM_RIGHTBUTTON,p.x,p.y,0,h,nullptr);DestroyMenu(menu);if(cmd==1)show();else if(cmd)SendMessageW(h,WM_COMMAND,cmd,0);}return 0;
case WM_SETTINGCHANGE:if(theme==3)applyPrefs();return 0;
case WM_CLOSE:ShowWindow(h,SW_HIDE);return 0;
case WM_DESTROY:ocpphone::stop();invalidateBgCache();clearThumbCache();delete wallpaper;wallpaper=nullptr;ocp_live_stop();ocp_lan_stop();stopPasteHook();PlaySoundW(nullptr,nullptr,0);closeNotesForQuit();suspendShortcuts();if(baseBrush)DeleteObject(baseBrush);if(panelBrush)DeleteObject(panelBrush);if(trayAdded)Shell_NotifyIconW(NIM_DELETE,&tray);RemoveClipboardFormatListener(h);save();flushPendingSave(true);PostQuitMessage(0);return 0;
default:return DefWindowProcW(h,m,w,l);}}
static int test(){if(!ocpphone::selfTest())return 31;wstring v;if(!parseLiveLimit(L"1024",v)||v!=L"1024"||!parseLiveLimit(L"0",v)||v!=L"0"||!parseLiveLimit(L"999999999999999999999999",v)||parseLiveLimit(L"-1",v))return 22;if(batchLimit!=size_t(sizeof(void*)==4?64:1024)*1024*1024)return 21;if(uiLanguage!=0||!vietnamese||!soundPaste||!soundSelectAll)return 17;int oldLanguage=uiLanguage;bool oldVi=vietnamese;for(int i=0;i<8;i++){uiLanguage=i;vietnamese=i==0;if(!*tr(L"Copy")||(i!=1&&wcscmp(tr(L"Copy"),L"Copy")==0))return 16;}uiLanguage=oldLanguage;vietnamese=oldVi;Clip aa,bb,mixed;aa.parts={textPart(L"one")};bb.parts={textPart(L"two")};if(!composeBatch({&aa,&bb},mixed)||mixed.parts.size()!=1||asText(mixed.parts[0].data)!=L"one\r\ntwo")return 14;{Clip large,batch;large.parts={textPart(wstring(180000,L'a'))};vector<const Clip*> many(53,&large);if(!composeBatch(many,batch)||batch.parts.empty()||batch.parts.front().data.size()<=16*1024*1024)return 19;Clip unreadable,unused;wstring reason;if(composeBatch({&aa,&unreadable},unused,&reason)||reason.find(L"2")==wstring::npos)return 20;}Clip img,rich;img.parts={{L"PNG",{137,80,78,71,13,10,26,10,0,0,0,13,73,72,68,82,0,0,0,1,0,0,0,1,8,6,0,0,0,0,0,0,0}}};if(!composeBatch({&aa,&img},rich)||rich.parts.size()!=3||rich.parts[1].name!=L"HTML Format"||rich.parts[2].name!=L"Rich Text Format")return 15;if(searchScore(L"dien thoai",L"Điện thoại")!=0||searchScore(L"clibpoard",L"clipboard")<0||searchScore(L"zzzzz",L"clipboard")>=0)return 13;if(ocp_lan_selftest()!=0||ocp_live_selftest()!=0)return 12;Bytes key(32,0),packet={79,67,80,49,0,0,0,0,0,0,0,0,0,0,0,0,150,167,41,61,35,96,75,110,100,78,173,211,90,243,242,24,182,107,31,91,253,244,158,143,1,177,68,33,137,67,192,71},p,b1,b2;vector<wstring> texts;if(!syncGcm(key,packet,p,false)||asText(p)!=L"Xin chào")return 8;packet.back()^=1;if(syncGcm(key,packet,p,false))return 9;if(!syncEncode({L"Xin chào",L"hello"},b1)||!syncGcm(key,b1,b2,true)||!syncGcm(key,b2,p,false)||!syncDecode(p,texts)||texts!=vector<wstring>{L"Xin chào",L"hello"})return 10;vector<Bytes> uniqueWaves;for(int t=0;t<soundThemeCount;t++)for(int e=0;e<5;e++){auto b=makeWave(t,e,35),z=makeWave(t,e,0);if(b.size()<=44||memcmp(b.data(),"RIFF",4)||any_of(z.begin()+44,z.end(),[](BYTE v){return v!=0;})||none_of(b.begin()+44,b.end(),[](BYTE v){return v!=0;}))return 11;if(find(uniqueWaves.begin(),uniqueWaves.end(),b)!=uniqueWaves.end())return 18;uniqueWaves.push_back(move(b));}Clip c;c.fav=true;c.pin=42;c.source=L"test";c.title=L"Title";c.captured=123456789123ULL;c.parts.push_back({L"text",{65,0,0,0}});Bytes b=encode({c}),cipher,d;vector<Clip> out;if(!crypt(b,cipher,true)||!crypt(cipher,d,false)||d!=b||!decode(d,out)||out.size()!=1||!out[0].fav||out[0].pin!=42||out[0].title!=c.title||out[0].captured!=c.captured||!equal(c,out[0]))return 2;Bytes legacy;put(legacy,0x3243504f);put(legacy,1);put(legacy,1);put(legacy,42);putText(legacy,L"test");put(legacy,1);putText(legacy,L"text");putBytes(legacy,c.parts[0].data);if(!decode(legacy,out)||out.size()!=1||out[0].pin!=42||!out[0].title.empty()||out[0].captured!=0||!equal(c,out[0]))return 23;d.pop_back();if(decode(d,out))return 3;Note n;n.id=7;n.color=4;n.visible=false;n.floating=false;n.title=L"note";n.content=c;vector<Note> nn;auto enc=encodeNotes({n});if(!decodeNotes(enc,nn)||nn.size()!=1||nn[0].id!=7||nn[0].color!=4||nn[0].visible||nn[0].floating||!equal(nn[0].content,c))return 4;enc.pop_back();if(decodeNotes(enc,nn))return 5;
 wchar_t dir[MAX_PATH]{},file[MAX_PATH]{};if(!GetTempPathW(MAX_PATH,dir)||!GetTempFileNameW(dir,L"ocp",0,file))return 6;
 vector<Clip> restored;bool backupOk=writeEncrypted(file,encode({c}))&&readEncryptedBackup(file,restored)&&restored.size()==1&&equal(restored[0],c)&&restored[0].fav&&restored[0].pin==42;
 DeleteFileW(file);return backupOk?0:7;}
int WINAPI wWinMain(HINSTANCE inst,HINSTANCE,LPWSTR args,int){struct ComInit{HRESULT hr;ComInit():hr(CoInitializeEx(nullptr,COINIT_APARTMENTTHREADED|COINIT_DISABLE_OLE1DDE)){}~ComInit(){if(hr==S_OK)CoUninitialize();}} comInit;using SetDpiContext=BOOL(WINAPI*)(HANDLE);auto setDpi=(SetDpiContext)GetProcAddress(GetModuleHandleW(L"user32.dll"),"SetProcessDpiAwarenessContext");if(setDpi)setDpi((HANDLE)(INT_PTR)-5);if(wcsstr(args,L"--self-test"))return test();struct GDIInit{ULONG_PTR token=0;GDIInit(){Gdiplus::GdiplusStartupInput in;Gdiplus::GdiplusStartup(&token,&in,nullptr);}~GDIInit(){if(token)Gdiplus::GdiplusShutdown(token);}} gdi;HANDLE mutex=CreateMutexW(nullptr,FALSE,L"Local\\OpenClipboardProWin32");if(!mutex)return 1;if(GetLastError()==ERROR_ALREADY_EXISTS){HWND old=FindWindowW(cls,nullptr);if(old)PostMessageW(old,WM_APP+1,0,WM_LBUTTONUP);CloseHandle(mutex);return 0;}INITCOMMONCONTROLSEX ic{sizeof(ic),ICC_STANDARD_CLASSES|ICC_BAR_CLASSES};InitCommonControlsEx(&ic);WNDCLASSW wc{};wc.lpfnWndProc=proc;wc.hInstance=inst;wc.lpszClassName=cls;wc.hCursor=LoadCursorW(nullptr,IDC_ARROW);wc.hIcon=loadAppIcon(false);wc.hbrBackground=nullptr;if(!RegisterClassW(&wc))return 1;HWND h=CreateWindowW(cls,buildTitle,WS_POPUP|WS_THICKFRAME|WS_SYSMENU|WS_MINIMIZEBOX|WS_CLIPCHILDREN,CW_USEDEFAULT,CW_USEDEFAULT,560,690,nullptr,nullptr,inst,nullptr);if(!h)return 1;applyWindowIcon(h);if(!wcsstr(args,L"--background"))show();{vector<uint32_t> ids;for(const auto& n:notes)if(n.visible)ids.push_back(n.id);for(auto id:ids)showNote(id,false);}MSG msg{};while(GetMessageW(&msg,nullptr,0,0)>0){if(settingsRecordingShortcut&&settingsWindow&&IsWindow(settingsWindow)&&(msg.message==WM_KEYDOWN||msg.message==WM_SYSKEYDOWN)&&(msg.hwnd==settingsWindow||IsChild(settingsWindow,msg.hwnd))){SendMessageW(settingsWindow,WM_APP+30,msg.wParam,msg.lParam);continue;}if(msg.message==WM_KEYDOWN&&msg.wParam==VK_OEM_COMMA&&GetForegroundWindow()==window&&(GetKeyState(VK_CONTROL)&0x8000)){openSettings();continue;}if(settingsWindow&&IsWindow(settingsWindow)&&(msg.hwnd==settingsWindow||IsChild(settingsWindow,msg.hwnd))&&IsDialogMessageW(settingsWindow,&msg))continue;if(msg.message==WM_KEYDOWN&&msg.wParam=='D'&&GetForegroundWindow()==window&&(GetKeyState(VK_CONTROL)&0x8000)&&!(GetKeyState(VK_MENU)&0x8000)&&!(GetKeyState(VK_SHIFT)&0x8000)){deselectAllRows(listbox);continue;}TranslateMessage(&msg);DispatchMessageW(&msg);}CloseHandle(mutex);return (int)msg.wParam;}
