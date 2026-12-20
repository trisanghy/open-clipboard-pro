// Included after settings.inc. A scoped, opt-in, local-only text manager.
// Network workers own sockets and snapshots; they never touch HWNDs or history.
#include "qr_matrix.h"
#include <memory>
#include <new>
#include <mutex>
#include <atomic>
namespace ocpphone {
constexpr size_t maxText=65536,maxTotal=32*1024*1024,maxItems=500,maxUpload=64*1024*1024,maxRequestBody=8*1024*1024;
struct Asset { std::string name,mime; Bytes data; std::wstring filePath; };
struct Item {
 uint64_t captured=0; std::string original,value,summary,kind,source;
 bool editable=true,added=false,removed=false; std::vector<Asset> assets;
};
struct Session {
 std::mutex mutex,tunnelMutex; std::vector<Item> items; std::atomic<bool> stop{false},connected{false};
 bool applying=false,internet=false,uploadActive=false; std::string token,health,host,publicHost,url,notice,uploadID,uploadName,uploadMime; uint64_t uploadSize=0,uploadReceived=0; std::wstring uploadPath; ULONGLONG expires=0; SOCKET listener=INVALID_SOCKET; HANDLE tunnel=nullptr;
 bool active() const {return !stop.load()&&GetTickCount64()<expires;}
};
static std::shared_ptr<Session> session;
static HWND dialog=nullptr;
static std::vector<Item> candidates;
static std::vector<std::string> addresses;
static ocpqr::Matrix matrix{};
enum { MODE=2799,LIST=2800,IP,MINUTES,CONSENT,START,STOP,APPLY,CLOSE,PAIR,STATUS,ALL,NONE };
static bool privateIP(const sockaddr_in& a){uint32_t n=ntohl(a.sin_addr.s_addr);return (n>>24)==10||(n>>20)==0xac1||(n>>16)==0xc0a8||(n>>16)==0xa9fe;}
static std::vector<std::string> localAddresses(){
 std::vector<std::string> out;WSADATA data{};if(WSAStartup(MAKEWORD(2,2),&data)!=0)return out;
 char name[256]{};addrinfo hints{},*result=nullptr;hints.ai_family=AF_INET;hints.ai_socktype=SOCK_STREAM;
 if(gethostname(name,sizeof(name))==0&&getaddrinfo(name,nullptr,&hints,&result)==0){for(auto p=result;p;p=p->ai_next){auto a=(sockaddr_in*)p->ai_addr;if(!privateIP(*a))continue;char ip[INET_ADDRSTRLEN]{};if(InetNtopA(AF_INET,&a->sin_addr,ip,sizeof(ip))&&find(out.begin(),out.end(),ip)==out.end())out.push_back(ip);}freeaddrinfo(result);}
 WSACleanup();return out;
}
static std::string jsonString(const std::string& s){std::string out="\"";const char* hex="0123456789abcdef";for(unsigned char c:s){if(c=='"'||c=='\\'){out+='\\';out+=(char)c;}else if(c<32){out+="\\u00";out+=hex[c>>4];out+=hex[c&15];}else out+=(char)c;}return out+'"';}
static bool validText(const std::string& s){return !s.empty()&&s.size()<=maxText&&s.find('\0')==std::string::npos&&MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,s.data(),(int)s.size(),nullptr,0)>0;}
static std::wstring fromUtf8(const std::string& s){int n=MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,s.data(),(int)s.size(),nullptr,0);if(n<=0)return {};std::wstring out(n,L'\0');MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,s.data(),(int)s.size(),out.data(),n);return out;}
static bool changed(const Item& x){return x.added?!x.removed:x.removed||x.original!=x.value;}
static size_t pending(const Session& s){return count_if(s.items.begin(),s.items.end(),changed);}
static size_t total(const Session& s){size_t n=0;for(auto& x:s.items)n+=x.original.size()+x.value.size();return n;}
static std::string itemsJSON(const Session& s){
 std::string out="[";
 for(size_t i=0;i<s.items.size();i++){const auto& x=s.items[i];if(x.removed)continue;
  if(out.size()>1)out+=',';
  out+="{\"id\":"+to_string(i)+",\"text\":"+jsonString(x.value)+",\"summary\":"+jsonString(x.summary.empty()?x.value:x.summary)+",\"kind\":"+jsonString(x.kind.empty()?"Text":x.kind)+",\"source\":"+jsonString(x.source)+",\"editable\":"+(x.editable?"true":"false")+",\"assets\":[";
  for(size_t j=0;j<x.assets.size();j++){if(j)out+=',';const auto& a=x.assets[j];out+="{\"name\":"+jsonString(a.name)+",\"mime\":"+jsonString(a.mime)+",\"url\":\"/asset/"+to_string(i)+"/"+to_string(j)+"\"}";}
  out+="]}";
 }
 return out+"]";
}
static std::string kindName(const Clip& c){
 for(const auto& p:c.parts)if(p.name==L"PNG"||p.name==L"dib"||p.name==L"dibv5")return "Image";
 for(const auto& p:c.parts)if(p.name==L"files")return "Files";
 for(const auto& p:c.parts)if(p.name==L"HTML Format"||p.name==L"Rich Text Format")return "Rich text";
 for(const auto& p:c.parts)if(p.name==L"text")return "Text";
 return "Other";
}
static std::vector<Asset> assetsFor(const Clip& c){
 std::vector<Asset> out;
 for(const auto& p:c.parts)if(p.name==L"PNG"&&p.data.size()<=8*1024*1024){Asset a;a.name="image.png";a.mime="image/png";a.data=p.data;out.push_back(std::move(a));break;}
 for(const auto& p:c.parts)if(p.name==L"files"&&p.data.size()>=sizeof(DROPFILES)){
  DROPFILES f{};memcpy(&f,p.data.data(),sizeof(f));if(!f.fWide||f.pFiles>=p.data.size())continue;
  size_t pos=f.pFiles;while(pos+1<p.data.size()&&out.size()<32){std::wstring file;while(pos+1<p.data.size()){wchar_t ch=(wchar_t)(p.data[pos]|(p.data[pos+1]<<8));pos+=2;if(!ch)break;file+=ch;}if(file.empty())break;size_t slash=file.find_last_of(L"\\/");Asset a;a.filePath=file;a.name=utf8(slash==std::wstring::npos?file:file.substr(slash+1));a.mime="application/octet-stream";out.push_back(std::move(a));}
 }
 return out;
}
static bool isToken(const std::string& actual,const std::string& expected){if(actual.size()!=expected.size())return false;unsigned diff=0;for(size_t i=0;i<actual.size();i++)diff|=(unsigned char)actual[i]^(unsigned char)expected[i];return diff==0;}
static bool hostMatches(const Session& s,const std::string& host){return host==s.host||(!s.publicHost.empty()&&host==s.publicHost);}
static void sessionNotice(const std::shared_ptr<Session>& s,const std::string& text){std::lock_guard<std::mutex> lock(s->mutex);if(s->active())s->notice=text;}
static std::string tailFile(const std::wstring& path){
 HANDLE h=CreateFileW(path.c_str(),GENERIC_READ,FILE_SHARE_READ|FILE_SHARE_WRITE,nullptr,OPEN_EXISTING,FILE_ATTRIBUTE_NORMAL,nullptr);
 if(h==INVALID_HANDLE_VALUE)return {};LARGE_INTEGER size{};if(!GetFileSizeEx(h,&size)||size.QuadPart<=0){CloseHandle(h);return {};}
 const LONGLONG limit=1024*1024;LONGLONG start=max<LONGLONG>(0,size.QuadPart-limit);LARGE_INTEGER at{};at.QuadPart=start;SetFilePointerEx(h,at,nullptr,FILE_BEGIN);
 std::string out((size_t)(size.QuadPart-start),'\0');DWORD got=0;bool ok=ReadFile(h,out.data(),(DWORD)out.size(),&got,nullptr);CloseHandle(h);if(!ok)return {};out.resize(got);return out;
}
static std::wstring tunnelExecutable(){
 wchar_t root[32768]{};if(FAILED(SHGetFolderPathW(nullptr,CSIDL_LOCAL_APPDATA|CSIDL_FLAG_CREATE,nullptr,SHGFP_TYPE_CURRENT,root)))return {};
 std::wstring dir=std::wstring(root)+L"\\OpenClipboardPro\\cloudflared\\2026.12.0";SHCreateDirectoryExW(nullptr,dir.c_str(),nullptr);
 return dir+L"\\cloudflared-windows-"+(sizeof(void*)==8?L"amd64":L"386")+L".exe";
}
static bool verifyTunnelExecutable(const std::wstring& file){
 Bytes data;BYTE digest[32]{};if(!syncRead(file,80*1024*1024,data)||data.size()<100000||!ocp_crypto_hash(data.data(),(int)data.size(),digest))return false;
 const char* hex="0123456789abcdef";std::string actual;for(BYTE c:digest){actual+=hex[c>>4];actual+=hex[c&15];}
 const std::string expected=sizeof(void*)==8?"d0e5ea55d46d0d28e5b55029f5a960b08751594634eb75e43652aeeb0082bcba":"77b5d4ca359c6672b8a4904777cdb073f868cad23c52d5bedf7d245ed545e7c4";
 return actual==expected;
}
static bool downloadTunnelExecutable(const std::wstring& destination){
 if(verifyTunnelExecutable(destination))return true;
 const std::wstring name=std::wstring(L"cloudflared-windows-")+(sizeof(void*)==8?L"amd64":L"386")+L".exe";
 const std::wstring requestPath=L"/cloudflare/cloudflared/releases/download/2026.12.0/"+name;
 HINTERNET internet=WinHttpOpen(L"OpenClipboardPro/0.2.98",WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY,WINHTTP_NO_PROXY_NAME,WINHTTP_NO_PROXY_BYPASS,0);if(!internet)return false;
 HINTERNET host=WinHttpConnect(internet,L"github.com",INTERNET_DEFAULT_HTTPS_PORT,0);
 HINTERNET request=host?WinHttpOpenRequest(host,L"GET",requestPath.c_str(),nullptr,WINHTTP_NO_REFERER,WINHTTP_DEFAULT_ACCEPT_TYPES,WINHTTP_FLAG_SECURE):nullptr;
 bool ok=false;
 if(request&&WinHttpSetTimeouts(request,5000,5000,15000,15000)&&WinHttpSendRequest(request,WINHTTP_NO_ADDITIONAL_HEADERS,0,nullptr,0,0,0)&&WinHttpReceiveResponse(request,nullptr)){
  DWORD status=0,size=sizeof(status);
  if(WinHttpQueryHeaders(request,WINHTTP_QUERY_STATUS_CODE|WINHTTP_QUERY_FLAG_NUMBER,WINHTTP_HEADER_NAME_BY_INDEX,&status,&size,WINHTTP_NO_HEADER_INDEX)&&status==200){
   std::wstring temp=destination+L".download";SECURITY_ATTRIBUTES sa{sizeof(sa),nullptr,TRUE};HANDLE file=CreateFileW(temp.c_str(),GENERIC_WRITE,0,&sa,CREATE_ALWAYS,FILE_ATTRIBUTE_NORMAL,nullptr);
   if(file!=INVALID_HANDLE_VALUE){
    BYTE buffer[65536];ok=true;
    for(;;){DWORD available=0;if(!WinHttpQueryDataAvailable(request,&available)){ok=false;break;}if(!available)break;DWORD read=0;DWORD want=min<DWORD>(available,sizeof(buffer));if(!WinHttpReadData(request,buffer,want,&read)||!read){ok=false;break;}DWORD written=0;if(!WriteFile(file,buffer,read,&written,nullptr)||written!=read){ok=false;break;}}
    FlushFileBuffers(file);CloseHandle(file);
    if(ok&&!MoveFileExW(temp.c_str(),destination.c_str(),MOVEFILE_REPLACE_EXISTING|MOVEFILE_WRITE_THROUGH)){DeleteFileW(temp.c_str());ok=false;}else if(!ok)DeleteFileW(temp.c_str());
   }
  }
 }
 if(request)WinHttpCloseHandle(request);if(host)WinHttpCloseHandle(host);WinHttpCloseHandle(internet);
 return ok&&verifyTunnelExecutable(destination);
}
static std::string publicURLFromLog(const std::string& log){
 size_t p=log.find("https://");while(p!=std::string::npos){size_t e=log.find_first_of(" \r\n\t\"'",p);std::string url=log.substr(p,e==std::string::npos?std::string::npos:e-p);while(!url.empty()&&(url.back()=='.'||url.back()==','||url.back()==')'))url.pop_back();if(url.find(".trycloudflare.com")!=std::string::npos)return url;p=log.find("https://",p+8);}return {};
}
static DWORD WINAPI tunnelWorker(void* context){
 std::unique_ptr<std::shared_ptr<Session>> owner(static_cast<std::shared_ptr<Session>*>(context));auto s=*owner;
 std::wstring executable=tunnelExecutable();if(executable.empty()){sessionNotice(s,"Cannot determine Cloudflared cache path.");return 0;}
 sessionNotice(s,"Downloading or verifying Cloudflared...");if(!verifyTunnelExecutable(executable)&&!downloadTunnelExecutable(executable)){sessionNotice(s,"Cloudflared download or SHA-256 verification failed.");return 0;}
 std::wstring log=executable+L"."+fromUtf8(s->token.substr(0,12))+L".log";SECURITY_ATTRIBUTES sa{sizeof(sa),nullptr,TRUE};HANDLE output=CreateFileW(log.c_str(),GENERIC_READ|GENERIC_WRITE,FILE_SHARE_READ|FILE_SHARE_WRITE,&sa,CREATE_ALWAYS,FILE_ATTRIBUTE_NORMAL,nullptr);if(output==INVALID_HANDLE_VALUE){sessionNotice(s,"Cannot create Cloudflared log.");return 0;}
 int port=atoi(s->host.substr(s->host.find(':')+1).c_str());std::wstring command=L"\""+executable+L"\" tunnel --no-autoupdate --protocol quic --url http://127.0.0.1:"+to_wstring(port);
 std::vector<wchar_t> mutableCommand(command.begin(),command.end());mutableCommand.push_back(0);STARTUPINFOW startup{sizeof(startup)};startup.dwFlags=STARTF_USESTDHANDLES;startup.hStdOutput=output;startup.hStdError=output;PROCESS_INFORMATION processInfo{};
 bool launched=CreateProcessW(nullptr,mutableCommand.data(),nullptr,nullptr,TRUE,CREATE_NO_WINDOW,nullptr,nullptr,&startup,&processInfo)!=FALSE;CloseHandle(output);if(!launched){DeleteFileW(log.c_str());sessionNotice(s,"Cloudflared could not start.");return 0;}CloseHandle(processInfo.hThread);
 bool keepProcess=false;{std::lock_guard<std::mutex> lock(s->tunnelMutex);if(s->active()){s->tunnel=processInfo.hProcess;keepProcess=true;}}if(!keepProcess){TerminateProcess(processInfo.hProcess,1);CloseHandle(processInfo.hProcess);DeleteFileW(log.c_str());return 0;}
 std::string discovered;ULONGLONG deadline=GetTickCount64()+75000;
 while(s->active()&&GetTickCount64()<deadline){discovered=publicURLFromLog(tailFile(log));if(!discovered.empty())break;Sleep(250);}
 if(!discovered.empty()&&s->active()){
  size_t a=discovered.find("//"),b=discovered.find('/',a+2);std::string publicHost=discovered.substr(a+2,b==std::string::npos?std::string::npos:b-a-2);
  std::lock_guard<std::mutex> lock(s->mutex);if(s->active()&&ocpqr::encode(discovered+"/#"+s->token,matrix)){s->publicHost=publicHost;s->url=discovered+"/#"+s->token;s->notice.clear();if(dialog)PostMessageW(dialog,WM_APP+40,0,0);}
 }else if(s->active())sessionNotice(s,"Internet HTTPS did not become ready. Check network and retry.");
 while(s->active()){DWORD code=STILL_ACTIVE;if(GetExitCodeProcess(processInfo.hProcess,&code)&&code!=STILL_ACTIVE)break;Sleep(500);}
 {std::lock_guard<std::mutex> lock(s->tunnelMutex);if(s->tunnel==processInfo.hProcess){CloseHandle(processInfo.hProcess);s->tunnel=nullptr;}}
 DeleteFileW(log.c_str());return 0;
}
static void launchTunnel(const std::shared_ptr<Session>& s){auto owner=new(std::nothrow) std::shared_ptr<Session>(s);if(!owner||!QueueUserWorkItem(tunnelWorker,owner,WT_EXECUTELONGFUNCTION)){delete owner;sessionNotice(s,"Could not create Cloudflared worker.");}}
static const char page[]=R"OCPHTML(<!doctype html><html lang="vi"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="referrer" content="no-referrer"><title>OCP · Clipboard</title><style>
:root{color-scheme:light dark;--bg:#17161d;--panel:#24232d;--text:#f0eef5;--muted:#aaa6b4;--accent:#c0b4ff}*{box-sizing:border-box}body{font:15px/1.5 system-ui,sans-serif;background:var(--bg);color:var(--text);margin:0}main{max-width:760px;margin:auto;padding:24px 16px}h1{font-size:25px;margin:0}p,.meta,.hint{color:var(--muted)}button,textarea{font:inherit;border:0;border-radius:10px;padding:12px}button{background:var(--panel);color:var(--text);cursor:pointer;min-height:44px}button.primary{background:var(--accent);color:#211b35;font-weight:600}button:disabled{opacity:.5}textarea{display:block;width:100%;resize:vertical;background:var(--panel);color:var(--text);margin-bottom:8px}article{background:var(--panel);border-radius:14px;padding:14px;margin:10px 0;animation:appear .12s ease-out}article textarea{background:var(--bg)}.row{display:flex;gap:8px;flex-wrap:wrap;align-items:center}.row button{flex:1}.asset{display:block;max-width:100%;max-height:280px;border-radius:10px;margin:8px 0;background:var(--bg)}.assetLink{display:inline-flex;align-items:center;gap:6px;margin:4px 0;color:var(--text)}#status{min-height:24px}@keyframes appear{from{opacity:.6;transform:translateY(3px)}to{opacity:1;transform:none}}@media(prefers-reduced-motion:reduce){article{animation:none}}@media(prefers-color-scheme:light){:root{--bg:#f6f4fa;--panel:#fff;--text:#272434;--muted:#625d70;--accent:#c9bfff}}</style></head><body><main><h1>Open Clipboard Pro</h1><p>Local / Internet HTTPS · QR clipboard session</p><p>Thay đổi sẽ được lưu khi bạn xác nhận trên máy Windows. / Changes need confirmation on Windows.</p><textarea id="new" rows="3" placeholder="Nội dung văn bản mới / New text" maxlength="65536"></textarea><div class="row"><button class="primary" id="add">Add text / Thêm văn bản</button><button id="pick">Upload files / Tải tệp</button><button id="cancel" disabled>Cancel upload / Hủy tải</button><button id="refresh">Refresh / Làm mới</button></div><input id="files" type="file" multiple hidden><p id="status" role="status"></p><section id="list"></section></main><script>
'use strict';const token=location.hash.slice(1);history.replaceState(null,'',location.pathname);const $=id=>document.getElementById(id);let busy=false,uploadAbort=null,uploadID='';const say=s=>{$('status').textContent=s};
async function api(path,body){const options={headers:{Authorization:'Bearer '+token},cache:'no-store',credentials:'omit',referrerPolicy:'no-referrer'};if(body!==undefined){options.method='POST';options.headers['Content-Type']='text/plain;charset=UTF-8';options.body=body}const r=await fetch(path,options);if(!r.ok)throw Error(r.status===401?'Session expired or invalid QR / Phiên hết hạn':r.status===409?'Confirm changes on Windows, then refresh':'Request rejected ('+r.status+')');return await r.json()}
function btn(t,f){const b=document.createElement('button');b.textContent=t;b.onclick=f;return b}
async function uploadOne(file){
 if(!file||file.size>67108864)throw Error('File is empty or larger than 64 MiB / Tệp rỗng hoặc lớn hơn 64 MiB');
 uploadAbort=new AbortController();uploadID='';
 const common={Authorization:'Bearer '+token,'X-OCP-Filename':encodeURIComponent(file.name),'X-OCP-Size':String(file.size),'X-OCP-Mime':file.type||'application/octet-stream'};
 let r=await fetch('/upload/start',{method:'POST',headers:common,body:'',signal:uploadAbort.signal,cache:'no-store'});if(!r.ok)throw Error('Upload start rejected ('+r.status+')');
 uploadID=(await r.text()).trim();if(!uploadID)throw Error('Upload session missing');
 const chunk=4*1024*1024;let offset=0;
 while(offset<file.size){
  const end=Math.min(file.size,offset+chunk);say('Uploading / Đang tải '+file.name+' · '+Math.floor(offset/file.size*100)+'%');
  r=await fetch('/upload/'+encodeURIComponent(uploadID)+'/'+offset,{method:'POST',headers:{Authorization:'Bearer '+token,'Content-Type':'application/octet-stream'},body:file.slice(offset,end),signal:uploadAbort.signal,cache:'no-store'});
  if(!r.ok)throw Error('Upload chunk rejected ('+r.status+')');const next=Number((await r.text()).trim());if(!Number.isSafeInteger(next)||next!==end)throw Error('Unexpected upload offset');offset=next;
 }
 say('Verifying / Đang xác minh '+file.name);
 r=await fetch('/upload/'+encodeURIComponent(uploadID)+'/finish',{method:'POST',headers:{Authorization:'Bearer '+token},body:'',signal:uploadAbort.signal,cache:'no-store'});
 if(!r.ok)throw Error('Upload finish rejected ('+r.status+')');const result=await r.json();uploadID='';return result;
}
async function uploadFiles(files){
 let result=[];for(const file of files)result=await uploadOne(file);return result;
}
async function loadAsset(asset,target){try{const r=await fetch(asset.url,{headers:{Authorization:'Bearer '+token},cache:'no-store'});if(!r.ok)throw Error();const blob=await r.blob(),url=URL.createObjectURL(blob);if(asset.mime&&asset.mime.startsWith('image/')){const img=document.createElement('img');img.className='asset';img.alt=asset.name;img.src=url;target.append(img)}else{const a=document.createElement('a');a.className='assetLink';a.href=url;a.download=asset.name;a.textContent='Download / Tải '+asset.name;target.append(a)}}catch{const p=document.createElement('div');p.className='hint';p.textContent='Asset unavailable / Không tải được tệp';target.append(p)}}
function render(items){const list=$('list');list.replaceChildren();for(const x of items){const card=document.createElement('article'),head=document.createElement('div'),meta=document.createElement('div'),body=document.createElement('div'),row=document.createElement('div');head.textContent=x.summary||x.text||'Clipboard item';meta.className='meta';meta.textContent=(x.kind||'Other')+(x.source?' · '+x.source:'');body.className='body';row.className='row';card.append(head,meta);if(x.editable!==false){const field=document.createElement('textarea');field.value=x.text||'';field.rows=3;field.maxLength=65536;body.append(field);row.append(btn('Save / Lưu',()=>run(()=>api('/edit/'+x.id,field.value))),btn('Copy / Sao chép',async()=>{field.focus();field.select();try{if(navigator.clipboard&&window.isSecureContext)await navigator.clipboard.writeText(field.value);else if(!document.execCommand('copy'))throw Error();say('Copied / Đã sao chép')}catch{say('Select and copy manually / Hãy sao chép thủ công')}}))}else{const p=document.createElement('p');p.className='hint';p.textContent='Read-only format / Định dạng chỉ xem';body.append(p)}for(const asset of x.assets||[])loadAsset(asset,body);row.append(btn('Delete / Xóa',()=>{if(confirm('Delete this shared item? / Xóa mục chia sẻ?'))run(()=>api('/delete/'+x.id,''))}));card.append(body,row);list.append(card)}}
async function run(action){if(busy)return;busy=true;$('pick').disabled=true;$('add').disabled=true;$('refresh').disabled=true;$('cancel').disabled=false;try{render(await action());say('Ready / Sẵn sàng');}catch(e){say(e.name==='AbortError'?'Upload cancelled / Đã hủy tải':e.message)}finally{busy=false;uploadAbort=null;uploadID='';$('pick').disabled=false;$('add').disabled=false;$('refresh').disabled=false;$('cancel').disabled=true}}
$('add').onclick=()=>run(async()=>{const r=await api('/add',$('new').value);$('new').value='';return r});
$('pick').onclick=()=>{if(!busy)$('files').click()};
$('files').onchange=e=>{const files=Array.from(e.target.files||[]);e.target.value='';if(files.length)run(()=>uploadFiles(files))};
$('cancel').onclick=async()=>{const id=uploadID;uploadAbort?.abort();if(id)try{await fetch('/upload/'+encodeURIComponent(id)+'/cancel',{method:'POST',headers:{Authorization:'Bearer '+token},body:''})}catch{}};
$('refresh').onclick=()=>run(()=>api('/items'));if(!/^[a-f0-9]{64}$/.test(token))say('Scan the private QR again / Quét lại QR');else run(()=>api('/items'));
</script></body></html>)OCPHTML";
struct Request {std::string method,path,host,auth,body;std::map<std::string,std::string> headers;};
static bool parseHead(const std::string& head,Request& r,size_t& length){
 size_t end=head.find("\r\n");if(end==std::string::npos)return false;auto line=head.substr(0,end);size_t a=line.find(' '),b=a==std::string::npos?a:line.find(' ',a+1);if(a==std::string::npos||b==std::string::npos||line.substr(b+1)!="HTTP/1.1")return false;r.method=line.substr(0,a);r.path=line.substr(a+1,b-a-1);if(r.method!="GET"&&r.method!="POST")return false;
 std::map<std::string,std::string> headers;size_t p=end+2;
 while(p<head.size()){end=head.find("\r\n",p);if(end==std::string::npos)end=head.size();if(end==p)break;line=head.substr(p,end-p);size_t colon=line.find(':');if(colon==std::string::npos||colon==0)return false;std::string k=line.substr(0,colon),v=line.substr(colon+1);for(char& c:k){if(c>='A'&&c<='Z')c+=32;}size_t first=v.find_first_not_of(" \t"),last=v.find_last_not_of(" \t");v=first==std::string::npos?"":v.substr(first,last-first+1);if(!headers.emplace(k,v).second)return false;p=end+2;}
 if(headers.count("transfer-encoding")||headers.count("expect")||!headers.count("host"))return false;r.host=headers["host"];r.auth=headers["authorization"];r.headers=headers;length=0;
 if(headers.count("content-length")){auto& n=headers["content-length"];if(n.empty()||n.size()>10)return false;for(char c:n){if(c<'0'||c>'9')return false;size_t digit=size_t(c-'0');if(length>(maxRequestBody-digit)/10)return false;length=length*10+digit;}if(length>maxRequestBody)return false;}
 return r.method=="GET"?length==0:headers.count("content-length")!=0;
}
static bool ready(SOCKET sock,bool writing,const Session& s,ULONGLONG deadline){while(s.active()&&GetTickCount64()<deadline){fd_set f;FD_ZERO(&f);FD_SET(sock,&f);timeval t{0,100000};int n=select(0,writing?nullptr:&f,writing?&f:nullptr,nullptr,&t);if(n>0)return true;if(n<0)return false;}return false;}
static bool readRequest(SOCKET sock,const Session& s,Request& r){std::string buf;char temp[8192];size_t boundary=std::string::npos,length=0;ULONGLONG deadline=GetTickCount64()+5000;
 while(ready(sock,false,s,deadline)){int n=recv(sock,temp,sizeof(temp),0);if(n<=0)return false;buf.append(temp,n);if(boundary==std::string::npos){auto i=buf.find("\r\n\r\n");if(i==std::string::npos){if(buf.size()>16384)return false;continue;}if(i>16384||!parseHead(buf.substr(0,i),r,length))return false;boundary=i+4;}if(buf.size()>=boundary+length){if(buf.size()!=boundary+length)return false;r.body=buf.substr(boundary,length);return true;}}return false;}
static void response(SOCKET sock,const Session& s,int status,const std::string& body,const char* type="application/json; charset=utf-8"){
 std::string head="HTTP/1.1 "+to_string(status)+(status==200?" OK":" Rejected")+"\r\nContent-Type: "+type+"\r\nContent-Length: "+to_string(body.size())+"\r\nConnection: close\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nX-Content-Type-Options: nosniff\r\nX-Frame-Options: DENY\r\nContent-Security-Policy: default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; connect-src 'self'; base-uri 'none'; frame-ancestors 'none'; form-action 'none'\r\n\r\n";
 auto sendAll=[&](const std::string& b){size_t off=0;auto deadline=GetTickCount64()+5000;while(off<b.size()&&ready(sock,true,s,deadline)){int n=send(sock,b.data()+off,(int)min(size_t(32768),b.size()-off),0);if(n<=0)return false;off+=n;}return off==b.size();};if(sendAll(head))sendAll(body);
}
static bool parseID(const std::string& path,const char* prefix,size_t& id){std::string pre=prefix;if(path.compare(0,pre.size(),pre)!=0)return false;std::string n=path.substr(pre.size());if(n.empty()||n.size()>3)return false;id=0;for(char c:n){if(c<'0'||c>'9')return false;id=id*10+(c-'0');}return true;}

static std::string requestHeader(const Request& r,const char* name){auto it=r.headers.find(name);return it==r.headers.end()?std::string{}:it->second;}
static bool percentDecode(const std::string& in,std::string& out){
 out.clear();for(size_t i=0;i<in.size();i++){unsigned char c=(unsigned char)in[i];if(c=='%'){if(i+2>=in.size())return false;auto hex=[](char x)->int{if(x>='0'&&x<='9')return x-'0';if(x>='a'&&x<='f')return x-'a'+10;if(x>='A'&&x<='F')return x-'A'+10;return -1;};int a=hex(in[i+1]),b=hex(in[i+2]);if(a<0||b<0)return false;out.push_back((char)((a<<4)|b));i+=2;}else if(c=='+')out.push_back(' ');else out.push_back((char)c);}
 return true;
}
static bool uploadFileName(const std::string& encoded,std::wstring& name){
 std::string decoded;if(encoded.empty()||encoded.size()>2048||!percentDecode(encoded,decoded))return false;
 name=fromUtf8(decoded);if(name.empty())return false;
 for(auto& c:name)if(c<32||wcschr(L"\\/ :*?\"<>|",c))c=L'_';
 while(!name.empty()&&(name.back()==L'.'||name.back()==L' '))name.pop_back();
 if(name.empty()||name==L"."||name==L"..")return false;if(name.size()>180)name.resize(180);return true;
}
static std::string uploadMime(const Request& r,const std::wstring& name){
 auto value=requestHeader(r,"x-ocp-mime");if(value.size()>0&&value.size()<128&&all_of(value.begin(),value.end(),[](unsigned char c){return c>=33&&c<127;}))return value;
 auto dot=name.find_last_of(L'.');if(dot!=std::wstring::npos){auto ext=lower(name.substr(dot));if(ext==L".png")return "image/png";if(ext==L".jpg"||ext==L".jpeg")return "image/jpeg";if(ext==L".gif")return "image/gif";if(ext==L".webp")return "image/webp";if(ext==L".pdf")return "application/pdf";}
 return "application/octet-stream";
}
static std::wstring qrUploadDirectory(){
 if(path.empty())return {};size_t slash=path.find_last_of(L"\\/");std::wstring dir=slash==std::wstring::npos?L"qr-incoming":path.substr(0,slash)+L"\\qr-incoming";CreateDirectoryW(dir.c_str(),nullptr);return dir;
}
static Part uploadFilesPart(const std::wstring& file){
 DROPFILES head{};head.pFiles=sizeof(head);head.fWide=TRUE;Bytes data(sizeof(head));memcpy(data.data(),&head,sizeof(head));const BYTE* p=(const BYTE*)file.c_str();size_t bytes=(file.size()+1)*sizeof(wchar_t);data.insert(data.end(),p,p+bytes);data.push_back(0);data.push_back(0);Part part;part.name=L"files";part.data=std::move(data);return part;
}
static void cancelUploadLocked(Session& s){
 if(!s.uploadPath.empty())DeleteFileW(s.uploadPath.c_str());
 s.uploadActive=false;s.uploadID.clear();s.uploadName.clear();s.uploadMime.clear();s.uploadSize=0;s.uploadReceived=0;s.uploadPath.clear();
}
static void cleanupStagedFiles(Session& s){
 for(const auto& item:s.items)if(item.added)for(const auto& asset:item.assets)if(!asset.filePath.empty())DeleteFileW(asset.filePath.c_str());
 cancelUploadLocked(s);
}
static bool parseUploadPath(const std::string& pathValue,std::string& id,std::string& action){
 const std::string prefix="/upload/";if(pathValue.compare(0,prefix.size(),prefix)!=0)return false;size_t slash=pathValue.find('/',prefix.size());if(slash==std::string::npos)return false;
 id=pathValue.substr(prefix.size(),slash-prefix.size());action=pathValue.substr(slash+1);return !id.empty()&&!action.empty()&&action.size()<=32&&action.find('/')==std::string::npos;
}
static bool parseUploadSize(const std::string& value,uint64_t& size){
 if(value.empty()||value.size()>12)return false;size=0;for(char c:value){if(c<'0'||c>'9')return false;uint64_t digit=(uint64_t)(c-'0');if(size>(maxUpload-digit)/10)return false;size=size*10+digit;}return true;
}
static bool finishUploadLocked(Session& s,std::string& result){
 if(!s.uploadActive||s.uploadReceived!=s.uploadSize||s.uploadPath.empty())return false;
 std::wstring source=s.uploadPath,dir=qrUploadDirectory();if(dir.empty())return false;
 std::wstring destination=dir+L"\\ocp-"+fromUtf8(s.uploadID)+L"-"+fromUtf8(s.uploadName);
 if(destination.size()>32000||!MoveFileExW(source.c_str(),destination.c_str(),MOVEFILE_REPLACE_EXISTING|MOVEFILE_WRITE_THROUGH))return false;
 Clip c;c.source=L"OCP QR";c.captured=nowStamp();c.title=fromUtf8(s.uploadName);c.parts.push_back(uploadFilesPart(destination));
 auto duplicate=find_if(history.begin(),history.end(),[&](const Clip& old){return equal(old,c);});if(duplicate!=history.end()){DeleteFileW(destination.c_str());cancelUploadLocked(s);return false;}
 
 Item item;item.captured=c.captured;item.original=s.uploadName;item.summary=s.uploadName;item.kind="Files";item.source="Phone upload";item.editable=false;Asset asset;asset.name=s.uploadName;asset.mime=s.uploadMime;asset.filePath=destination;item.assets.push_back(std::move(asset));s.items.push_back(std::move(item));
 s.uploadActive=false;s.uploadID.clear();s.uploadName.clear();s.uploadMime.clear();s.uploadSize=0;s.uploadReceived=0;s.uploadPath.clear();result=itemsJSON(s);return true;
}

static int route(Session& s,const Request& r,std::string& result){
 std::lock_guard<std::mutex> lock(s.mutex);if(!hostMatches(s,r.host)||!isToken(r.auth,"Bearer "+s.token))return 401;if(!s.active())return 401;s.connected=true;
 if(r.method=="GET"&&r.path=="/items"){result=itemsJSON(s);return 200;}
 if(r.method!="POST")return 404;if(s.applying)return 409;
 if(r.path=="/upload/start"){
  std::wstring filename;if(!uploadFileName(requestHeader(r,"x-ocp-filename"),filename))return 400;
  uint64_t size=0;if(!parseUploadSize(requestHeader(r,"x-ocp-size"),size))return 400;if(size>maxUpload)return 413;
  cancelUploadLocked(s);std::wstring dir=qrUploadDirectory();if(dir.empty())return 507;
  s.uploadID=s.token.substr(0,16)+to_string(GetTickCount64());s.uploadName=utf8(filename);s.uploadMime=uploadMime(r,filename);s.uploadSize=size;s.uploadReceived=0;s.uploadPath=dir+L"\\."+fromUtf8(s.uploadID)+L".part";
  HANDLE file=CreateFileW(s.uploadPath.c_str(),GENERIC_WRITE,0,nullptr,CREATE_NEW,FILE_ATTRIBUTE_NORMAL,nullptr);if(file==INVALID_HANDLE_VALUE){cancelUploadLocked(s);return 507;}CloseHandle(file);s.uploadActive=true;result=s.uploadID;return 200;
 }
 std::string uploadID,uploadAction;if(parseUploadPath(r.path,uploadID,uploadAction)&&s.uploadActive&&uploadID==s.uploadID){
  if(uploadAction=="cancel"){cancelUploadLocked(s);result="[]";return 200;}
  if(uploadAction=="finish"){if(!finishUploadLocked(s,result))return 409;return 200;}
  uint64_t offset=0;if(!parseUploadSize(uploadAction,offset)||offset!=s.uploadReceived||r.body.size()>maxRequestBody||offset+r.body.size()>s.uploadSize)return 409;
  HANDLE file=CreateFileW(s.uploadPath.c_str(),GENERIC_WRITE,0,nullptr,OPEN_EXISTING,FILE_ATTRIBUTE_NORMAL,nullptr);if(file==INVALID_HANDLE_VALUE)return 507;LARGE_INTEGER at{};at.QuadPart=(LONGLONG)offset;BOOL ok=SetFilePointerEx(file,at,nullptr,FILE_BEGIN);DWORD written=0;if(ok&&!r.body.empty())ok=WriteFile(file,r.body.data(),(DWORD)r.body.size(),&written,nullptr)&&written==r.body.size();if(ok)ok=FlushFileBuffers(file);CloseHandle(file);if(!ok)return 507;s.uploadReceived+=r.body.size();result=to_string(s.uploadReceived);return 200;
 }
 size_t id=0;if(r.path=="/add"){if(!validText(r.body)||s.items.size()>=maxItems||total(s)+r.body.size()>maxTotal)return 413;Item item;item.value=r.body;item.summary=r.body;item.kind="Text";item.editable=true;item.added=true;s.items.push_back(std::move(item));}
 else if(parseID(r.path,"/edit/",id)){if(id>=s.items.size()||s.items[id].removed||!s.items[id].editable)return 404;auto& x=s.items[id];if(!validText(r.body)||total(s)-x.value.size()+r.body.size()>maxTotal)return 413;x.value=r.body;x.summary=r.body;}
 else if(parseID(r.path,"/delete/",id)){if(id>=s.items.size()||s.items[id].removed||!r.body.empty())return 404;s.items[id].removed=true;}
 else return 404;result=itemsJSON(s);return 200;
}
struct ClientWork {std::shared_ptr<Session> session; SOCKET socket;};
static std::atomic<unsigned> activeClients{0};
static bool loadAsset(const Asset& asset,std::string& body){
 if(!asset.data.empty()){body.assign(reinterpret_cast<const char*>(asset.data.data()),asset.data.size());return true;}
 if(asset.filePath.empty())return false;
 HANDLE file=CreateFileW(asset.filePath.c_str(),GENERIC_READ,FILE_SHARE_READ|FILE_SHARE_WRITE|FILE_SHARE_DELETE,nullptr,OPEN_EXISTING,FILE_ATTRIBUTE_NORMAL,nullptr);
 if(file==INVALID_HANDLE_VALUE)return false;LARGE_INTEGER size{};bool ok=GetFileSizeEx(file,&size)&&size.QuadPart>=0&&size.QuadPart<=64*1024*1024;
 if(ok){body.resize((size_t)size.QuadPart);DWORD read=0;ok=body.empty()||ReadFile(file,body.data(),(DWORD)body.size(),&read,nullptr)&&read==body.size();}
 CloseHandle(file);if(!ok)body.clear();return ok;
}
static int serveAsset(Session& s,const Request& r,std::string& body,std::string& type){
 std::lock_guard<std::mutex> lock(s.mutex);if(!hostMatches(s,r.host)||!isToken(r.auth,"Bearer "+s.token))return 401;if(!s.active())return 401;s.connected=true;
 const std::string prefix="/asset/";if(r.path.compare(0,prefix.size(),prefix)!=0)return 404;size_t slash=r.path.find('/',prefix.size());if(slash==std::string::npos)return 404;
 auto a=r.path.substr(prefix.size(),slash-prefix.size()),b=r.path.substr(slash+1);if(a.empty()||b.empty()||any_of(a.begin(),a.end(),[](char c){return c<'0'||c>'9';})||any_of(b.begin(),b.end(),[](char c){return c<'0'||c>'9';}))return 404;
 size_t item=stoull(a),asset=stoull(b);if(item>=s.items.size()||asset>=s.items[item].assets.size()||s.items[item].removed)return 404;
 const auto& source=s.items[item].assets[asset];type=source.mime.empty()?"application/octet-stream":source.mime;return loadAsset(source,body)?200:404;
}
static DWORD WINAPI serveClient(void* context){
 std::unique_ptr<ClientWork> work(static_cast<ClientWork*>(context));auto s=work->session;SOCKET client=work->socket;
 Request req;try{if(readRequest(client,*s,req)){bool hostOk=false;{std::lock_guard<std::mutex> lock(s->mutex);hostOk=hostMatches(*s,req.host);}
 if(req.method=="GET"&&req.path=="/"&&hostOk)response(client,*s,200,page,"text/html; charset=utf-8");
 else if(req.method=="GET"&&req.path=="/ocp-health/"+s->health&&hostOk)response(client,*s,200,"OCP ready "+s->health,"text/plain; charset=utf-8");
 else if(req.method=="GET"&&req.path.compare(0,7,"/asset/")==0){std::string body,type;int code=serveAsset(*s,req,body,type);response(client,*s,code,code==200?body:"",type.c_str());}else{std::string body;int code=route(*s,req,body);response(client,*s,code,code==200?body:"{}");}}}catch(...){}
 closesocket(client);WSACleanup();activeClients.fetch_sub(1);return 0;
}
static DWORD WINAPI serve(void* context){std::unique_ptr<std::shared_ptr<Session>> owner((std::shared_ptr<Session>*)context);auto s=*owner;while(s->active()){
 if(!ready(s->listener,false,*s,s->expires))break;SOCKET client=accept(s->listener,nullptr,nullptr);if(client==INVALID_SOCKET)continue;
 if(activeClients.fetch_add(1)>=16){activeClients.fetch_sub(1);closesocket(client);continue;}
 u_long nb=1;WSADATA data{};if(ioctlsocket(client,FIONBIO,&nb)!=0||WSAStartup(MAKEWORD(2,2),&data)!=0){closesocket(client);activeClients.fetch_sub(1);continue;}
 auto work=new(std::nothrow) ClientWork{s,client};if(!work||!QueueUserWorkItem(serveClient,work,WT_EXECUTELONGFUNCTION)){delete work;closesocket(client);WSACleanup();activeClients.fetch_sub(1);}
 }closesocket(s->listener);WSACleanup();s->stop=true;return 0;}
static std::shared_ptr<Session> start(const std::string& ip,int minutes,std::vector<Item> items,bool testLoopback=false){
 WSADATA data{};if(WSAStartup(MAKEWORD(2,2),&data)!=0)return {};SOCKET listener=socket(AF_INET,SOCK_STREAM,IPPROTO_TCP);if(listener==INVALID_SOCKET){WSACleanup();return {};}
 auto fail=[&](){closesocket(listener);WSACleanup();return std::shared_ptr<Session>{};};sockaddr_in addr{};addr.sin_family=AF_INET;
 if(InetPtonA(AF_INET,ip.c_str(),&addr.sin_addr)!=1||(!privateIP(addr)&&!(testLoopback&&ip=="127.0.0.1")))return fail();BOOL exclusive=TRUE;if(setsockopt(listener,SOL_SOCKET,SO_EXCLUSIVEADDRUSE,(char*)&exclusive,sizeof(exclusive))!=0)return fail();
 if(bind(listener,(sockaddr*)&addr,sizeof(addr))!=0||listen(listener,8)!=0)return fail();int len=sizeof(addr);if(getsockname(listener,(sockaddr*)&addr,&len)!=0)return fail();u_long nb=1;if(ioctlsocket(listener,FIONBIO,&nb)!=0)return fail();
 auto s=std::make_shared<Session>();s->items=std::move(items);s->listener=listener;s->expires=GetTickCount64()+ULONGLONG(minutes)*60000;uint8_t random[32]{},healthRandom[16]{};if(!ocp_crypto_random(random,32)||!ocp_crypto_random(healthRandom,16))return fail();const char* hex="0123456789abcdef";for(auto c:random){s->token+=hex[c>>4];s->token+=hex[c&15];}for(auto c:healthRandom){s->health+=hex[c>>4];s->health+=hex[c&15];}SecureZeroMemory(random,sizeof(random));SecureZeroMemory(healthRandom,sizeof(healthRandom));s->host=ip+":"+to_string(ntohs(addr.sin_port));s->url="http://"+s->host+"/#"+s->token;if(!ocpqr::encode(s->url,matrix))return fail();
 auto ctx=new std::shared_ptr<Session>(s);if(!QueueUserWorkItem(serve,ctx,WT_EXECUTELONGFUNCTION)){delete ctx;return fail();}return s;
}
static void stop(){if(session){session->stop=true;{std::lock_guard<std::mutex> lock(session->mutex);cleanupStagedFiles(*session);}std::lock_guard<std::mutex> lock(session->tunnelMutex);if(session->tunnel)TerminateProcess(session->tunnel,1);}session.reset();matrix={};}
static bool applyChanges(const std::shared_ptr<Session>& s){
 std::vector<Item> changes;{std::lock_guard<std::mutex> lock(s->mutex);if(!s->active()||s->applying)return false;s->applying=true;changes=s->items;}
 bool ok=historyReadable;auto merged=history;for(auto& x:changes){if(!ok||!changed(x))continue;if(x.added){
  if(x.removed){for(const auto& asset:x.assets)if(!asset.filePath.empty())DeleteFileW(asset.filePath.c_str());continue;}
  Clip c;c.source=L"OCP QR";c.captured=x.captured?x.captured:nowStamp();c.title=fromUtf8(x.summary);
  if(x.kind=="Files"&&!x.assets.empty()&&!x.assets.front().filePath.empty())c.parts={uploadFilesPart(x.assets.front().filePath)};
  else if(x.kind=="Text"&&validText(x.value))c.parts={textPart(fromUtf8(x.value))};
  else{ok=false;break;}
  if(any_of(merged.begin(),merged.end(),[&](const Clip& y){return equal(y,c);})) {ok=false;break;}merged.insert(merged.begin(),std::move(c));
 }else{
 auto it=find_if(merged.begin(),merged.end(),[&](const Clip& c){return c.captured==x.captured&&((x.kind=="Text"&&!c.parts.empty()&&c.parts[0].name==L"text"&&utf8(asText(c.parts[0].data))==x.original)||(x.kind!="Text"&&utf8(displayLabel(c))==x.original));});if(it==merged.end()){ok=false;break;}if(x.removed)merged.erase(it);else if(x.kind=="Text"){Clip replacement=*it;replacement.parts={textPart(fromUtf8(x.value))};if(any_of(merged.begin(),merged.end(),[&](const Clip& c){return &c!=&*it&&equal(c,replacement);})){ok=false;break;}*it=std::move(replacement);}}
 }
 if(ok){if(merged.size()>10000)ok=false;else{auto data=encode(merged);ok=data.size()<=cap&&writeEncrypted(path,data);}}
 if(ok){for(auto& x:s->items)if(x.added&&!x.removed)x.added=false;history.swap(merged);refresh();stop();}else{std::lock_guard<std::mutex> lock(s->mutex);s->applying=false;}return ok;
}
static void setLabel(HWND h,int id,const std::wstring& value){auto c=GetDlgItem(h,id);if(c&&input(c)!=value)SetWindowTextW(c,value.c_str());}
static void tick(HWND h){bool active=session&&session->active();if(session&&!active){stop();InvalidateRect(h,nullptr,FALSE);}std::wstring info=local(L"Chưa tạo phiên",L"No active session");size_t n=0;int selectedMode=(int)SendDlgItemMessageW(h,MODE,CB_GETCURSEL,0,0);bool internet=selectedMode==2||(selectedMode==0&&addresses.empty());SetDlgItemTextW(h,CONSENT,internet?local(L"Cho phép kết nối Internet qua HTTPS",L"Allow Internet access over HTTPS"):local(L"Tôi tin cậy mạng này",L"I trust this network"));if(active){std::unique_lock<std::mutex> lock(session->mutex,std::try_to_lock);if(!lock.owns_lock())return;n=pending(*session);auto now=GetTickCount64();auto seconds=(session->expires>now?session->expires-now:0)/1000;info=(session->connected?local(L"Đã kết nối",L"Connected"):local(L"Đang chờ điện thoại",L"Waiting for phone"))+std::wstring(L" · ")+to_wstring(seconds/60)+L":"+(seconds%60<10?L"0":L"")+to_wstring(seconds%60)+local(L" thay đổi",L" changes");if(!session->notice.empty())info+=L" · "+fromUtf8(session->notice);}
 setLabel(h,STATUS,info);EnableWindow(GetDlgItem(h,START),!active&&(internet||!addresses.empty())&&IsDlgButtonChecked(h,CONSENT)==BST_CHECKED);EnableWindow(GetDlgItem(h,STOP),active);EnableWindow(GetDlgItem(h,APPLY),active&&n);for(int id:{MODE,LIST,IP,MINUTES,CONSENT,ALL,NONE})EnableWindow(GetDlgItem(h,id),!active);}
static void paintQR(HDC dc,const RECT& r){if(!session||!session->active())return;std::lock_guard<std::mutex> lock(session->mutex);if(!session->active())return;int unit=min((r.right-r.left)/45,(r.bottom-r.top)/45);if(unit<1)return;int x=r.left+((r.right-r.left)-45*unit)/2,y=r.top+((r.bottom-r.top)-45*unit)/2;solid(dc,{x,y,x+45*unit,y+45*unit},RGB(255,255,255));for(int j=0;j<ocpqr::size;j++)for(int i=0;i<ocpqr::size;i++)if(matrix[j][i]==1)solid(dc,{x+(i+4)*unit,y+(j+4)*unit,x+(i+5)*unit,y+(j+5)*unit},RGB(0,0,0));}
static LRESULT CALLBACK proc(HWND h,UINT m,WPARAM w,LPARAM l){switch(m){
 case WM_CREATE:{applyBorderless(h);applyWindowChrome(h);sb(h,CLOSE,tr(L"Close"),640,9,75,30);sl(h,local(L"Chọn nội dung để chia sẻ (tối đa 500 mục gần đây)",L"Select clipboard content (latest 500 items)"),16,58,400,38);auto list=themedChild(h,L"LISTBOX",L"",LBS_EXTENDEDSEL|LBS_NOTIFY|LBS_NOINTEGRALHEIGHT|WS_VSCROLL|WS_TABSTOP,LIST,16,96,346,208);candidates.clear();for(const auto& c:history){if(candidates.size()>=500)break;Item item;item.captured=c.captured;item.kind=kindName(c);item.source=utf8(c.source);item.summary=utf8(displayLabel(c));item.assets=assetsFor(c);if(item.kind=="Text"){item.original=utf8(asText(c.parts.front().data));item.value=item.original;item.editable=validText(item.value);}else{item.original=item.summary;item.value="";item.editable=false;}if(item.summary.empty())item.summary=item.kind;candidates.push_back(std::move(item));auto line=displayLabel(c);for(auto& ch:line)if(ch==L'\r'||ch==L'\n'||ch==L'\t')ch=L' ';if(line.size()>125)line.resize(125);SendMessageW(list,LB_ADDSTRING,0,(LPARAM)line.c_str());}
 sb(h,ALL,local(L"Chọn tất cả",L"Select all"),16,310,167);sb(h,NONE,local(L"Bỏ chọn",L"Clear selection"),191,310,171);sl(h,local(L"Chọn nội bộ hoặc Internet HTTPS",L"Choose Local or Internet HTTPS"),16,353,346,27);
 auto mode=themedChild(h,L"COMBOBOX",L"",CBS_DROPDOWNLIST|WS_TABSTOP,MODE,16,386,165,120);for(auto v:{local(L"Auto",L"Auto"),local(L"Nội bộ",L"Local"),local(L"Internet",L"Internet")})SendMessageW(mode,CB_ADDSTRING,0,(LPARAM)v);SendMessageW(mode,CB_SETCURSEL,0,0);
 auto ip=themedChild(h,L"COMBOBOX",L"",CBS_DROPDOWNLIST|WS_VSCROLL|WS_TABSTOP,IP,191,386,171,140);addresses=localAddresses();for(auto& a:addresses){auto v=fromUtf8(a);SendMessageW(ip,CB_ADDSTRING,0,(LPARAM)v.c_str());}if(!addresses.empty())SendMessageW(ip,CB_SETCURSEL,0,0);
 auto duration=themedChild(h,L"COMBOBOX",L"",CBS_DROPDOWNLIST|WS_TABSTOP,MINUTES,16,423,165,120);for(auto v:{L"5 min",L"15 min",L"30 min"})SendMessageW(duration,CB_ADDSTRING,0,(LPARAM)v);SendMessageW(duration,CB_SETCURSEL,0,0);
 themedChild(h,L"BUTTON",local(L"Tôi tin cậy mạng này",L"I trust this network"),BS_AUTOCHECKBOX|WS_TABSTOP,CONSENT,16,460,346,30);sb(h,START,local(L"Tạo mã QR",L"Create QR"),16,497,346);sb(h,PAIR,local(L"Ghép đôi máy / đồng bộ LAN",L"Pair computers / LAN sync"),16,538,346);
 sl(h,local(L"Quét QR bằng camera điện thoại",L"Scan QR with phone camera"),385,58,322,26);sl(h,local(L"Văn bản, ảnh PNG và tệp có thể xem/tải; thay đổi chỉ lưu sau xác nhận trên Windows.",L"Text, PNG images and files can be viewed/downloaded; changes are saved only after Windows confirmation."),385,397,322,52);
 themedChild(h,L"STATIC",L"",SS_LEFT,STATUS,385,450,322,45);sb(h,STOP,local(L"Dừng phiên",L"End session"),385,497,156);sb(h,APPLY,local(L"Áp dụng & lưu",L"Apply & save"),549,497,158);SetTimer(h,1,500,nullptr);tick(h);return 0;}
 case WM_NCCALCSIZE:case WM_NCPAINT:return 0;case WM_NCACTIVATE:return TRUE;case WM_NCHITTEST:return borderHit(h,l,47);
 case WM_ERASEBKGND:return 1;
 case WM_PAINT:{PAINTSTRUCT ps;auto dc=BeginPaint(h,&ps);RECT r;GetClientRect(h,&r);utilityHeader(h,dc,r,local(L"Quản lý clipboard qua QR",L"Phone clipboard manager"),17);rounded(dc,{385,92,707,389},panelColor(),14);if(session&&session->active()&&(!session->internet||session->url.find("127.0.0.1")==std::string::npos))paintQR(dc,{390,97,702,384});else{textAt(dc,{403,175,689,225},session&&session->active()?local(L"Đang tạo link HTTPS…",L"Preparing HTTPS link…"):local(L"QR riêng tư",L"Private QR"),titleFont,muted(),DT_CENTER|DT_VCENTER|DT_SINGLELINE);textAt(dc,{403,225,689,250},local(L"Chọn mạng rồi tạo phiên",L"Choose network, then create a session"),smallFont,muted(),DT_CENTER|DT_VCENTER|DT_SINGLELINE);}EndPaint(h,&ps);return 0;}
 case WM_DRAWITEM:{auto d=(DRAWITEMSTRUCT*)l;buttonFace(d,input(d->hwndItem),0,false,d->CtlID==START||d->CtlID==APPLY,baseColor(),inkColor(),selectedColor());return TRUE;}
 case WM_CTLCOLORBTN:case WM_CTLCOLORSTATIC:case WM_CTLCOLORLISTBOX:{auto dc=(HDC)w;bool list=m==WM_CTLCOLORLISTBOX;SetTextColor(dc,inkColor());SetBkColor(dc,list?panelColor():baseColor());return (LRESULT)(list?panelBrush:baseBrush);}
 case WM_TIMER:tick(h);return 0;case WM_APP+40:InvalidateRect(h,nullptr,FALSE);return 0;
 case WM_COMMAND:{int id=LOWORD(w);if(id==MODE&&HIWORD(w)==CBN_SELCHANGE){tick(h);return 0;}if(id==CONSENT){tick(h);return 0;}if(id==PAIR){openLAN();return 0;}if(id==ALL||id==NONE){SendDlgItemMessageW(h,LIST,LB_SETSEL,id==ALL,-1);return 0;}if(id==CLOSE){SendMessageW(h,WM_CLOSE,0,0);return 0;}if(id==STOP){stop();tick(h);InvalidateRect(h,nullptr,FALSE);return 0;}if(id==START&&!session&&IsDlgButtonChecked(h,CONSENT)==BST_CHECKED){int selectedMode=(int)SendDlgItemMessageW(h,MODE,CB_GETCURSEL,0,0);bool internet=selectedMode==2||(selectedMode==0&&addresses.empty());int index=(int)SendDlgItemMessageW(h,IP,CB_GETCURSEL,0,0),d=(int)SendDlgItemMessageW(h,MINUTES,CB_GETCURSEL,0,0);if(!internet&&(index<0||index>=(int)addresses.size()))return 0;if(internet&&MessageBoxW(h,local(L"Tạo phiên chia sẻ qua Cloudflare HTTPS? Không gửi mã QR cho người không tin cậy.",L"Create a Cloudflare HTTPS sharing session? Never share the QR with untrusted people."),L"OCP",MB_YESNO|MB_ICONWARNING)!=IDYES)return 0;std::vector<Item> selected;size_t bytes=0;for(size_t i=0;i<candidates.size();i++)if(SendDlgItemMessageW(h,LIST,LB_GETSEL,i,0)>0){selected.push_back(candidates[i]);bytes+=candidates[i].original.size()+candidates[i].value.size();}if(selected.size()>maxItems||bytes>maxTotal){MessageBoxW(h,local(L"Chọn tối đa 500 mục và 32 MiB dữ liệu phiên.",L"Select at most 500 items and 32 MiB of session data."),L"OCP",MB_OK);return 0;}session=start(internet?"127.0.0.1":addresses[index],d==2?30:d==1?15:5,std::move(selected),internet);if(session){session->internet=internet;if(internet){matrix={};launchTunnel(session);}}else MessageBoxW(h,local(L"Không mở được phiên QR. Kiểm tra mạng / firewall.",L"QR session could not start. Check network / firewall."),L"OCP",MB_OK|MB_ICONWARNING);tick(h);InvalidateRect(h,nullptr,FALSE);return 0;}if(id==APPLY&&session){if(MessageBoxW(h,local(L"Lưu các thay đổi từ điện thoại vào lịch sử và đóng phiên?",L"Save phone changes to history and close the session?"),L"OCP",MB_YESNO|MB_ICONQUESTION)!=IDYES)return 0;auto s=session;if(!applyChanges(s))MessageBoxW(h,local(L"Chưa lưu: nội dung đã thay đổi, trùng hoặc vượt giới hạn.",L"Not saved: content changed, duplicates or limits."),L"OCP",MB_OK|MB_ICONWARNING);else DestroyWindow(h);return 0;}break;}
 case WM_CLOSE:if(session){size_t n;{std::lock_guard<std::mutex> lock(session->mutex);n=pending(*session);}if(n&&MessageBoxW(h,local(L"Bỏ các thay đổi chưa lưu và đóng phiên?",L"Discard unsaved changes and end the session?"),L"OCP",MB_YESNO|MB_ICONQUESTION)!=IDYES)return 0;}DestroyWindow(h);return 0;
 case WM_DESTROY:KillTimer(h,1);stop();dialog=nullptr;candidates.clear();addresses.clear();return 0;
 }return DefWindowProcW(h,m,w,l);}
static void open(){if(dialog){ShowWindow(dialog,SW_SHOW);SetForegroundWindow(dialog);return;}WNDCLASSW c{};c.lpfnWndProc=proc;c.hInstance=GetModuleHandleW(nullptr);c.lpszClassName=L"OCPPhoneManager";c.hCursor=LoadCursorW(nullptr,IDC_ARROW);RegisterClassW(&c);dialog=CreateWindowExW(WS_EX_TOOLWINDOW,c.lpszClassName,L"OCP QR",WS_POPUP|WS_SYSMENU|WS_CLIPCHILDREN,CW_USEDEFAULT,CW_USEDEFAULT,730,610,window,nullptr,c.hInstance,nullptr);if(dialog)ShowWindow(dialog,SW_SHOW);}
static bool socketTest(){
 auto s=start("127.0.0.1",1,{},true);if(!s)return false;
 auto finish=[&](){
  s->stop=true;
  SOCKET listener=s->listener;s->listener=INVALID_SOCKET;
  if(listener!=INVALID_SOCKET){shutdown(listener,SD_BOTH);closesocket(listener);}
 };
 auto request=[&](std::string method,std::string path,std::string auth,std::string body){
  std::string out;SOCKET c=socket(AF_INET,SOCK_STREAM,IPPROTO_TCP);if(c==INVALID_SOCKET)return out;
  auto closeClient=[&](){shutdown(c,SD_BOTH);closesocket(c);};
  u_long nonBlocking=1;if(ioctlsocket(c,FIONBIO,&nonBlocking)!=0){closeClient();return out;}
  sockaddr_in a{};a.sin_family=AF_INET;a.sin_addr.s_addr=htonl(INADDR_LOOPBACK);a.sin_port=htons((u_short)std::stoi(s->host.substr(s->host.find(':')+1)));
  ULONGLONG deadline=GetTickCount64()+3000;
  int rc=connect(c,(sockaddr*)&a,sizeof(a));
  if(rc!=0){
   int e=WSAGetLastError();if(e!=WSAEWOULDBLOCK&&e!=WSAEINPROGRESS&&e!=WSAEALREADY){closeClient();return out;}
   while(GetTickCount64()<deadline){
    fd_set writable;FD_ZERO(&writable);FD_SET(c,&writable);timeval wait{0,100000};
    int ready=select(0,nullptr,&writable,nullptr,&wait);if(ready<0){closeClient();return out;}if(!ready)continue;
    int error=0;int size=sizeof(error);getsockopt(c,SOL_SOCKET,SO_ERROR,(char*)&error,&size);
    if(error!=0){closeClient();return out;}break;
   }
   if(GetTickCount64()>=deadline){closeClient();return out;}
  }
  std::string req=method+" "+path+" HTTP/1.1\r\nHost: "+s->host+"\r\nAuthorization: "+auth+"\r\nContent-Length: "+to_string(body.size())+"\r\nConnection: close\r\n\r\n"+body;
  size_t off=0;
  while(off<req.size()&&GetTickCount64()<deadline){
   int n=send(c,req.data()+off,(int)min(size_t(32768),req.size()-off),0);
   if(n>0){off+=n;continue;}
   int e=WSAGetLastError();if(e!=WSAEWOULDBLOCK&&e!=WSAEINPROGRESS){closeClient();return out;}
   fd_set writable;FD_ZERO(&writable);FD_SET(c,&writable);timeval wait{0,100000};if(select(0,nullptr,&writable,nullptr,&wait)<0)break;
  }
  while(off==req.size()&&GetTickCount64()<deadline){
   fd_set readable;FD_ZERO(&readable);FD_SET(c,&readable);timeval wait{0,100000};
   int ready=select(0,&readable,nullptr,nullptr,&wait);if(ready<0)break;if(!ready)continue;
   char buf[4096];int n=recv(c,buf,sizeof(buf),0);if(n<=0)break;out.append(buf,n);
  }
  closeClient();return out;
 };
 auto a=request("GET","/items","wrong","");auto b=request("POST","/add","Bearer "+s->token,"test payload");auto c=request("GET","/items","Bearer "+s->token,"");
 bool ok=a.find("HTTP/1.1 401")==0&&b.find("HTTP/1.1 200")==0&&c.find("test payload")!=std::string::npos;finish();return ok;
}
static bool selfTest(){Session s;s.host="192.168.1.1:1234";s.token=std::string(64,'a');s.expires=GetTickCount64()+30000;Request r;r.method="GET";r.path="/items";r.host=s.host;r.auth="Bearer "+s.token;std::string result;if(route(s,r,result)!=200||result!="[]")return false;r.auth="bad";if(route(s,r,result)!=401)return false;r.auth="Bearer "+s.token;r.method="POST";r.path="/add";r.body="hello";if(route(s,r,result)!=200||pending(s)!=1)return false;r.path="/edit/0";r.body="updated";if(route(s,r,result)!=200||s.items[0].value!="updated")return false;r.path="/delete/0";r.body="";if(route(s,r,result)!=200||pending(s)!=0)return false;size_t length=0;Request parsed;if(parseHead("POST /add HTTP/1.1\r\nHost: h\r\nContent-Length: 1\r\nContent-Length: 2",parsed,length))return false;if(parseHead("POST /add HTTP/1.1\r\nHost: h\r\nTransfer-Encoding: chunked",parsed,length))return false;ocpqr::Matrix qr{};return ocpqr::encode("https://example.test/#"+s.token,qr)&&!ocpqr::encode(std::string(107,'x'),qr)&&socketTest();}
}
