// Native Windows counterpart of macOS SettingsView. Included after all core actions.
static void applyBorderless(HWND h){
 HMODULE dwm=LoadLibraryW(L"dwmapi.dll");if(!dwm)return;
 using Fn=HRESULT(WINAPI*)(HWND,DWORD,LPCVOID,DWORD);
 auto fn=reinterpret_cast<Fn>(GetProcAddress(dwm,"DwmSetWindowAttribute"));
 if(fn){DWORD disabled=1,border=0xFFFFFFFE,roundedCorner=2;fn(h,2,&disabled,sizeof(disabled));fn(h,34,&border,sizeof(border));fn(h,33,&roundedCorner,sizeof(roundedCorner));}
 FreeLibrary(dwm);
}
static const wchar_t* typeLabel(int i){static const wchar_t* a[]={L"All types",L"Text",L"Rich text",L"Image",L"Files",L"Other"};return tr(a[max(0,min(5,i))]);}
static const wchar_t* sortLabel(int i){return i==2?L"A–Z":tr(i==1?L"Oldest":L"Newest");}
static const wchar_t* dateLabel(int i){return tr(i==1?L"Today":i==2?L"Last 7 days":L"Any time");}
static int choice(HWND h,HWND anchor,const vector<wstring>& names,int checked=-1){
 HMENU menu=CreatePopupMenu();if(!menu)return -1;for(size_t i=0;i<names.size();i++)AppendMenuW(menu,MF_STRING|(i==(size_t)checked?MF_CHECKED:0),i+1,names[i].c_str());
 RECT r{};GetWindowRect(anchor,&r);UINT selected=TrackPopupMenu(menu,TPM_RETURNCMD|TPM_LEFTALIGN|TPM_TOPALIGN|TPM_RIGHTBUTTON,r.left,r.bottom,0,h,nullptr);DestroyMenu(menu);return selected?(int)selected-1:-1;
}
static void filterMenu(int id){
 vector<wstring> names;int old=0;vector<wstring> sources;
 if(id==UI_TYPE){for(int i=0;i<6;i++)names.push_back(typeLabel(i));old=typeFilter;}
 else if(id==UI_SORT){for(int i=0;i<3;i++)names.push_back(sortLabel(i));old=sortFilter;}
 else if(id==UI_DATE){for(int i=0;i<3;i++)names.push_back(dateLabel(i));old=dateFilter;}
 else{for(auto& c:history)if(!c.source.empty()&&find(sources.begin(),sources.end(),c.source)==sources.end())sources.push_back(c.source);sort(sources.begin(),sources.end());if(sources.size()>100)sources.resize(100);names={tr(L"Any application")};names.insert(names.end(),sources.begin(),sources.end());auto it=find(sources.begin(),sources.end(),sourceFilter);old=it==sources.end()?0:(int)(it-sources.begin())+1;}
 int n=choice(window,GetDlgItem(window,id),names,old);if(n<0)return;
 if(id==UI_TYPE)typeFilter=n;else if(id==UI_SORT)sortFilter=n;else if(id==UI_DATE)dateFilter=n;else sourceFilter=n?sources[n-1]:L"";
 explicitlyDeselected=false;refresh();for(int c:{UI_TYPE,UI_SORT,UI_SOURCE,UI_DATE})InvalidateRect(GetDlgItem(window,c),nullptr,FALSE);
}
static void inlineQueueCommand(int id){
 if(id==UI_QUEUE_NEXT){pasteNext();return;}
 if(id==UI_QUEUE_CLEAR){if(!serialQueue.empty()&&MessageBoxW(window,local(L"Xóa toàn bộ hàng đợi?",L"Clear the queue?"),L"Open Clipboard Pro",MB_YESNO|MB_ICONQUESTION)==IDYES){serialQueue.clear();refresh();}return;}
 int i=(int)SendMessageW(inlineQueue,LB_GETCURSEL,0,0);if(i<0||i>=(int)serialQueue.size())return;
 if(id==UI_QUEUE_UP&&i>0){swap(serialQueue[i],serialQueue[i-1]);--i;}else if(id==UI_QUEUE_DOWN&&i+1<(int)serialQueue.size()){swap(serialQueue[i],serialQueue[i+1]);++i;}else if(id==UI_QUEUE_REMOVE){serialQueue.erase(serialQueue.begin()+i);}else return;
 refresh();if(!serialQueue.empty())SendMessageW(inlineQueue,LB_SETCURSEL,min(i,(int)serialQueue.size()-1),0);
}
static HWND renameWindow=nullptr;static Clip renameTarget;
static LRESULT CALLBACK renameProc(HWND h,UINT m,WPARAM w,LPARAM l){
 switch(m){
 case WM_CREATE:{scControl(h,L"STATIC",local(L"Tên gợi nhớ (không thay đổi nội dung clipboard)",L"Display name (clipboard content is unchanged)"),0,0,14,12,365,24);auto e=scControl(h,L"EDIT",renameTarget.title.c_str(),ES_AUTOHSCROLL|WS_BORDER|WS_TABSTOP,1,14,41,360,28);SendMessageW(e,EM_SETLIMITTEXT,512,0);scControl(h,L"BUTTON",tr(L"Save"),BS_PUSHBUTTON,2,199,82,86,30);scControl(h,L"BUTTON",tr(L"Cancel"),BS_PUSHBUTTON,3,291,82,83,30);SetFocus(e);return 0;}
 case WM_COMMAND:if(LOWORD(w)==2){auto it=find_if(history.begin(),history.end(),[](const Clip& c){return equal(c,renameTarget);});if(it!=history.end()&&historyReadable){auto old=it->title;it->title=input(GetDlgItem(h,1));if(!save()){it->title=old;MessageBoxW(h,tr(L"Could not save history"),L"Open Clipboard Pro",MB_OK|MB_ICONWARNING);return 0;}refresh();}DestroyWindow(h);return 0;}if(LOWORD(w)==3){DestroyWindow(h);return 0;}break;
 case WM_CLOSE:DestroyWindow(h);return 0;case WM_DESTROY:renameWindow=nullptr;renameTarget=Clip{};return 0;
 }return DefWindowProcW(h,m,w,l);
}
static void renameSelected(){int i=selected();if(i<0)return;if(renameWindow){SetForegroundWindow(renameWindow);return;}renameTarget=history[i];WNDCLASSW c{};c.lpfnWndProc=renameProc;c.hInstance=GetModuleHandleW(nullptr);c.lpszClassName=L"OCPRename";c.hCursor=LoadCursorW(nullptr,IDC_ARROW);c.hbrBackground=GetSysColorBrush(COLOR_BTNFACE);RegisterClassW(&c);renameWindow=CreateWindowExW(WS_EX_TOOLWINDOW,c.lpszClassName,tr(L"Rename"),WS_OVERLAPPED|WS_CAPTION|WS_SYSMENU,CW_USEDEFAULT,CW_USEDEFAULT,405,166,window,nullptr,c.hInstance,nullptr);if(renameWindow){styleLegacyWindow(renameWindow);ShowWindow(renameWindow,SW_SHOW);}}

enum { S_NAV=2000,S_DONE=2010,S_LANG,S_LIMIT,S_PLAIN,S_CLICK,S_START,S_TOP,S_TRAY,
 S_MODE=2030,S_PALETTE=2040,S_ACCENT=2070,S_ACCENT_CUSTOM=2080,S_APP_CUSTOM,S_RESET,S_WALL,S_WALL_REMOVE,S_WALL_MINUS,S_WALL_PLUS,S_FONT_MINUS,S_FONT_PLUS,S_ROW_MINUS,S_ROW_PLUS,S_OP_MINUS,S_OP_PLUS,
 S_SOUND=2100,S_SOUND_THEME,S_VOL_MINUS,S_VOL_PLUS,S_CUE=2110,S_SAMPLE=2120,S_SYSTEM_SOUND=2130,
 S_SC_ACTION=2140,S_SC_KEY,S_SC_CTRL,S_SC_ALT,S_SC_SHIFT,S_SC_WIN,S_SC_ENABLE,S_SC_SAVE,S_SC_RECORD,S_SC_RESET,
 S_PRIV_PAUSE=2160,S_EXCLUDED,S_EXCLUDED_SAVE,S_CLEAR,S_BULK,
 S_LAN=2180,S_BACKUP_EXPORT,S_BACKUP_IMPORT,S_DATA_DIR,S_RELEASES,S_UPDATE_CHECK,S_AUTO_UPDATE,S_LICENSE,S_REPO,S_PHONE_INFO,S_SYNC_ALL,S_SYNC_CHOOSE,S_SYNC_NOW,S_SYNC_DISABLE };
static int settingsPage=0,settingsSC=0;
static Shortcut draftSC{};
static wstring settingsNotice;
static HFONT settingsHead=nullptr;
static HWND settingsTips=nullptr;
static const wchar_t* settingsTitle(int i){static const wchar_t* a[]={L"General",L"Appearance",L"Sounds",L"Shortcuts",L"Privacy",L"Data",L"Updates",L"About"};if(i==6)return local(L"Cập nhật",L"Updates");if(i==7)return local(L"Giới thiệu & ứng dụng",L"About & apps");return tr(a[max(0,min(7,i))]);}
static HWND settingChild(HWND h,const wchar_t* cls,const wstring& value,DWORD flags,int id,int x,int y,int w,int height){
 HWND c=CreateWindowW(cls,value.c_str(),WS_CHILD|WS_VISIBLE|flags,x,y,w,height,h,(HMENU)(INT_PTR)id,GetModuleHandleW(nullptr),nullptr);
 if(c)SendMessageW(c,WM_SETFONT,(WPARAM)uiFont,TRUE);return c;
}
static HWND sb(HWND h,int id,const wstring& label,int x,int y,int w,int height=34){HWND c=settingChild(h,L"BUTTON",label,BS_OWNERDRAW|WS_TABSTOP,id,x,y,w,height);modernizeButton(c);return c;}
static HWND sl(HWND h,const wstring& label,int x,int y,int w,int height=26,bool head=false){HWND c=settingChild(h,L"STATIC",label,SS_LEFT,0,x,y,w,height);if(head)SendMessageW(c,WM_SETFONT,(WPARAM)settingsHead,TRUE);return c;}
static const COLORREF accentOptions[]={0,RGB(101,153,229),RGB(96,180,174),RGB(126,185,129),RGB(222,163,103),RGB(209,135,171),RGB(150,155,165)};
static const wchar_t* accentLabels[]={L"Theme",L"Blue",L"Teal",L"Green",L"Orange",L"Pink",L"Gray"};
static const wchar_t* languages[]={L"Tiếng Việt",L"English",L"简体中文",L"日本語",L"한국어",L"Русский",L"Español",L"Français"};
static const wchar_t* cueLabel(int j){switch(j){case 0:return tr(L"Copy sound");case 1:return tr(L"Paste shortcut sound");case 2:return tr(L"Direct paste sound");case 3:return local(L"Âm chọn tất cả (Ctrl+A)",L"Select all sound (Ctrl+A)");default:return local(L"Âm cắt (Ctrl+X)",L"Cut sound (Ctrl+X)");}}
static bool* cueFlag(int j){static bool* flags[]={&soundCopy,&soundPaste,&soundDirect,&soundSelectAll,&soundCut};return flags[j];}
static const wchar_t* soundNames[]={L"Minimal",L"Mechanical",L"Digital",L"Water",L"Bell",L"Wood",L"Glass",L"Bubble",L"Retro 8-bit",L"Soft Piano",L"Marimba",L"Crystal",L"Space",L"Zen",L"Typewriter",L"Camera",L"Rubber Pop",L"Cyber",L"Soft Chime",L"Bamboo",L"Starship Console",L"Warp Jump",L"Hologram",L"Alien Signal",L"Neon Grid",L"Arcade Coin",L"Pixel Quest",L"Combo Bonus",L"Tiny Robot",L"Synth Bass",L"Mechanical Keyboard",L"Film Shutter",L"Clockwork",L"Magnetic Snap",L"Ceramic Tap",L"Paper Fold",L"Rain on Glass",L"Deep Ocean",L"Bamboo Forest",L"Firefly",L"Velvet Rhodes",L"Kalimba",L"Harp Glissando",L"Music Box",L"Temple Bowl",L"Steel Tongue Drum",L"Luxury Chime",L"Magic Spark",L"Cartoon Bounce",L"Jelly Pop"};
static bool startAtLogin(){HKEY k;if(RegOpenKeyExW(HKEY_CURRENT_USER,L"Software\\Microsoft\\Windows\\CurrentVersion\\Run",0,KEY_QUERY_VALUE,&k)!=ERROR_SUCCESS)return false;bool ok=RegQueryValueExW(k,L"OpenClipboardPro",nullptr,nullptr,nullptr,nullptr)==ERROR_SUCCESS;RegCloseKey(k);return ok;}
static bool setLogin(bool enable){HKEY k;if(RegCreateKeyExW(HKEY_CURRENT_USER,L"Software\\Microsoft\\Windows\\CurrentVersion\\Run",0,nullptr,0,KEY_SET_VALUE,nullptr,&k,nullptr)!=ERROR_SUCCESS)return false;LONG e;if(enable){wchar_t exe[32768]{};DWORD n=GetModuleFileNameW(nullptr,exe,32768);wstring value=L"\""+wstring(exe,n)+L"\" --background";e=n&&n<32768?RegSetValueExW(k,L"OpenClipboardPro",0,REG_SZ,(BYTE*)value.c_str(),(DWORD)((value.size()+1)*sizeof(wchar_t))):ERROR_INVALID_DATA;}else{e=RegDeleteValueW(k,L"OpenClipboardPro");if(e==ERROR_FILE_NOT_FOUND)e=ERROR_SUCCESS;}RegCloseKey(k);return e==ERROR_SUCCESS;}
static wstring toggled(const wchar_t* s,bool enabled){return wstring(enabled?L"✓  ":L"○  ")+s;}
static void settingTip(HWND c,const wchar_t* text){if(!settingsTips||!c)return;TOOLINFOW ti{};ti.cbSize=sizeof(ti);ti.uFlags=TTF_IDISHWND|TTF_SUBCLASS;ti.hwnd=GetParent(c);ti.uId=(UINT_PTR)c;ti.lpszText=(LPWSTR)text;SendMessageW(settingsTips,TTM_ADDTOOLW,0,(LPARAM)&ti);}

static std::wstring folderSyncPath;
static bool folderSyncAll=false,folderSyncBusy=false;
static ULONGLONG folderSyncLast=0;
static std::wstring folderSyncNotice;
static std::wstring syncWide(const std::string& s){
 int n=MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,s.data(),(int)s.size(),nullptr,0);if(n<=0)return {};
 std::wstring out(n,L'\0');MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,s.data(),(int)s.size(),out.data(),n);return out;
}
static std::string syncEscape(const std::string& s){
 const char* hex="0123456789abcdef";std::string out="\"";
 for(unsigned char c:s){if(c=='"'||c=='\\'){out+='\\';out+=(char)c;}else if(c<32){out+="\\u00";out+=hex[c>>4];out+=hex[c&15];}else out+=(char)c;}return out+"\"";
}
static bool syncValue(const std::string& object,const char* key,std::string& value){
 std::string wanted="\"";wanted+=key;wanted+="\"";size_t k=object.find(wanted);if(k==std::string::npos)return false;size_t colon=object.find(':',k+wanted.size());if(colon==std::string::npos)return false;size_t q=object.find('"',colon+1);if(q==std::string::npos)return false;value.clear();
 for(size_t i=q+1;i<object.size();i++){char c=object[i];if(c=='"'){return true;}if(c=='\\'){if(++i>=object.size())return false;c=object[i];if(c=='n')value+='\n';else if(c=='r')value+='\r';else if(c=='t')value+='\t';else if(c=='"'||c=='\\'||c=='/')value+=c;else if(c=='u'&&i+4<object.size()){unsigned n=0;for(int j=0;j<4;j++){char h=object[++i];int v=h>='0'&&h<='9'?h-'0':h>='a'&&h<='f'?h-'a'+10:h>='A'&&h<='F'?h-'A'+10:-1;if(v<0)return false;n=n*16+(unsigned)v;}if(n<0x80)value+=(char)n;else if(n<0x800){value+=(char)(0xc0|(n>>6));value+=(char)(0x80|(n&63));}else{value+=(char)(0xe0|(n>>12));value+=(char)(0x80|((n>>6)&63));value+=(char)(0x80|(n&63));}}else return false;}else value+=c;}
 return false;
}
static bool syncBase64Decode(const std::string& s,Bytes& out){
 static const int table[256]={
 -1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,
 -1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,
 62,-1,-1,-1,63,52,53,54,55,56,57,58,59,60,61,-1,-1,-1,-1,-1,-1,-1,0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38,39,40,41,42,43,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1
 };
 out.clear();int value=0,bits=-8;for(unsigned char c:s){if(c=='=')break;if(c>=256||table[c]<0)return false;value=(value<<6)|table[c];bits+=6;if(bits>=0){out.push_back((BYTE)((value>>bits)&255));bits-=8;}}return true;
}
static std::string syncMacDate(uint64_t stamp){
 const long double epoch=126227808000000000.0L;long double seconds=((long double)stamp-epoch)/10000000.0L;return to_string((double)seconds);
}
static std::string syncID(const Clip& c){
 Bytes b=encode({c});BYTE digest[32]{};if(b.empty()||!ocp_crypto_hash(b.data(),(int)b.size(),digest))return "00000000-0000-4000-8000-000000000000";
 digest[6]=(BYTE)((digest[6]&15)|64);digest[8]=(BYTE)((digest[8]&63)|128);const char* hex="0123456789abcdef";std::string out;
 for(int i=0;i<16;i++){if(i==4||i==6||i==8||i==10)out+='-';out+=hex[digest[i]>>4];out+=hex[digest[i]&15];}return out;
}
static bool syncText(const Clip& c,std::string& value){
 for(const auto& p:c.parts)if(p.name==L"text"){value=utf8(asText(p.data));return !value.empty();}return false;
}
static std::string syncClipJSON(const Clip& c){
 std::string text;if(!syncText(c,text))return {};
 std::string source=utf8(c.source),title=utf8(c.title),date=syncMacDate(c.captured?c.captured:nowStamp());
 std::string out="{\"id\":"+syncEscape(syncID(c))+",\"items\":[{\"formats\":{\"public.utf8-plain-text\":"+syncEscape(base64(Bytes(text.begin(),text.end())))+"}}],\"date\":"+date+",\"app\":"+syncEscape(source)+",\"bundle\":\"\",\"title\":"+syncEscape(title)+",\"favorite\":"+(c.fav?"true":"false")+",\"pinnedAt\":"+(c.pin?date:"null")+",\"updated\":"+date+"}";return out;
}
static bool syncParseClips(const std::string& json,std::vector<Clip>& out){
 out.clear();size_t begin=json.find("\"clips\"");if(begin==std::string::npos)return false;size_t p=json.find('[',begin);if(p==std::string::npos)return false;
 while(true){p=json.find('{',p+1);if(p==std::string::npos)break;int depth=0;bool quote=false,escape=false;size_t end=p;
  for(;end<json.size();end++){char c=json[end];if(escape){escape=false;continue;}if(quote&&c=='\\'){escape=true;continue;}if(c=='"'){quote=!quote;continue;}if(quote)continue;if(c=='{')depth++;else if(c=='}'&&--depth==0)break;}
  if(end>=json.size())return false;std::string object=json.substr(p,end-p+1);std::string encoded,source,title,date;
  Bytes data;if(!syncValue(object,"public.utf8-plain-text",encoded)||!syncBase64Decode(encoded,data)||data.empty()) {p=end;continue;}
  syncValue(object,"app",source);syncValue(object,"title",title);syncValue(object,"date",date);
  Clip c;c.source=syncWide(source);c.title=syncWide(title);c.fav=object.find("\"favorite\":true")!=std::string::npos;c.pin=object.find("\"pinnedAt\":null")==std::string::npos&&object.find("\"pinnedAt\"")!=std::string::npos?1:0;
  long double seconds=0;try{seconds=stold(date);}catch(...){seconds=0;}const long double epoch=126227808000000000.0L;long double stamp=epoch+seconds*10000000.0L;c.captured=stamp>0?(uint64_t)stamp:nowStamp();c.parts={textPart(syncWide(std::string(data.begin(),data.end())))};out.push_back(std::move(c));p=end;
 }
 return true;
}
static std::wstring folderSyncFile(){if(folderSyncPath.empty())return {};return folderSyncPath+L"\\"+(folderSyncAll?L"OpenClipboard-history-sync.json":L"OpenClipboard-favorites-sync.json");}
static bool writeSyncFile(const std::wstring& file,const std::string& text){
 std::wstring temp=file+L".tmp";HANDLE h=CreateFileW(temp.c_str(),GENERIC_WRITE,0,nullptr,CREATE_ALWAYS,FILE_ATTRIBUTE_NORMAL,nullptr);if(h==INVALID_HANDLE_VALUE)return false;DWORD done=0;BOOL ok=WriteFile(h,text.data(),(DWORD)text.size(),&done,nullptr)&&done==text.size()&&FlushFileBuffers(h);CloseHandle(h);if(!ok){DeleteFileW(temp.c_str());return false;}ok=MoveFileExW(temp.c_str(),file.c_str(),MOVEFILE_REPLACE_EXISTING|MOVEFILE_WRITE_THROUGH);if(!ok)DeleteFileW(temp.c_str());return ok;
}
static std::string folderSyncJSON(const std::vector<Clip>& values){
 std::string out="{\"clips\":[";bool first=true;for(const auto& c:values)if(folderSyncAll||c.fav){auto item=syncClipJSON(c);if(item.empty())continue;if(!first)out+=',';out+=item;first=false;}return out+"],\"deleted\":{}}";
}
static bool readSyncJSON(std::string& out){
 Bytes data;if(folderSyncFile().empty()||!syncRead(folderSyncFile(),16*1024*1024,data)||data.empty())return false;out.assign((const char*)data.data(),data.size());return true;
}
static void writeFolderSyncPrefs(){
 HKEY k;if(RegCreateKeyExW(HKEY_CURRENT_USER,L"Software\\OpenClipboardPro",0,nullptr,0,KEY_SET_VALUE,nullptr,&k,nullptr)!=ERROR_SUCCESS)return;DWORD all=folderSyncAll?1:0;RegSetValueExW(k,L"FolderSyncPath",0,REG_SZ,(const BYTE*)folderSyncPath.c_str(),(DWORD)((folderSyncPath.size()+1)*sizeof(wchar_t)));RegSetValueExW(k,L"FolderSyncAll",0,REG_DWORD,(const BYTE*)&all,4);RegCloseKey(k);
}
static void readFolderSyncPrefs(){
 HKEY k;if(RegOpenKeyExW(HKEY_CURRENT_USER,L"Software\\OpenClipboardPro",0,KEY_READ,&k)!=ERROR_SUCCESS)return;wchar_t value[32768]{};DWORD n=sizeof(value),type=0;if(RegQueryValueExW(k,L"FolderSyncPath",nullptr,&type,(BYTE*)value,&n)==ERROR_SUCCESS&&type==REG_SZ)folderSyncPath=value;DWORD all=0;n=4;if(RegQueryValueExW(k,L"FolderSyncAll",nullptr,&type,(BYTE*)&all,&n)==ERROR_SUCCESS&&type==REG_DWORD)folderSyncAll=all!=0;RegCloseKey(k);
}
static void syncFolderNow(bool force=false){
 if(folderSyncPath.empty()||folderSyncBusy||!historyReadable)return;folderSyncBusy=true;
 std::string remote;std::vector<Clip> incoming;if(readSyncJSON(remote))syncParseClips(remote,incoming);
 bool changed=false;for(auto& item:incoming){auto it=find_if(history.begin(),history.end(),[&](const Clip& old){return equal(old,item);});if(it==history.end()){if(folderSyncAll||item.fav){history.insert(history.begin(),std::move(item));changed=true;}}else if(item.fav&&!it->fav){it->fav=true;changed=true;}}
 if(changed){pruneHistory();if(!save()){folderSyncNotice=local(L"Không lưu được đồng bộ thư mục",L"Could not save folder sync");folderSyncBusy=false;return;}refresh();}
 auto json=folderSyncJSON(history);std::string current;if(!readSyncJSON(current)||force||current!=json){if(!writeSyncFile(folderSyncFile(),json))folderSyncNotice=local(L"Không ghi được tệp đồng bộ",L"Could not write sync file");else folderSyncNotice=local(L"Đã đồng bộ thư mục",L"Folder synced");}else folderSyncNotice=local(L"Đã đồng bộ",L"Already synced");folderSyncBusy=false;
}
static void folderSyncTick(bool force=false){
 if(force){syncFolderNow(true);return;}ULONGLONG now=GetTickCount64();if(!folderSyncPath.empty()&&now-folderSyncLast>=15000){folderSyncLast=now;syncFolderNow(false);}
}
static void chooseFolderSync(HWND h){
 BROWSEINFOW info{};info.hwndOwner=h;info.ulFlags=BIF_RETURNONLYFSDIRS|BIF_NEWDIALOGSTYLE;info.lpszTitle=local(L"Chọn thư mục đồng bộ tin cậy",L"Choose a trusted sync folder");PIDLIST_ABSOLUTE pidl=SHBrowseForFolderW(&info);if(!pidl)return;wchar_t selected[MAX_PATH]{};bool ok=SHGetPathFromIDListW(pidl,selected)!=FALSE;CoTaskMemFree(pidl);if(!ok)return;folderSyncPath=selected;writeFolderSyncPrefs();syncFolderNow(true);
}

static void buildSettings(HWND h){
 if(settingsTips){DestroyWindow(settingsTips);settingsTips=nullptr;}
 for(HWND c=GetWindow(h,GW_CHILD);c;){HWND next=GetWindow(c,GW_HWNDNEXT);DestroyWindow(c);c=next;}
 RECT r{};GetClientRect(h,&r);int width=r.right,height=r.bottom, x=224, w=max(360,width-x-20);settingsTips=CreateWindowExW(WS_EX_TOPMOST,TOOLTIPS_CLASSW,nullptr,WS_POPUP|TTS_ALWAYSTIP|TTS_NOPREFIX,CW_USEDEFAULT,CW_USEDEFAULT,CW_USEDEFAULT,CW_USEDEFAULT,h,nullptr,GetModuleHandleW(nullptr),nullptr);
 for(int i=0;i<8;i++)sb(h,S_NAV+i,settingsTitle(i),12,69+i*45,194,40);
 sb(h,S_DONE,tr(L"Done"),width-111,14,91,33);
 sl(h,settingsTitle(settingsPage),x,70,w,32,true);
 auto label=[&](const wstring& s,int y,int height=26){sl(h,s,x+13,y,w-26,height);};
 auto row=[&](int id,const wstring& s,int y){sb(h,id,s,x,y,w,34);};
 auto pair=[&](int id1,const wstring& a,int id2,const wstring& b,int y){sb(h,id1,a,x,y,w/2-4);sb(h,id2,b,x+w/2+4,y,w/2-4);};
 auto adjust=[&](int minus,int plus,const wstring& s,int y){sl(h,s,x+13,y+4,w-125);sb(h,minus,L"−",x+w-100,y,43,31);sb(h,plus,L"+",x+w-50,y,43,31);};
 if(settingsPage==0){
  label(tr(L"Language"),108);row(S_LANG,languages[uiLanguage],133);
  label(local(L"Giới hạn lịch sử (không tính ghim/yêu thích)",L"History limit (excluding pinned/favorites)"),175);row(S_LIMIT,historyLimit?to_wstring(historyLimit):local(L"Không giới hạn cấu hình · vẫn có giới hạn kỹ thuật",L"No configured limit · technical cap remains"),200);
  row(S_PLAIN,toggled(local(L"Dán văn bản không định dạng",L"Paste text without formatting"),plain),244);
  row(S_CLICK,toggled(local(L"Bấm một lần để dán trực tiếp",L"Single click to paste directly"),singleClickPaste),285);
  label(local(L"Bấm một lần để sao chép, bấm đúp để dán khi tùy chọn tắt.",L"Click once to copy, double-click to paste when disabled."),324,42);
  row(S_START,toggled(local(L"Khởi chạy cùng Windows",L"Launch at login"),startAtLogin()),369);
  row(S_TOP,toggled(local(L"Luôn nằm trên các cửa sổ",L"Keep window on top"),keepOnTop),410);
  row(S_TRAY,toggled(local(L"Hiện icon khay hệ thống",L"Show tray icon"),showTrayIcon),451);
  label(local(L"Ứng dụng vẫn chạy nền khi ẩn cửa sổ.",L"The app stays running when its window is hidden."),490,36);
 }else if(settingsPage==1){
  label(local(L"Chế độ hiển thị",L"Display mode"),106);int modes[]={0,1,3,2};for(int j=0;j<4;j++){int k=modes[j];sb(h,S_MODE+k,k==0?local(L"Sáng",L"Light"):k==1?local(L"Tối",L"Dark"):k==3?local(L"Hệ thống",L"System"):L"AMOLED",x+j*w/4,130,w/4-5,53);}
  label(local(L"Màu nhấn",L"Accent color"),191);for(int j=0;j<7;j++){auto sw=sb(h,S_ACCENT+j,accentLabels[j],x+j*39,217,34,30);settingTip(sw,accentLabels[j]);}sb(h,S_ACCENT_CUSTOM,L"+",x+7*39,217,34,30);
  label(local(L"Màu ứng dụng",L"Application color"),252);for(int j=0;j<16;j++){int cell=w/16;auto sw=sb(h,S_PALETTE+j+4,paletteNames[j+4],x+j*cell,277,cell-4,31);settingTip(sw,paletteNames[j+4]);}sb(h,S_APP_CUSTOM,local(L"Màu tùy chọn…",L"Custom color…"),x,316,w/2-5);sb(h,S_RESET,local(L"Đặt lại",L"Reset"),x+w/2+4,316,w/2-4);
  pair(S_WALL,local(L"Chọn hình nền…",L"Choose wallpaper…"),S_WALL_REMOVE,local(L"Xóa hình nền",L"Remove wallpaper"),358);
  adjust(S_WALL_MINUS,S_WALL_PLUS,local(L"Độ hiện hình nền: ",L"Wallpaper visibility: ")+to_wstring(wallpaperOpacity)+L"%",401);
  adjust(S_FONT_MINUS,S_FONT_PLUS,local(L"Cỡ chữ: ",L"Text size: ")+to_wstring(textSize),438);
  adjust(S_ROW_MINUS,S_ROW_PLUS,local(L"Chiều cao mục: ",L"Row height: ")+to_wstring(rowHeight),475);
  adjust(S_OP_MINUS,S_OP_PLUS,local(L"Độ trong suốt: ",L"Window opacity: ")+to_wstring(windowOpacity)+L"%",512);
 }else if(settingsPage==2){
  row(S_SOUND,toggled(tr(L"Enable sounds"),soundEnabled),108);
  label(tr(L"Sound theme"),145);row(S_SOUND_THEME,soundNames[soundTheme],170);adjust(S_VOL_MINUS,S_VOL_PLUS,wstring(tr(L"Sound volume"))+L": "+to_wstring(soundVolume)+L"%",211);
  for(int j=0;j<5;j++){sb(h,S_CUE+j,toggled(cueLabel(j),*cueFlag(j)),x,250+j*40,w-110);sb(h,S_SAMPLE+j,tr(L"Listen"),x+w-101,250+j*40,101);}
  label(local(L"Âm tự tổng hợp; nhận biết phím tắt không xác nhận dán thành công.",L"Offline sounds; shortcut cues do not confirm paste completion."),454,42);row(S_SYSTEM_SOUND,local(L"Mở cài đặt âm thanh Windows",L"Open Windows sound settings"),506);
 }else if(settingsPage==3){
  label(local(L"23 phím tắt có thể tùy chỉnh",L"23 configurable shortcuts"),108);if(shortcuts.empty())return;
  settingsSC=max(0,min((int)shortcuts.size()-1,settingsSC));row(S_SC_ACTION,scAction(shortcuts[settingsSC]),136);
  row(S_SC_KEY,keyName(draftSC.key),179);
  int ids[]={S_SC_CTRL,S_SC_ALT,S_SC_SHIFT,S_SC_WIN};const wchar_t* lab[]={L"Ctrl",L"Alt",L"Shift",L"Win"};UINT mods[]={MOD_CONTROL,MOD_ALT,MOD_SHIFT,MOD_WIN};for(int j=0;j<4;j++)sb(h,ids[j],toggled(lab[j],(draftSC.mods&mods[j])!=0),x+j*w/4,222,w/4-5);
  row(S_SC_ENABLE,toggled(local(L"Bật phím tắt",L"Enabled"),draftSC.enabled),266);pair(S_SC_SAVE,tr(L"Save"),S_SC_RECORD,local(L"Ghi phím từ bàn phím…",L"Record from keyboard…"),310);
  row(S_SC_RESET,local(L"Khôi phục mặc định tất cả",L"Restore all defaults"),354);label(local(L"Phím tắt trùng hoặc không được Windows cấp sẽ không thay thế cấu hình cũ.",L"Conflicting or unavailable shortcuts will not replace the existing configuration."),400,62);
 }else if(settingsPage==4){
  row(S_PRIV_PAUSE,toggled(local(L"Tạm dừng ghi nhận & LAN",L"Pause capture & LAN"),paused),108);
  label(local(L"Loại trừ ứng dụng",L"Excluded applications"),154);
  label(local(L"Nhập tên file EXE, ngăn cách bằng dấu chấm phẩy. Ví dụ: app.exe; other.exe",L"Enter executable names separated by semicolons, e.g. app.exe; other.exe"),184,46);
  HWND e=settingChild(h,L"EDIT",excludedApps,WS_BORDER|ES_AUTOHSCROLL|WS_TABSTOP,S_EXCLUDED,x,239,w,30);SendMessageW(e,EM_SETLIMITTEXT,2000,0);row(S_EXCLUDED_SAVE,tr(L"Save"),279);
  label(local(L"Nội dung được Windows đánh dấu riêng tư và trình quản lý mật khẩu phổ biến luôn bị loại trừ. Lịch sử và ghi chú được mã hóa DPAPI.",L"Clipboard privacy markers and common password managers are always excluded. History and notes use Windows DPAPI."),325,74);
  row(S_BULK,local(L"Chọn nhiều mục để xóa…",L"Select multiple to delete…"),408);row(S_CLEAR,local(L"Xóa lịch sử không ghim/yêu thích",L"Clear unpinned, non-favorite history"),450);
 }else if(settingsPage==5){
  label(local(L"Đồng bộ thiết bị",L"Device sync"),108);
  row(S_LAN,livePaired?local(L"Đã ghép đôi · Quản lý Wi-Fi / LAN",L"Paired · Manage Wi-Fi / LAN"):local(L"Ghép đôi Wi-Fi / LAN",L"Pair Wi-Fi / LAN"),136);
  label(local(L"Mã hóa LAN v3 · Ghép đôi và giới hạn tệp trong cửa sổ LAN.",L"LAN v3 encryption · Pairing and file limits in LAN settings."),180,45);
  label(local(L"Sao lưu và đồng bộ thư mục",L"Backup & optional folder sync"),238,26);pair(S_BACKUP_EXPORT,tr(L"Export backup"),S_BACKUP_IMPORT,tr(L"Import backup"),267);
  label(local(L"DPAPI chỉ khôi phục bằng cùng tài khoản Windows. Tệp đồng bộ JSON không mã hóa; chỉ chọn thư mục bạn tin cậy.",L"DPAPI restores only under the same Windows account. Sync JSON is not encrypted; choose a trusted folder."),309,48);
  row(S_DATA_DIR,local(L"Mở thư mục dữ liệu",L"Open data folder"),365);
  label(local(L"Thư mục đồng bộ",L"Sync folder"),410,24);
  label(folderSyncPath.empty()?local(L"Đã tắt đồng bộ",L"Sync disabled"):folderSyncPath,438,30);
  row(S_SYNC_ALL,toggled(local(L"Đồng bộ toàn bộ lịch sử (có thể chứa dữ liệu nhạy cảm)",L"Sync entire history (may contain sensitive data)"),folderSyncAll),478);
  pair(S_SYNC_CHOOSE,local(L"Chọn thư mục…",L"Choose folder…"),S_SYNC_NOW,local(L"Đồng bộ ngay",L"Sync now"),520);
  row(S_SYNC_DISABLE,local(L"Tắt đồng bộ",L"Disable sync"),562);
  row(S_PHONE_INFO,local(L"Quản lý clipboard qua QR · Nội bộ / HTTPS",L"Phone clipboard manager · Local / HTTPS QR"),604);
  label(local(L"Văn bản, ảnh PNG và tệp; Local HTTP hoặc Internet HTTPS. Văn bản định dạng chỉ xem.",L"Text, PNG images and files; Local HTTP or Internet HTTPS. Rich text is read-only."),646,42);
 }else if(settingsPage==6){
  label(L"Open Clipboard Pro v" OCP_VERSION,100);label(L"Build " OCP_BUILD,134);row(S_RELEASES,local(L"Mở trang Stable đã xác minh",L"Open verified Stable releases"),180);row(S_UPDATE_CHECK,local(L"Kiểm tra bản mới ngay",L"Check for updates now"),222);row(S_AUTO_UPDATE,toggled(local(L"Tự động kiểm tra khi ứng dụng đang chạy nền",L"Automatically check while the app is in the background"),automaticUpdates),264);
  label(local(L"Chỉ cài sau khi bạn xác nhận. Bản tải xuống dùng install/windows.ps1 và kiểm checksum trước khi thay thế.",L"Install only after confirmation. Downloads use install/windows.ps1 and verify the checksum before replacing the app."),310,84);
 }else{
  label(L"Open Clipboard Pro",108,26);label(L"Trisanghy · MIT · Swift · SwiftUI · AppKit · C++ / Win32",142);label(L"v" OCP_VERSION L" · build " OCP_BUILD,175);
  pair(S_REPO,L"GitHub",S_LICENSE,local(L"Giấy phép",L"License"),215);
  label(local(L"Ứng dụng trong hệ sinh thái",L"Ecosystem apps"),270,26);
  for(size_t j=0;j<sizeof(ocpDiscoverApps)/sizeof(ocpDiscoverApps[0]);j++)row(2300+(int)j,ocpDiscoverApps[j].name,303+(int)j*40);
 }
 if(!settingsNotice.empty())sl(h,settingsNotice,x+8,height-39,w-8,27);
 InvalidateRect(h,nullptr,TRUE);
}
static bool modifyColor(HWND h,bool app){static COLORREF custom[16]{};CHOOSECOLORW c{};c.lStructSize=sizeof(c);c.hwndOwner=h;c.rgbResult=app?appCustom:accent();c.lpCustColors=custom;c.Flags=CC_RGBINIT|CC_FULLOPEN;if(!ChooseColorW(&c))return false;if(app){appCustom=c.rgbResult;theme=20;}else customAccent=c.rgbResult;return true;}
static void settingsPersist(HWND h){writePrefs();writeVisualPrefs();applyPrefs();buildSettings(h);}
static LRESULT CALLBACK settingsProc(HWND h,UINT m,WPARAM w,LPARAM l){
 switch(m){
 case WM_CREATE:settingsWindow=h;applyBorderless(h);if(!settingsHead)settingsHead=CreateFontW(-19,0,0,0,FW_SEMIBOLD,FALSE,FALSE,FALSE,DEFAULT_CHARSET,OUT_DEFAULT_PRECIS,CLIP_DEFAULT_PRECIS,ANTIALIASED_QUALITY,DEFAULT_PITCH,L"Segoe UI");if(!shortcuts.empty())draftSC=shortcuts[0];buildSettings(h);return 0;
 case WM_NCCALCSIZE:return 0;case WM_NCPAINT:return 0;case WM_NCACTIVATE:return TRUE;
 case WM_NCHITTEST:{POINT p{(short)LOWORD(l),(short)HIWORD(l)};ScreenToClient(h,&p);if(p.y<58&&p.x<660)return HTCAPTION;return HTCLIENT;}
 case WM_ERASEBKGND:{RECT r{};GetClientRect(h,&r);solid((HDC)w,r,baseColor());return 1;}
 case WM_PAINT:{PAINTSTRUCT ps;HDC dc=BeginPaint(h,&ps);RECT r{};GetClientRect(h,&r);solid(dc,r,baseColor());solid(dc,{0,59,212,r.bottom-43},blendColor(baseColor(),panelColor(),.38));solid(dc,{212,60,213,r.bottom-42},panelColor());glyph(dc,28,31,9,accent());textAt(dc,{49,10,r.right-130,49},tr(L"Settings"),settingsHead,inkColor());solid(dc,{0,58,r.right,59},panelColor());solid(dc,{0,r.bottom-43,r.right,r.bottom-42},panelColor());textAt(dc,{16,r.bottom-39,216,r.bottom-8},L"Open Clipboard Pro · Windows",smallFont,muted());EndPaint(h,&ps);return 0;}
 case WM_CTLCOLORSTATIC:{SetTextColor((HDC)w,inkColor());SetBkColor((HDC)w,baseColor());return (LRESULT)baseBrush;}
 case WM_CTLCOLOREDIT:{SetTextColor((HDC)w,inkColor());SetBkColor((HDC)w,panelColor());return (LRESULT)panelBrush;}
 case WM_DRAWITEM:{auto d=(DRAWITEMSTRUCT*)l;int id=d->CtlID;RECT rect=d->rcItem;bool nav=id>=S_NAV&&id<S_NAV+8,active=nav&&id==S_NAV+settingsPage;COLORREF bg=nav?blendColor(baseColor(),panelColor(),.38):baseColor();COLORREF face=active?selectedColor():panelColor();COLORREF fg=active?accent():inkColor();
  if(id>=S_MODE&&id<S_MODE+4){int n=id-S_MODE;face=rgbhex(palettes[n].surface);fg=palettes[n].light?RGB(25,30,40):RGB(240,242,245);active=theme==n;}
  if(id>=S_PALETTE+4&&id<S_PALETTE+20){int n=id-S_PALETTE;solid(d->hDC,rect,bg);RECT sw=rect;InflateRect(&sw,-3,-4);rounded(d->hDC,sw,rgbhex(palettes[n].accent),25);if(theme==n)textAt(d->hDC,rect,L"✓",uiFont,RGB(25,25,30),DT_CENTER|DT_VCENTER|DT_SINGLELINE|DT_NOPREFIX);return TRUE;}
  if(id>=S_ACCENT&&id<S_ACCENT+7){int i=id-S_ACCENT;COLORREF color=i?accentOptions[i]:rgbhex(palettes[paletteIndex()].accent);solid(d->hDC,rect,bg);RECT q=rect;InflateRect(&q,-5,-3);rounded(d->hDC,q,color,24);if((i&&customAccent==color)||(!i&&customAccent==0xFFFFFFFF))textAt(d->hDC,rect,L"✓",uiFont,RGB(25,25,30),DT_CENTER|DT_VCENTER|DT_SINGLELINE|DT_NOPREFIX);return TRUE;}
  if(id==S_DONE){face=selectedColor();fg=accent();}
  solid(d->hDC,rect,bg);RECT q=rect;InflateRect(&q,-1,-1);if(!nav||active||hoveredButton==d->hwndItem)rounded(d->hDC,q,(hoveredButton==d->hwndItem||(d->itemState&ODS_SELECTED))?blendColor(face,accent(),.12):face,9);
  wstring t=input(d->hwndItem);if(active&&!nav)t=L"✓ "+t;
  if(nav){int glyphs[]={9,14,5,7,2,13,1,3};glyph(d->hDC,22,(rect.top+rect.bottom)/2,glyphs[id-S_NAV],fg);rect.left+=43;}else rect.left+=11;rect.right-=8;
  textAt(d->hDC,rect,t,uiFont,fg,DT_SINGLELINE|DT_VCENTER|DT_END_ELLIPSIS|DT_NOPREFIX);
  if(d->itemState&ODS_FOCUS){RECT a=d->rcItem;InflateRect(&a,-3,-3);DrawFocusRect(d->hDC,&a);}return TRUE;}
 case WM_COMMAND:{int id=LOWORD(w);if(id==S_DONE){DestroyWindow(h);return 0;}if(id>=S_NAV&&id<S_NAV+8){settingsPage=id-S_NAV;settingsNotice.clear();if(settingsPage==3&&!shortcuts.empty()){settingsSC=0;draftSC=shortcuts[0];}buildSettings(h);return 0;}
  if(id==S_LANG){vector<wstring> a(begin(languages),end(languages));int n=choice(h,GetDlgItem(h,id),a,uiLanguage);if(n>=0){uiLanguage=n;vietnamese=n==0;settingsPersist(h);}return 0;}
  if(id==S_LIMIT){vector<wstring> a={L"100",L"1,000",L"5,000",L"10,000",local(L"Không giới hạn",L"Unlimited")};int n=choice(h,GetDlgItem(h,id),a);int values[]={100,1000,5000,10000,0};if(n>=0){historyLimit=values[n];settingsPersist(h);}return 0;}
  if(id==S_PLAIN)plain=!plain;else if(id==S_CLICK)singleClickPaste=!singleClickPaste;else if(id==S_START){settingsNotice=setLogin(!startAtLogin())?local(L"Đã lưu",L"Saved"):local(L"Không cập nhật được khởi động",L"Could not update startup");}
  else if(id==S_TOP)keepOnTop=!keepOnTop;else if(id==S_TRAY)setTrayVisibility(!showTrayIcon);
  else if(id>=S_MODE&&id<S_MODE+4)theme=id-S_MODE;
  else if(id>=S_PALETTE+4&&id<S_PALETTE+20)theme=id-S_PALETTE;
  else if(id>=S_ACCENT&&id<S_ACCENT+7)customAccent=id==S_ACCENT?0xFFFFFFFF:accentOptions[id-S_ACCENT];
  else if(id==S_ACCENT_CUSTOM||id==S_APP_CUSTOM){if(!modifyColor(h,id==S_APP_CUSTOM))return 0;}
  else if(id==S_RESET){theme=3;customAccent=0xFFFFFFFF;}
  else if(id==S_WALL){chooseWallpaper();SetForegroundWindow(h);}else if(id==S_WALL_REMOVE)removeWallpaper();
  else if(id==S_WALL_MINUS||id==S_WALL_PLUS)wallpaperOpacity=max(0,min(65,wallpaperOpacity+(id==S_WALL_PLUS?5:-5)));
  else if(id==S_FONT_MINUS||id==S_FONT_PLUS)textSize=max(11,min(20,textSize+(id==S_FONT_PLUS?1:-1)));
  else if(id==S_ROW_MINUS||id==S_ROW_PLUS)rowHeight=max(52,min(110,rowHeight+(id==S_ROW_PLUS?2:-2)));
  else if(id==S_OP_MINUS||id==S_OP_PLUS)windowOpacity=max(60,min(100,windowOpacity+(id==S_OP_PLUS?5:-5)));
  else if(id==S_SOUND){soundEnabled=!soundEnabled;if(!soundEnabled)PlaySoundW(nullptr,nullptr,0);configurePasteHook();}
  else if(id==S_SOUND_THEME){vector<wstring> a(begin(soundNames),end(soundNames));int n=choice(h,GetDlgItem(h,id),a,soundTheme);if(n<0)return 0;soundTheme=n;}
  else if(id==S_VOL_PLUS||id==S_VOL_MINUS)soundVolume=max(0,min(100,soundVolume+(id==S_VOL_PLUS?5:-5)));
  else if(id>=S_CUE&&id<S_CUE+5){*cueFlag(id-S_CUE)=!*cueFlag(id-S_CUE);configurePasteHook();}
  else if(id>=S_SAMPLE&&id<S_SAMPLE+5){playCue(id-S_SAMPLE,true);return 0;}
  else if(id==S_SYSTEM_SOUND){ShellExecuteW(h,L"open",L"control.exe",L"mmsys.cpl,,2",nullptr,SW_SHOWNORMAL);return 0;}
  else if(id==S_SC_ACTION){vector<wstring> a;for(auto& sc:shortcuts)a.push_back(scAction(sc));int n=choice(h,GetDlgItem(h,id),a,settingsSC);if(n>=0){settingsSC=n;draftSC=shortcuts[n];buildSettings(h);}return 0;}
  else if(id==S_SC_KEY){auto keys=shortcutKeys();vector<wstring> a;for(auto k:keys)a.push_back(keyName(k));int n=choice(h,GetDlgItem(h,id),a);if(n>=0){draftSC.key=keys[n];buildSettings(h);}return 0;}
  else if(id>=S_SC_CTRL&&id<=S_SC_WIN){UINT mods[]={MOD_CONTROL,MOD_ALT,MOD_SHIFT,MOD_WIN};draftSC.mods^=mods[id-S_SC_CTRL];buildSettings(h);return 0;}
  else if(id==S_SC_ENABLE){draftSC.enabled=!draftSC.enabled;buildSettings(h);return 0;}
  else if(id==S_SC_SAVE){bool ok=applyShortcut(settingsSC,draftSC);settingsNotice=ok?local(L"Đã lưu",L"Saved"):local(L"Trùng hoặc không khả dụng; giữ phím cũ",L"Conflict or unavailable; old shortcut kept");draftSC=shortcuts[settingsSC];}
  else if(id==S_SC_RECORD){openShortcuts();return 0;}
  else if(id==S_SC_RESET){if(MessageBoxW(h,local(L"Khôi phục toàn bộ phím tắt?",L"Reset all shortcuts?"),L"Open Clipboard Pro",MB_YESNO|MB_ICONQUESTION)!=IDYES)return 0;auto old=shortcuts;shortcuts=defaultShortcuts();if(!registerShortcuts()){shortcuts=old;registerShortcuts();settingsNotice=local(L"Không thể cấp phím tắt",L"Shortcut unavailable");}else saveShortcuts();draftSC=shortcuts[settingsSC];}
  else if(id==S_PRIV_PAUSE){SendMessageW(window,WM_COMMAND,PAUSE,0);}
  else if(id==S_EXCLUDED_SAVE){excludedApps=input(GetDlgItem(h,S_EXCLUDED));settingsNotice=local(L"Đã lưu",L"Saved");}
  else if(id==S_CLEAR||id==S_BULK){SendMessageW(window,WM_COMMAND,id==S_CLEAR?CLEAR:BULK_DELETE,0);return 0;}
  else if(id==S_LAN){openLAN();return 0;}
  else if(id==S_PHONE_INFO){openPhoneManager();return 0;}
  else if(id==S_SYNC_ALL){folderSyncAll=!folderSyncAll;writeFolderSyncPrefs();buildSettings(h);return 0;}
  else if(id==S_SYNC_CHOOSE){chooseFolderSync(h);buildSettings(h);return 0;}
  else if(id==S_SYNC_NOW){syncFolderNow(true);settingsNotice=folderSyncNotice;buildSettings(h);return 0;}
  else if(id==S_SYNC_DISABLE){folderSyncPath.clear();writeFolderSyncPrefs();settingsNotice=local(L"Đã tắt đồng bộ",L"Folder sync disabled");buildSettings(h);return 0;}
  else if(id==S_BACKUP_EXPORT||id==S_BACKUP_IMPORT){backupDialog(id==S_BACKUP_EXPORT);return 0;}
  else if(id==S_DATA_DIR){auto dir=path.substr(0,path.find_last_of(L"\\"));ShellExecuteW(h,L"open",dir.c_str(),nullptr,nullptr,SW_SHOWNORMAL);return 0;}
  else if(id==S_UPDATE_CHECK){settingsNotice=local(L"Đang kiểm tra bản Stable…",L"Checking for Stable updates…");requestUpdateCheck(false);buildSettings(h);return 0;}
  else if(id==S_AUTO_UPDATE){automaticUpdates=!automaticUpdates;settingsPersist(h);return 0;}
  else if(id==S_RELEASES||id==S_REPO||id==S_LICENSE){ShellExecuteW(h,L"open",id==S_RELEASES?L"https://github.com/trisanghy/open-clipboard-pro/releases":id==S_REPO?L"https://github.com/trisanghy/open-clipboard-pro":L"https://github.com/trisanghy/open-clipboard-pro/blob/main/LICENSE",nullptr,nullptr,SW_SHOWNORMAL);return 0;}
  else if(id>=2300&&id<2300+(int)(sizeof(ocpDiscoverApps)/sizeof(ocpDiscoverApps[0]))){wstring url=wstring(L"https://github.com/trisanghy/")+ocpDiscoverApps[id-2300].repo;ShellExecuteW(h,L"open",url.c_str(),nullptr,nullptr,SW_SHOWNORMAL);return 0;}
  else return 0;settingsPersist(h);return 0;}
 case WM_CLOSE:DestroyWindow(h);return 0;
 case WM_DESTROY:if(settingsTips){DestroyWindow(settingsTips);settingsTips=nullptr;}settingsWindow=nullptr;settingsNotice.clear();return 0;
 }return DefWindowProcW(h,m,w,l);
}
static void openSettings(){
 if(settingsWindow&&IsWindow(settingsWindow)){ShowWindow(settingsWindow,SW_SHOW);SetForegroundWindow(settingsWindow);return;}
 WNDCLASSW wc{};wc.lpfnWndProc=settingsProc;wc.hInstance=GetModuleHandleW(nullptr);wc.lpszClassName=L"OCPSettings";wc.hCursor=LoadCursorW(nullptr,IDC_ARROW);RegisterClassW(&wc);
 RECT r{},work{};GetWindowRect(window,&r);SystemParametersInfoW(SPI_GETWORKAREA,0,&work,0);int width=790,height=760;int x=max((int)work.left,min((int)work.right-width,(int)(r.left+r.right-width)/2)),y=max((int)work.top,min((int)work.bottom-height,(int)(r.top+r.bottom-height)/2));
 settingsPage=0;settingsWindow=CreateWindowExW(WS_EX_TOOLWINDOW,wc.lpszClassName,tr(L"Settings"),WS_POPUP|WS_SYSMENU|WS_CLIPCHILDREN,x,y,width,height,window,nullptr,wc.hInstance,nullptr);if(settingsWindow){applyWindowChrome(settingsWindow);ShowWindow(settingsWindow,SW_SHOW);SetForegroundWindow(settingsWindow);}
}
static void footerMenu(){RECT r{};GetWindowRect(GetDlgItem(window,UI_MORE),&r);HMENU m=CreatePopupMenu();AppendMenuW(m,MF_STRING,UI_MENU,tr(L"Settings"));AppendMenuW(m,MF_STRING,UI_RENAME,local(L"Đổi tên gợi nhớ",L"Rename clipping"));AppendMenuW(m,MF_STRING,BULK_DELETE,local(L"Chọn nhiều mục để xóa…",L"Select multiple to delete…"));AppendMenuW(m,MF_STRING,CLEAR,local(L"Xóa lịch sử không ghim/yêu thích",L"Clear unpinned, non-favorite history"));AppendMenuW(m,MF_SEPARATOR,0,nullptr);AppendMenuW(m,MF_STRING,QUIT,tr(L"Quit"));UINT n=TrackPopupMenu(m,TPM_RETURNCMD|TPM_BOTTOMALIGN|TPM_RIGHTALIGN,r.right,r.top,0,window,nullptr);DestroyMenu(m);if(n)SendMessageW(window,WM_COMMAND,n,0);}
// Dedicated preview and notes list, sharing the same Windows palette rather than tray menus.
static HWND nativePreview=nullptr,notesManager=nullptr;
static Clip previewSnapshot;
static HWND themedChild(HWND h,const wchar_t* cls,const wstring& t,DWORD style,int id,int x,int y,int w,int ht){return settingChild(h,cls,t,style,id,x,y,w,ht);}
static LRESULT themedWindowColors(HWND h,UINT m,WPARAM w,LPARAM l){
 if(m==WM_CTLCOLORSTATIC||m==WM_CTLCOLOREDIT||m==WM_CTLCOLORLISTBOX){SetTextColor((HDC)w,inkColor());SetBkColor((HDC)w,m==WM_CTLCOLORLISTBOX||m==WM_CTLCOLOREDIT?panelColor():baseColor());return (LRESULT)(m==WM_CTLCOLORLISTBOX||m==WM_CTLCOLOREDIT?panelBrush:baseBrush);}return DefWindowProcW(h,m,w,l);
}
static void utilityHeader(HWND h,HDC dc,RECT r,const wchar_t* title,int icon){solid(dc,r,baseColor());glyph(dc,25,26,icon,accent());textAt(dc,{45,6,r.right-83,46},title,titleFont,inkColor());solid(dc,{12,49,r.right-12,50},panelColor());}
static vector<wstring> previewFiles(const Clip& c){
 vector<wstring> out;wstring text=clipText(c),part;
 for(size_t i=0;i<=text.size();i++){wchar_t ch=i<text.size()?text[i]:L'\n';if(ch==L'\r')continue;if(ch==L'\n'){if(!part.empty()){out.push_back(part);part.clear();}}else part+=ch;}
 return out;
}
static void previewFileAction(HWND h,bool reveal){
 HWND list=GetDlgItem(h,6);int row=(int)SendMessageW(list,LB_GETCURSEL,0,0);auto files=previewFiles(previewSnapshot);if(row<0||(size_t)row>=files.size())return;
 const auto& file=files[row];
 if(reveal){wstring args=L"/select,\""+file+L"\"";ShellExecuteW(h,L"open",L"explorer.exe",args.c_str(),nullptr,SW_SHOWNORMAL);}
 else ShellExecuteW(h,L"open",file.c_str(),nullptr,nullptr,SW_SHOWNORMAL);
}
static LRESULT CALLBACK nativePreviewProc(HWND h,UINT m,WPARAM w,LPARAM l){
 switch(m){
 case WM_CREATE:{
  applyBorderless(h);sb(h,1,tr(L"Close"),0,0,70,30);
  if(kindOf(previewSnapshot)==4){
   HWND list=themedChild(h,L"LISTBOX",L"",LBS_NOTIFY|LBS_NOINTEGRALHEIGHT|WS_VSCROLL|WS_TABSTOP,6,14,64,400,300);
   for(const auto& file:previewFiles(previewSnapshot))SendMessageW(list,LB_ADDSTRING,0,(LPARAM)file.c_str());
   sb(h,3,local(L"Mở",L"Open"),14,0,80,30);sb(h,4,local(L"Hiện trong thư mục",L"Reveal"),100,0,120,30);
  }else if(!imagePart(previewSnapshot)){
   auto body=label(previewSnapshot);if(body.size()>100000)body.resize(100000);
   themedChild(h,L"EDIT",body,ES_MULTILINE|ES_READONLY|ES_AUTOVSCROLL|WS_VSCROLL|WS_TABSTOP,2,14,64,400,300);
  }
  return 0;
 }
 case WM_NCCALCSIZE:case WM_NCPAINT:return 0;case WM_NCACTIVATE:return TRUE;
 case WM_NCHITTEST:return borderHit(h,l,50);
 case WM_SIZE:{
  int a=LOWORD(l),b=HIWORD(l);MoveWindow(GetDlgItem(h,1),a-82,10,70,30,TRUE);
  if(auto e=GetDlgItem(h,2))MoveWindow(e,14,64,a-28,max(60,b-106),TRUE);
  if(auto list=GetDlgItem(h,6))MoveWindow(list,14,64,a-28,max(60,b-106),TRUE);
  if(auto open=GetDlgItem(h,3))MoveWindow(open,14,b-40,80,30,TRUE);
  if(auto reveal=GetDlgItem(h,4))MoveWindow(reveal,100,b-40,120,30,TRUE);
  InvalidateRect(h,nullptr,FALSE);return 0;
 }
 case WM_ERASEBKGND:return 1;
 case WM_PAINT:{PAINTSTRUCT ps;auto dc=BeginPaint(h,&ps);RECT r{};GetClientRect(h,&r);utilityHeader(h,dc,r,tr(L"Preview"),3);if(auto p=imagePart(previewSnapshot)){RECT frame{14,63,r.right-14,r.bottom-42};rounded(dc,frame,panelColor(),12);InflateRect(&frame,-8,-8);drawImage(dc,frame,*p);}textAt(dc,{14,r.bottom-36,r.right-14,r.bottom-9},previewSnapshot.source+L"  "+clipTime(previewSnapshot),smallFont,muted());EndPaint(h,&ps);return 0;}
 case WM_DRAWITEM:{auto d=(DRAWITEMSTRUCT*)l;wstring labelText;switch(d->CtlID){case 1:labelText=tr(L"Close");break;case 3:labelText=local(L"Mở",L"Open");break;case 4:labelText=local(L"Hiện trong thư mục",L"Reveal");break;default:return FALSE;}buttonFace(d,labelText,0,false,true,baseColor(),accent(),selectedColor());return TRUE;}
 case WM_COMMAND:if(LOWORD(w)==1){DestroyWindow(h);return 0;}if(LOWORD(w)==3){previewFileAction(h,false);return 0;}if(LOWORD(w)==4){previewFileAction(h,true);return 0;}if(LOWORD(w)==6&&HIWORD(w)==LBN_DBLCLK){previewFileAction(h,false);return 0;}break;
 case WM_GETMINMAXINFO:((MINMAXINFO*)l)->ptMinTrackSize={360,280};return 0;
 case WM_CLOSE:DestroyWindow(h);return 0;case WM_DESTROY:nativePreview=nullptr;previewSnapshot=Clip{};return 0;
 }return themedWindowColors(h,m,w,l);
}
static void openNativePreview(){int i=selected();if(i<0||queueTab)return;if(nativePreview)DestroyWindow(nativePreview);previewSnapshot=history[i];WNDCLASSW c{};c.lpfnWndProc=nativePreviewProc;c.hInstance=GetModuleHandleW(nullptr);c.lpszClassName=L"OCPNativePreview";c.hCursor=LoadCursorW(nullptr,IDC_ARROW);RegisterClassW(&c);nativePreview=CreateWindowExW(WS_EX_TOOLWINDOW,c.lpszClassName,tr(L"Preview"),WS_POPUP|WS_THICKFRAME|WS_SYSMENU|WS_CLIPCHILDREN,CW_USEDEFAULT,CW_USEDEFAULT,530,460,window,nullptr,c.hInstance,nullptr);if(nativePreview){applyWindowChrome(nativePreview);ShowWindow(nativePreview,SW_SHOW);}}
static void refreshNotesManager(HWND h){HWND list=GetDlgItem(h,1);SendMessageW(list,LB_RESETCONTENT,0,0);for(auto& n:notes){wstring t=n.title.empty()?clipText(n.content):n.title;if(t.empty())t=tr(L"New note");for(auto& c:t)if(c==L'\r'||c==L'\n'||c==L'\t')c=L' ';if(t.size()>180)t.resize(180);t=(n.visible?L"●  ":L"○  ")+t;auto row=SendMessageW(list,LB_ADDSTRING,0,(LPARAM)t.c_str());if(row!=LB_ERR&&row!=LB_ERRSPACE)SendMessageW(list,LB_SETITEMDATA,row,n.id);}if(!notes.empty())SendMessageW(list,LB_SETCURSEL,0,0);}
static LRESULT CALLBACK notesManagerProc(HWND h,UINT m,WPARAM w,LPARAM l){
 switch(m){
 case WM_CREATE:applyBorderless(h);themedChild(h,L"LISTBOX",L"",LBS_NOTIFY|LBS_NOINTEGRALHEIGHT|WS_VSCROLL|WS_TABSTOP,1,13,58,400,250);sb(h,2,tr(L"New note"),13,315,100);sb(h,3,local(L"Mở ghi chú",L"Open note"),117,315,105);sb(h,4,tr(L"Delete"),226,315,80);sb(h,5,tr(L"Close"),310,315,80);refreshNotesManager(h);SetTimer(h,1,1200,nullptr);return 0;
 case WM_NCCALCSIZE:case WM_NCPAINT:return 0;case WM_NCACTIVATE:return TRUE;
 case WM_NCHITTEST:return borderHit(h,l,50);
 case WM_SIZE:{int a=LOWORD(l),b=HIWORD(l);MoveWindow(GetDlgItem(h,1),13,58,a-26,max(60,b-111),TRUE);for(int i=0;i<4;i++)MoveWindow(GetDlgItem(h,i+2),13+i*(a-26)/4,b-44,(a-26)/4-4,31,TRUE);return 0;}
 case WM_GETMINMAXINFO:((MINMAXINFO*)l)->ptMinTrackSize={390,275};return 0;
 case WM_ERASEBKGND:return 1;case WM_PAINT:{PAINTSTRUCT ps;HDC dc=BeginPaint(h,&ps);RECT r{};GetClientRect(h,&r);utilityHeader(h,dc,r,tr(L"Notes"),13);EndPaint(h,&ps);return 0;}
 case WM_DRAWITEM:{auto d=(DRAWITEMSTRUCT*)l;buttonFace(d,input(d->hwndItem),0,false,d->CtlID==2,baseColor(),d->CtlID==2?accent():inkColor(),selectedColor());return TRUE;}
 case WM_TIMER:if(GetForegroundWindow()==h&&SendDlgItemMessageW(h,1,LB_GETCOUNT,0,0)!=(LRESULT)notes.size())refreshNotesManager(h);return 0;
 case WM_COMMAND:{int id=LOWORD(w);if(id==5){DestroyWindow(h);return 0;}if(id==2){createNote(nullptr);refreshNotesManager(h);return 0;}if(id==3||id==4||(id==1&&HIWORD(w)==LBN_DBLCLK)){auto row=SendDlgItemMessageW(h,1,LB_GETCURSEL,0,0);if(row<0)return 0;uint32_t noteId=(uint32_t)SendDlgItemMessageW(h,1,LB_GETITEMDATA,row,0);auto n=noteById(noteId);if(!n)return 0;if(id==4){if(!notesReadable||MessageBoxW(h,tr(L"Delete this note?"),L"Open Clipboard Pro",MB_YESNO|MB_ICONQUESTION)!=IDYES)return 0;auto found=noteWindows.find(noteId);if(found!=noteWindows.end())SendMessageW(found->second,WM_CLOSE,0,0);auto it=find_if(notes.begin(),notes.end(),[&](const Note& item){return item.id==noteId;});if(it!=notes.end()){Note backup=*it;auto index=it-notes.begin();notes.erase(it);if(!saveNotes())notes.insert(notes.begin()+index,move(backup));}refreshNotesManager(h);}else showNote(noteId);return 0;}break;}
 case WM_CLOSE:DestroyWindow(h);return 0;case WM_DESTROY:KillTimer(h,1);notesManager=nullptr;return 0;
 }return themedWindowColors(h,m,w,l);
}
static void openNotesManager(){if(notesManager){refreshNotesManager(notesManager);SetForegroundWindow(notesManager);return;}WNDCLASSW c{};c.lpfnWndProc=notesManagerProc;c.hInstance=GetModuleHandleW(nullptr);c.lpszClassName=L"OCPNotesManager";c.hCursor=LoadCursorW(nullptr,IDC_ARROW);RegisterClassW(&c);notesManager=CreateWindowExW(WS_EX_TOOLWINDOW,c.lpszClassName,tr(L"Notes"),WS_POPUP|WS_THICKFRAME|WS_SYSMENU|WS_CLIPCHILDREN,CW_USEDEFAULT,CW_USEDEFAULT,490,420,window,nullptr,c.hInstance,nullptr);if(notesManager){applyWindowChrome(notesManager);ShowWindow(notesManager,SW_SHOW);}}
