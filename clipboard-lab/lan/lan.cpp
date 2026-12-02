#include "lan.h"
#ifdef _WIN32
#ifndef NOMINMAX
#define NOMINMAX
#endif
#ifndef _WIN32_WINNT
#define _WIN32_WINNT 0x0601
#endif
#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>
using Sock=SOCKET;
static constexpr Sock bad=INVALID_SOCKET;
static void closeSock(Sock s){if(s!=bad)closesocket(s);}
static bool nonblock(Sock s){u_long v=1;return ioctlsocket(s,FIONBIO,&v)==0;}
#else
#include <sys/socket.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <arpa/inet.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/sysctl.h>
#include <errno.h>
using Sock=int;
static constexpr Sock bad=-1;
static void closeSock(Sock s){if(s!=bad)close(s);}
static bool nonblock(Sock s){int v=fcntl(s,F_GETFL,0);int one=1;setsockopt(s,SOL_SOCKET,SO_NOSIGPIPE,&one,sizeof(one));return v>=0&&fcntl(s,F_SETFL,v|O_NONBLOCK)==0;}
#endif
#include <atomic>
#include <chrono>
#include <thread>
#include <mutex>
#include <vector>
#include <string>
#include <set>
#include <deque>
#include <cstring>
#include <algorithm>
#include <cstdio>
using B=std::vector<uint8_t>;using Clock=std::chrono::steady_clock;using namespace std::chrono_literals;
namespace {
constexpr int UDP=43871,TCP=43872,MAX=4*1024*1024,MAX_ATTEMPTS=3;
constexpr char query[]="OCP-LAN-1?",reply[]="OCP-LAN-1!";
enum {Idle,Hosting,Scanning,Found,Connecting,HostCode,EnterCode,Approve,Exchanging,Done,Failed};
struct Session{
 std::mutex mu;std::thread worker;std::atomic<bool> cancel{false};
 int state=Idle,attempts=0;Clock::time_point expires{};std::string info,code,input;bool approved=false;B received,trust;
 ~Session(){cancel=true;if(worker.joinable())worker.join();}
} S;
struct Socket{Sock s=bad;explicit Socket(Sock a=bad):s(a){}~Socket(){closeSock(s);}Socket(const Socket&)=delete;};
struct Key{void* p=nullptr;~Key(){if(p)ocp_crypto_free(p);}};
using Deadline=Clock::time_point;
static void expiry(Deadline d){std::lock_guard<std::mutex> g(S.mu);S.expires=d;}
static bool alive(Deadline d){return !S.cancel&&Clock::now()<d;}
static void state(int n,const std::string& t="",const std::string& c=""){std::lock_guard<std::mutex> g(S.mu);S.state=n;S.info=t;S.code=c;S.input.clear();S.approved=false;}
static bool local(uint32_t net){uint32_t v=ntohl(net);return (v>>24)==10||(v>>20)==0xac1||(v>>16)==0xc0a8||(v>>16)==0xa9fe||(v>>24)==127;}
static sockaddr_in address(uint32_t net,int port){sockaddr_in a{};a.sin_family=AF_INET;a.sin_addr.s_addr=net;a.sin_port=htons(port);return a;}
static bool initNet(){
#ifdef _WIN32
 static bool ok=[](){WSADATA w{};return WSAStartup(MAKEWORD(2,2),&w)==0;}();return ok;
#else
 return true;
#endif
}
static bool ready(Sock s,bool write,Deadline d){while(alive(d)){fd_set f;FD_ZERO(&f);FD_SET(s,&f);timeval t{0,100000};int n=select((int)(s+1),write?nullptr:&f,write?&f:nullptr,nullptr,&t);if(n>0)return true;if(n<0)return false;}return false;}
static bool transfer(Sock s,uint8_t* p,int n,bool write,Deadline d){while(n>0&&ready(s,write,d)){int k=write?send(s,(const char*)p,n,0):recv(s,(char*)p,n,0);if(k<=0)return false;p+=k;n-=k;}return n==0;}
static bool tx(Sock s,B b,Deadline d){return transfer(s,b.data(),(int)b.size(),true,d);}
static bool rx(Sock s,B& b,int n,Deadline d){b.resize(n);return transfer(s,b.data(),n,false,d);}
static B cat(B a,const B& b){a.insert(a.end(),b.begin(),b.end());return a;}
static B literal(const char* s){return B(s,s+strlen(s));}
static B hash(const B& b){B o(32);if(!ocp_crypto_hash(b.data(),(int)b.size(),o.data()))return {};return o;}
static B derive(const B& secret,const B& transcript,const char* label){return hash(cat(cat(cat(literal("OCP-LAN-v1/"),literal(label)),secret),transcript));}
static bool equal(const B& a,const B& b){if(a.size()!=b.size())return false;uint8_t x=0;for(size_t i=0;i<a.size();i++)x|=a[i]^b[i];return x==0;}
static B commitment(const B& reveal,bool host){return hash(cat(literal(host?"OCP-LAN-v1/host":"OCP-LAN-v1/client"),reveal));}
static bool frameSend(Sock s,const B& key,const B& plain,Deadline d){if(key.size()!=32||plain.empty()||plain.size()>MAX)return false;B out(plain.size()+32);int n=ocp_crypto_box(1,key.data(),plain.data(),(int)plain.size(),out.data(),(int)out.size());if(n<=0||n>(int)out.size())return false;out.resize(n);uint32_t len=htonl((uint32_t)n);return tx(s,B((uint8_t*)&len,(uint8_t*)&len+4),d)&&tx(s,out,d);}
static bool frameRecv(Sock s,const B& key,B& plain,int cap,Deadline d){B len,enc;if(key.size()!=32||!rx(s,len,4,d))return false;uint32_t n;memcpy(&n,len.data(),4);n=ntohl(n);if(n<=32||n>(uint32_t)(cap+32)||!rx(s,enc,(int)n,d))return false;plain.resize(n-32);int got=ocp_crypto_box(0,key.data(),enc.data(),(int)enc.size(),plain.data(),(int)plain.size());if(got<=0||got>(int)plain.size())return false;plain.resize(got);return true;}
static std::string waitInput(Deadline d){while(alive(d)){ {std::lock_guard<std::mutex> g(S.mu);if(!S.input.empty()){auto x=S.input;S.input.clear();return x;}}std::this_thread::sleep_for(80ms);}return "";}
static bool waitApprove(Deadline d){while(alive(d)){ {std::lock_guard<std::mutex> g(S.mu);if(S.approved)return true;}std::this_thread::sleep_for(80ms);}return false;}
static bool session(Sock s,bool host,const B& payload,Deadline d){
 // Commit both ephemeral public keys and nonces before revealing either.
 Key key;B self(97);key.p=ocp_crypto_generate(self.data());if(!key.p||!ocp_crypto_random(self.data()+65,32))return false;
 B own=commitment(self,host),peer,other;
 Deadline hello=std::min(d,Clock::now()+8s);
 if(own.size()!=32||!tx(s,own,hello)||!rx(s,peer,32,hello)||!tx(s,self,hello)||!rx(s,other,97,hello)||!equal(peer,commitment(other,!host)))return false;
 B secret(32);if(!ocp_crypto_derive(key.p,other.data(),secret.data()))return false;
 B transcript=hash(host?cat(self,other):cat(other,self));
 if(transcript.size()!=32)return false;
 B sas=derive(secret,transcript,"sas"),hk=derive(secret,transcript,"host-to-client"),ck=derive(secret,transcript,"client-to-host"),trust=derive(secret,transcript,"persistent-trust-v2");
 std::fill(secret.begin(),secret.end(),0);if(sas.size()!=32||hk.size()!=32||ck.size()!=32||trust.size()!=32)return false;
 uint32_t v=(uint32_t(sas[0])<<24)|(uint32_t(sas[1])<<16)|(uint32_t(sas[2])<<8)|sas[3];char code[7];snprintf(code,sizeof(code),"%06u",(unsigned)(v%1000000));
 B p;
 if(host){
  state(HostCode,"",code);
  if(!frameRecv(s,ck,p,1,d)||!equal(p,literal("C")))return false;
  state(Approve,"",code);if(!waitApprove(d))return false;
  if(!frameSend(s,hk,literal("H"),d))return false;
 }else{
  state(EnterCode);
  bool correct=false;
  for(int i=0;i<MAX_ATTEMPTS&&alive(d);i++){auto entered=waitInput(d);if(entered.empty())return false;if(entered==code){correct=true;break;}state(EnterCode,std::to_string(MAX_ATTEMPTS-i-1));}
  if(!correct||!frameSend(s,ck,literal("C"),d)||!frameRecv(s,hk,p,1,d)||!equal(p,literal("H")))return false;
 }
 state(Exchanging);B outgoing=cat(literal(host?"S":"R"),payload);
 if(host){if(!frameSend(s,hk,outgoing,d)||!frameRecv(s,ck,p,MAX,d)||p[0]!='R')return false;}
 else{if(!frameRecv(s,hk,p,MAX,d)||p[0]!='S'||!frameSend(s,ck,outgoing,d))return false;}
 {std::lock_guard<std::mutex> g(S.mu);S.received.assign(p.begin()+1,p.end());S.trust= B{uint8_t(host?1:2)};S.trust.insert(S.trust.end(),trust.begin(),trust.end());S.state=Done;S.code.clear();S.info.clear();}
 return true;
}
static bool bindSock(Sock s,int port){auto a=address(htonl(INADDR_ANY),port);return bind(s,(sockaddr*)&a,sizeof(a))==0&&nonblock(s);}
static void hostWorker(B payload){
 if(!initNet()){state(Failed,"network initialization");return;}
 Socket tcp(socket(AF_INET,SOCK_STREAM,IPPROTO_TCP)),udp(socket(AF_INET,SOCK_DGRAM,IPPROTO_UDP));
 if(tcp.s==bad||udp.s==bad||!bindSock(tcp.s,TCP)||listen(tcp.s,1)!=0||!bindSock(udp.s,UDP)){state(Failed,"LAN port busy or blocked");return;}
 Deadline end=Clock::now()+120s;expiry(end);
 for(int i=0;i<MAX_ATTEMPTS&&alive(end);){
  state(Hosting,std::to_string(MAX_ATTEMPTS-i));
  while(alive(end)){
   fd_set f;FD_ZERO(&f);FD_SET(tcp.s,&f);FD_SET(udp.s,&f);timeval t{0,100000};int n=select((int)(std::max(tcp.s,udp.s)+1),&f,nullptr,nullptr,&t);if(n<0){state(Failed,"network error");return;}if(n==0)continue;
   if(FD_ISSET(udp.s,&f)){char msg[64]{};sockaddr_in a{};
#ifdef _WIN32
    int size=sizeof(a);
#else
    socklen_t size=sizeof(a);
#endif
    int got=recvfrom(udp.s,msg,sizeof(msg),0,(sockaddr*)&a,&size);
    if(got==(int)strlen(query)&&memcmp(msg,query,got)==0&&local(a.sin_addr.s_addr))sendto(udp.s,reply,(int)strlen(reply),0,(sockaddr*)&a,size);
   }
   if(FD_ISSET(tcp.s,&f)){sockaddr_in a{};
#ifdef _WIN32
    int size=sizeof(a);
#else
    socklen_t size=sizeof(a);
#endif
    Socket client(accept(tcp.s,(sockaddr*)&a,&size));if(client.s==bad)continue;
    if(!local(a.sin_addr.s_addr)||!nonblock(client.s))continue;
    i++;if(session(client.s,true,payload,end))return;break;
   }
  }
 }
 if(!S.cancel)state(Failed,"expired or 3 attempts used");
}
static void scanWorker(){
 if(!initNet()){state(Failed,"network initialization");return;}
 Socket udp(socket(AF_INET,SOCK_DGRAM,IPPROTO_UDP));if(udp.s==bad||!bindSock(udp.s,0)){state(Failed,"scan unavailable");return;}
 int yes=1;setsockopt(udp.s,SOL_SOCKET,SO_BROADCAST,(const char*)&yes,sizeof(yes));
 auto dest=address(htonl(INADDR_BROADCAST),UDP);std::set<std::string> peers;Deadline end=Clock::now()+3s;
 for(int i=0;i<3&&alive(end);i++){
  sendto(udp.s,query,(int)strlen(query),0,(sockaddr*)&dest,sizeof(dest));Deadline slice=std::min(end,Clock::now()+1s);
  while(ready(udp.s,false,slice)){char msg[64]{};sockaddr_in a{};
#ifdef _WIN32
   int size=sizeof(a);
#else
   socklen_t size=sizeof(a);
#endif
   int n=recvfrom(udp.s,msg,sizeof(msg),0,(sockaddr*)&a,&size);if(n==(int)strlen(reply)&&memcmp(msg,reply,n)==0&&local(a.sin_addr.s_addr)&&peers.size()<32){char ip[INET_ADDRSTRLEN]{};if(inet_ntop(AF_INET,&a.sin_addr,ip,sizeof(ip)))peers.insert(ip);}
  }
 }
 std::string list;for(auto& x:peers){if(!list.empty())list+="\n";list+=x;}if(!S.cancel)state(Found,list);
}
static void clientWorker(std::string ip,B payload){
 if(!initNet()){state(Failed,"network initialization");return;}sockaddr_in dest=address(0,TCP);
 if(inet_pton(AF_INET,ip.c_str(),&dest.sin_addr)!=1||!local(dest.sin_addr.s_addr)){state(Failed,"private IPv4 required");return;}
 Socket s(socket(AF_INET,SOCK_STREAM,IPPROTO_TCP));if(s.s==bad||!nonblock(s.s)){state(Failed,"network error");return;}
 Deadline d=Clock::now()+120s;expiry(d);
 if(connect(s.s,(sockaddr*)&dest,sizeof(dest))!=0){
  if(!ready(s.s,true,Clock::now()+5s)){state(Failed,"connection unavailable");return;}
  int error=0;
#ifdef _WIN32
  int len=sizeof(error);
#else
  socklen_t len=sizeof(error);
#endif
  if(getsockopt(s.s,SOL_SOCKET,SO_ERROR,(char*)&error,&len)!=0||error){state(Failed,"connection unavailable");return;}
 }
 if(!session(s.s,false,payload,d)&&!S.cancel)state(Failed,"wrong code, denied, disconnected or expired");
}
static bool payloadOK(const uint8_t* p,int n){return n>=0&&n<MAX&&(n==0||p);}
static B payloadCopy(const uint8_t* p,int n){return n?B(p,p+n):B{};}
static int output(const std::string& s,char* out,int cap){if(!out||cap<=0)return 0;int n=std::min((int)s.size(),cap-1);memcpy(out,s.data(),n);out[n]=0;return n;}
}
extern "C" void ocp_lan_stop(){S.cancel=true;if(S.worker.joinable())S.worker.join();{std::lock_guard<std::mutex> g(S.mu);S.state=Idle;S.expires={};S.info.clear();S.code.clear();S.input.clear();S.approved=false;S.received.clear();std::fill(S.trust.begin(),S.trust.end(),0);S.trust.clear();}S.cancel=false;}
extern "C" int ocp_lan_host(const uint8_t* p,int n){if(!payloadOK(p,n))return 0;ocp_lan_stop();state(Hosting);S.worker=std::thread(hostWorker,payloadCopy(p,n));return 1;}
extern "C" int ocp_lan_scan(){ocp_lan_stop();state(Scanning);S.worker=std::thread(scanWorker);return 1;}
extern "C" int ocp_lan_connect(const char* ip,const uint8_t* p,int n){if(!ip||strlen(ip)>15||!payloadOK(p,n))return 0;ocp_lan_stop();state(Connecting);S.worker=std::thread(clientWorker,std::string(ip),payloadCopy(p,n));return 1;}
extern "C" int ocp_lan_state(){std::lock_guard<std::mutex> g(S.mu);return S.state;}
extern "C" int ocp_lan_text(char* p,int n){std::lock_guard<std::mutex> g(S.mu);return output(S.info,p,n);}
extern "C" int ocp_lan_code(char* p,int n){std::lock_guard<std::mutex> g(S.mu);return output(S.code,p,n);}
extern "C" int ocp_lan_submit(const char* p){if(!p||strlen(p)!=6)return 0;for(int i=0;i<6;i++)if(p[i]<'0'||p[i]>'9')return 0;std::lock_guard<std::mutex> g(S.mu);if(S.state!=EnterCode||!S.input.empty())return 0;S.input=p;return 1;}
extern "C" int ocp_lan_approve(){std::lock_guard<std::mutex> g(S.mu);if(S.state!=Approve)return 0;S.approved=true;return 1;}
extern "C" int ocp_lan_take(uint8_t* p,int n){std::lock_guard<std::mutex> g(S.mu);if(S.state!=Done)return -1;if(!p)return (int)S.received.size();if(n<(int)S.received.size())return -1;int k=(int)S.received.size();if(k)memcpy(p,S.received.data(),k);S.received.clear();std::fill(S.trust.begin(),S.trust.end(),0);S.trust.clear();S.state=Idle;return k;}

extern "C" int ocp_lan_remaining(){std::lock_guard<std::mutex> g(S.mu);auto d=std::chrono::duration_cast<std::chrono::milliseconds>(S.expires-Clock::now()).count();return (int)std::max<int64_t>(0,(d+999)/1000);}
extern "C" int ocp_lan_selftest(){
 // Real native crypto primitives and protocol packet authentication; no UI or user data.
 Key a,b;B ap(97),bp(97),as(32),bs(32);
 a.p=ocp_crypto_generate(ap.data());b.p=ocp_crypto_generate(bp.data());
 if(!a.p||!b.p||!ocp_crypto_random(ap.data()+65,32)||!ocp_crypto_random(bp.data()+65,32))return 1;
 if(!ocp_crypto_derive(a.p,bp.data(),as.data())||!ocp_crypto_derive(b.p,ap.data(),bs.data())||!equal(as,bs))return 2;
 B transcript=hash(cat(ap,bp)),ak=derive(as,transcript,"host-to-client"),bk=derive(bs,transcript,"host-to-client");
 B ck=derive(bs,transcript,"client-to-host");if(ak.size()!=32||!equal(ak,bk)||equal(ak,ck))return 3;
 if(equal(commitment(ap,true),commitment(ap,false)))return 4;
 B plain=literal("OCP synthetic CI"),out(plain.size()+32),decoded(plain.size());
 int n=ocp_crypto_box(1,ak.data(),plain.data(),(int)plain.size(),out.data(),(int)out.size());
 if(n!=(int)out.size()||ocp_crypto_box(0,bk.data(),out.data(),n,decoded.data(),(int)decoded.size())!=(int)plain.size()||!equal(plain,decoded))return 5;
 if(ocp_crypto_box(0,ck.data(),out.data(),n,decoded.data(),(int)decoded.size())!=0)return 6;
 out.back()^=1;if(ocp_crypto_box(0,bk.data(),out.data(),n,decoded.data(),(int)decoded.size())!=0)return 7;
 return 0;
}

extern "C" int ocp_lan_trust(uint8_t* out,int cap){
 std::lock_guard<std::mutex> g(S.mu);if(S.state!=Done||S.trust.size()!=33||!out||cap<33)return 0;
 memcpy(out,S.trust.data(),33);return 33;
}
namespace {
// Persistent link is separate from the short pairing session. Only a previously
// confirmed 256-bit trust secret can authenticate discovery and reconnect.
constexpr int LIVE_UDP=43873,LIVE_TCP=43874,LIVE_QUEUE=16,MiB=1024*1024;
static int localMediaLimit(){
 uint64_t ram=0;
#ifdef _WIN32
 MEMORYSTATUSEX m{};m.dwLength=sizeof(m);if(GlobalMemoryStatusEx(&m))ram=m.ullTotalPhys;
#else
 size_t n=sizeof(ram);sysctlbyname("hw.memsize",&ram,&n,nullptr,0);
#endif
 const uint64_t ceiling=uint64_t(sizeof(void*)==4?64:1024)*MiB;
 return int(std::min(ceiling,std::max(uint64_t(20)*MiB,ram/16)));
}
static int wireLimit(){return localMediaLimit()+65536;}
struct LiveState{
 std::mutex mu;std::thread worker;std::atomic<bool> stop{false};
 std::atomic<int> status{0},peerMedia{0};bool paused=false;std::deque<B> outgoing,incoming,seen;
 ~LiveState(){stop=true;if(worker.joinable())worker.join();}
} L;
static bool liveAlive(Deadline d){return !L.stop&&Clock::now()<d;}
static bool liveReady(Sock s,bool wr,Deadline d){while(liveAlive(d)){fd_set f;FD_ZERO(&f);FD_SET(s,&f);timeval t{0,100000};int n=select((int)(s+1),wr?nullptr:&f,wr?&f:nullptr,nullptr,&t);if(n>0)return true;if(n<0)return false;}return false;}
static bool liveTransfer(Sock s,uint8_t* p,int n,bool wr,Deadline d){while(n>0&&liveReady(s,wr,std::min(d,Clock::now()+10s))){int k=wr?send(s,(const char*)p,n,0):recv(s,(char*)p,n,0);if(k<=0)return false;p+=k;n-=k;}return n==0;}
static bool liveRawSend(Sock s,const B& b,Deadline d){return liveTransfer(s,const_cast<uint8_t*>(b.data()),(int)b.size(),true,d);}
static bool liveRawRecv(Sock s,B& b,int n,Deadline d){b.resize(n);return liveTransfer(s,b.data(),n,false,d);}
static B liveKey(const B& key,const B& nonce,const char* label){return derive(key,nonce,label);}
static bool liveSend(Sock s,const B& k,const B& p,Deadline d){
 if(k.size()!=32||p.empty()||p.size()>wireLimit()+32)return false;B enc(p.size()+32);
 int n=ocp_crypto_box(1,k.data(),p.data(),(int)p.size(),enc.data(),(int)enc.size());if(n!=(int)enc.size())return false;
 uint32_t size=htonl(n);return liveRawSend(s,B((uint8_t*)&size,(uint8_t*)&size+4),d)&&liveRawSend(s,enc,d);
}
static bool liveRecv(Sock s,const B& k,B& p,Deadline d,int maxPlain=0){
 B b;if(k.size()!=32||!liveRawRecv(s,b,4,d))return false;uint32_t n;memcpy(&n,b.data(),4);n=ntohl(n);if(n<=32||n>uint32_t((maxPlain?maxPlain:wireLimit()+32)+32)||!liveRawRecv(s,b,n,d))return false;
 p.resize(n-32);return ocp_crypto_box(0,k.data(),b.data(),(int)b.size(),p.data(),(int)p.size())==(int)p.size();
}
static B seqFrame(uint8_t kind,uint64_t seq,const B& data={}){B p{kind};for(int i=7;i>=0;--i)p.push_back(uint8_t(seq>>(i*8)));return cat(p,data);}
static bool seqOK(const B& p,uint8_t kind,uint64_t seq){if(p.size()<9)return false;return equal(B(p.begin(),p.begin()+9),seqFrame(kind,seq));}
static B nextLive(){std::lock_guard<std::mutex> g(L.mu);return L.paused||L.outgoing.empty()?B{}:L.outgoing.front();}
static void ackLive(const B& b){if(b.empty())return;std::lock_guard<std::mutex> g(L.mu);if(!L.outgoing.empty()&&L.outgoing.front()==b)L.outgoing.pop_front();}
static bool acceptLive(const B& p){
 if(p.empty())return true;if(p.size()<=16||p.size()>wireLimit()+16)return false;
 B id(p.begin(),p.begin()+16);std::lock_guard<std::mutex> g(L.mu);
 if(L.paused)return true;
 for(const auto& x:L.seen)if(equal(x,id))return true;
 size_t used=0;for(const auto& b:L.incoming)used+=b.size();if(L.incoming.size()>=LIVE_QUEUE||used+p.size()>size_t(std::max(64*MiB,wireLimit()+16)))return false; // retry rather than silently discard
 L.seen.push_back(id);if(L.seen.size()>256)L.seen.pop_front();L.incoming.emplace_back(p.begin()+16,p.end());return true;
}
static bool liveSession(Sock s,bool host,const B& trust){
 L.peerMedia=0;
 int one=1;setsockopt(s,IPPROTO_TCP,TCP_NODELAY,(const char*)&one,sizeof(one));
 Deadline hello=Clock::now()+5s;B own(32),peer;
 if(!ocp_crypto_random(own.data(),32)||!liveRawSend(s,own,hello)||!liveRawRecv(s,peer,32,hello))return false;
 B nonce=hash(host?cat(own,peer):cat(peer,own)),hk=liveKey(trust,nonce,"live-v2-host"),ck=liveKey(trust,nonce,"live-v2-client"),p;
 if(nonce.size()!=32||hk.size()!=32||ck.size()!=32)return false;
 // Mutual encrypted proof before accepting or sending clipboard data.
 auto proof=[&](const char* label){B b=literal(label);uint32_t cap=htonl(uint32_t(localMediaLimit()));auto q=reinterpret_cast<const uint8_t*>(&cap);b.insert(b.end(),q,q+4);return b;};
 auto readProof=[&](const char* label){B prefix=literal(label);if(p.size()!=prefix.size()+4||!std::equal(prefix.begin(),prefix.end(),p.begin()))return false;uint32_t cap=0;memcpy(&cap,p.data()+prefix.size(),4);cap=ntohl(cap);if(cap<20u*MiB||cap>1024u*MiB)return false;L.peerMedia=int(cap);return true;};
 if(host){if(!liveRecv(s,ck,p,hello,128)||!readProof("client-proof-v3")||!liveSend(s,hk,proof("host-proof-v3"),hello))return false;}
 else if(!liveSend(s,ck,proof("client-proof-v3"),hello)||!liveRecv(s,hk,p,hello,128)||!readProof("host-proof-v3"))return false;
 L.status=2;
 for(uint64_t seq=1;!L.stop;seq++){
  Deadline d=Clock::now()+std::chrono::seconds(300);B out=nextLive();
  if(out.size()>size_t(std::min(localMediaLimit(),L.peerMedia.load())+65536+16)){L.status=3;return false;}
  if(host){
   if(!liveSend(s,hk,seqFrame('H',seq,out),d)||!liveRecv(s,ck,p,d)||!seqOK(p,'C',seq)||!acceptLive(B(p.begin()+9,p.end())))return false;
   ackLive(out);if(!liveSend(s,hk,seqFrame('A',seq),d))return false;
  }else{
   if(!liveRecv(s,hk,p,d)||!seqOK(p,'H',seq)||!acceptLive(B(p.begin()+9,p.end()))||!liveSend(s,ck,seqFrame('C',seq,out),d)||!liveRecv(s,hk,p,d)||!equal(p,seqFrame('A',seq)))return false;
   ackLive(out);
  }
  if(host)std::this_thread::sleep_for(160ms);
 }
 return true;
}
static bool liveConnect(Sock s,sockaddr_in dest){
 if(connect(s,(sockaddr*)&dest,sizeof(dest))==0)return true;
 if(!liveReady(s,true,Clock::now()+3s))return false;int error=0;
#ifdef _WIN32
 int len=sizeof(error);
#else
 socklen_t len=sizeof(error);
#endif
 return getsockopt(s,SOL_SOCKET,SO_ERROR,(char*)&error,&len)==0&&!error;
}
static void liveHost(const B& key){
 Socket tcp(socket(AF_INET,SOCK_STREAM,IPPROTO_TCP)),udp(socket(AF_INET,SOCK_DGRAM,IPPROTO_UDP));
 if(tcp.s==bad||udp.s==bad||!bindSock(tcp.s,LIVE_TCP)||listen(tcp.s,2)!=0||!bindSock(udp.s,LIVE_UDP)){L.status=3;return;}
 while(!L.stop){
  L.status=1;fd_set f;FD_ZERO(&f);FD_SET(tcp.s,&f);FD_SET(udp.s,&f);timeval t{0,100000};int n=select((int)(std::max(tcp.s,udp.s)+1),&f,nullptr,nullptr,&t);if(n<0)break;if(!n)continue;
  if(FD_ISSET(udp.s,&f)){
   uint8_t msg[64]{};sockaddr_in a{};
#ifdef _WIN32
   int len=sizeof(a);
#else
   socklen_t len=sizeof(a);
#endif
   int got=recvfrom(udp.s,(char*)msg,sizeof(msg),0,(sockaddr*)&a,&len);
   if(got==64&&local(a.sin_addr.s_addr)){
    B nonce(msg,msg+32),proof(msg+32,msg+64);
    if(equal(proof,liveKey(key,nonce,"discover-client-v2"))){B answer=liveKey(key,nonce,"discover-host-v2");if(answer.size()==32)sendto(udp.s,(const char*)answer.data(),32,0,(sockaddr*)&a,len);}
   }
  }
  if(FD_ISSET(tcp.s,&f)){
   sockaddr_in a{};
#ifdef _WIN32
   int len=sizeof(a);
#else
   socklen_t len=sizeof(a);
#endif
   Socket s(accept(tcp.s,(sockaddr*)&a,&len));if(s.s!=bad&&local(a.sin_addr.s_addr)&&nonblock(s.s))liveSession(s.s,true,key);
  }
 }
}
static void liveClient(const B& key){
 while(!L.stop){
  L.status=1;Socket udp(socket(AF_INET,SOCK_DGRAM,IPPROTO_UDP));
  if(udp.s!=bad&&bindSock(udp.s,0)){
   int yes=1;setsockopt(udp.s,SOL_SOCKET,SO_BROADCAST,(const char*)&yes,sizeof(yes));B nonce(32);
   if(ocp_crypto_random(nonce.data(),32)){
    B msg=cat(nonce,liveKey(key,nonce,"discover-client-v2"));auto dest=address(htonl(INADDR_BROADCAST),LIVE_UDP);
    if(msg.size()==64)sendto(udp.s,(const char*)msg.data(),64,0,(sockaddr*)&dest,sizeof(dest));
    Deadline d=Clock::now()+1s;
    while(liveReady(udp.s,false,d)){
     uint8_t answer[64]{};sockaddr_in a{};
#ifdef _WIN32
     int len=sizeof(a);
#else
     socklen_t len=sizeof(a);
#endif
     int got=recvfrom(udp.s,(char*)answer,sizeof(answer),0,(sockaddr*)&a,&len);
     if(got!=32||!local(a.sin_addr.s_addr)||!equal(B(answer,answer+32),liveKey(key,nonce,"discover-host-v2")))continue;
     Socket tcp(socket(AF_INET,SOCK_STREAM,IPPROTO_TCP));a.sin_port=htons(LIVE_TCP);
     if(tcp.s!=bad&&nonblock(tcp.s)&&liveConnect(tcp.s,a))liveSession(tcp.s,false,key);
     break;
    }
   }
  }
  if(!L.stop)std::this_thread::sleep_for(500ms);
 }
}
static void liveWorker(B record){if(!initNet()){L.status=3;return;}B key(record.begin()+1,record.end());if(record[0]==1){while(!L.stop){liveHost(key);if(!L.stop)std::this_thread::sleep_for(500ms);}}else liveClient(key);std::fill(key.begin(),key.end(),0);std::fill(record.begin(),record.end(),0);}
}
extern "C" void ocp_live_stop(){L.stop=true;if(L.worker.joinable())L.worker.join();{std::lock_guard<std::mutex> g(L.mu);L.outgoing.clear();L.incoming.clear();L.seen.clear();}L.status=0;L.peerMedia=0;L.stop=false;}
extern "C" int ocp_live_start(const uint8_t* p,int n){if(!p||n!=33||(p[0]!=1&&p[0]!=2))return 0;ocp_live_stop();L.status=1;L.worker=std::thread(liveWorker,B(p,p+n));return 1;}
extern "C" int ocp_live_status(){return L.status;}
extern "C" int ocp_live_media_limit(){int peer=L.peerMedia.load();return peer>0?std::min(localMediaLimit(),peer):localMediaLimit();}
extern "C" int ocp_live_receive_limit(){return localMediaLimit();}
extern "C" void ocp_live_pause(int pause){std::lock_guard<std::mutex> g(L.mu);L.paused=pause!=0;if(L.paused){L.outgoing.clear();L.incoming.clear();}}
extern "C" int ocp_live_offer(const uint8_t* p,int n){
 if(!p||n<=0||n>ocp_live_media_limit()+65536||L.status==0||(L.status!=2&&n>20*MiB+65536))return 0;B msg(16);if(!ocp_crypto_random(msg.data(),16))return 0;msg.insert(msg.end(),p,p+n);
 std::lock_guard<std::mutex> g(L.mu);size_t used=0;for(const auto& b:L.outgoing)used+=b.size();if(L.paused||L.outgoing.size()>=LIVE_QUEUE||used+msg.size()>size_t(std::max(64*MiB,wireLimit()+16)))return 0;L.outgoing.push_back(std::move(msg));return 1;
}
extern "C" int ocp_live_take(uint8_t* p,int n){
 std::lock_guard<std::mutex> g(L.mu);if(L.paused||L.incoming.empty())return 0;auto& b=L.incoming.front();if(!p)return (int)b.size();if(n<(int)b.size())return -1;int size=(int)b.size();memcpy(p,b.data(),size);L.incoming.pop_front();return size;
}

extern "C" int ocp_live_selftest(){
 // Protocol and queue checks, plus actual TCP loopback for encrypted framing.
 B key(32),nonce(64);if(!ocp_crypto_random(key.data(),32)||!ocp_crypto_random(nonce.data(),64))return 1;
 B hk=liveKey(key,nonce,"live-v2-host"),ck=liveKey(key,nonce,"live-v2-client");
 if(hk.size()!=32||ck.size()!=32||equal(hk,ck))return 2;
 B packet=seqFrame('H',5,literal("test"));
 if(!seqOK(packet,'H',5)||seqOK(packet,'H',4)||seqOK(packet,'C',5))return 3;
 if(!initNet())return 4;
 Socket server(socket(AF_INET,SOCK_STREAM,IPPROTO_TCP));
 auto addr=address(htonl(INADDR_LOOPBACK),0);
 if(server.s==bad||bind(server.s,(sockaddr*)&addr,sizeof(addr))!=0||listen(server.s,1)!=0||!nonblock(server.s))return 5;
#ifdef _WIN32
 int len=sizeof(addr);
#else
 socklen_t len=sizeof(addr);
#endif
 if(getsockname(server.s,(sockaddr*)&addr,&len)!=0)return 6;
 std::atomic<int> peer{0};
 std::thread client([&]{Socket s(socket(AF_INET,SOCK_STREAM,IPPROTO_TCP));B p;Deadline d=Clock::now()+4s;
 if(s.s==bad||!nonblock(s.s)||!liveConnect(s.s,addr)||!liveRecv(s.s,hk,p,d)||!equal(p,packet)||!liveSend(s.s,ck,seqFrame('C',5),d)){peer=1;return;}peer=2;});
 bool ok=false;Deadline d=Clock::now()+4s;
 if(liveReady(server.s,false,d)){Socket accepted(accept(server.s,nullptr,nullptr));B response;if(accepted.s!=bad&&nonblock(accepted.s)&&liveSend(accepted.s,hk,packet,d)&&liveRecv(accepted.s,ck,response,d)&&equal(response,seqFrame('C',5)))ok=true;}
 client.join();if(!ok||peer!=2)return 7;
 B id(16);if(!ocp_crypto_random(id.data(),16))return 8;B message=cat(id,literal("fixture"));
 ocp_live_pause(0);if(!acceptLive(message)||!acceptLive(message)||ocp_live_take(nullptr,0)!=7)return 9;
 B data(7);if(ocp_live_take(data.data(),7)!=7||!equal(data,literal("fixture"))||ocp_live_take(nullptr,0)!=0)return 10;
 ocp_live_pause(1);if(!acceptLive(cat(B(16,1),literal("paused")))||ocp_live_take(nullptr,0)!=0)return 11;ocp_live_pause(0);
 ocp_live_stop();return 0;
}
