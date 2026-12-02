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
using Sock=SOCKET;
static constexpr Sock bad=INVALID_SOCKET;
static void closeSock(Sock s){if(s!=bad)closesocket(s);}
static bool nonblock(Sock s){u_long v=1;return ioctlsocket(s,FIONBIO,&v)==0;}
#else
#include <sys/socket.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <fcntl.h>
#include <unistd.h>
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
 int state=Idle,attempts=0;Clock::time_point expires{};std::string info,code,input;bool approved=false;B received;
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
 B sas=derive(secret,transcript,"sas"),hk=derive(secret,transcript,"host-to-client"),ck=derive(secret,transcript,"client-to-host");
 std::fill(secret.begin(),secret.end(),0);if(sas.size()!=32||hk.size()!=32||ck.size()!=32)return false;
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
 {std::lock_guard<std::mutex> g(S.mu);S.received.assign(p.begin()+1,p.end());S.state=Done;S.code.clear();S.info.clear();}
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
extern "C" void ocp_lan_stop(){S.cancel=true;if(S.worker.joinable())S.worker.join();{std::lock_guard<std::mutex> g(S.mu);S.state=Idle;S.expires={};S.info.clear();S.code.clear();S.input.clear();S.approved=false;S.received.clear();}S.cancel=false;}
extern "C" int ocp_lan_host(const uint8_t* p,int n){if(!payloadOK(p,n))return 0;ocp_lan_stop();state(Hosting);S.worker=std::thread(hostWorker,payloadCopy(p,n));return 1;}
extern "C" int ocp_lan_scan(){ocp_lan_stop();state(Scanning);S.worker=std::thread(scanWorker);return 1;}
extern "C" int ocp_lan_connect(const char* ip,const uint8_t* p,int n){if(!ip||strlen(ip)>15||!payloadOK(p,n))return 0;ocp_lan_stop();state(Connecting);S.worker=std::thread(clientWorker,std::string(ip),payloadCopy(p,n));return 1;}
extern "C" int ocp_lan_state(){std::lock_guard<std::mutex> g(S.mu);return S.state;}
extern "C" int ocp_lan_text(char* p,int n){std::lock_guard<std::mutex> g(S.mu);return output(S.info,p,n);}
extern "C" int ocp_lan_code(char* p,int n){std::lock_guard<std::mutex> g(S.mu);return output(S.code,p,n);}
extern "C" int ocp_lan_submit(const char* p){if(!p||strlen(p)!=6)return 0;for(int i=0;i<6;i++)if(p[i]<'0'||p[i]>'9')return 0;std::lock_guard<std::mutex> g(S.mu);if(S.state!=EnterCode||!S.input.empty())return 0;S.input=p;return 1;}
extern "C" int ocp_lan_approve(){std::lock_guard<std::mutex> g(S.mu);if(S.state!=Approve)return 0;S.approved=true;return 1;}
extern "C" int ocp_lan_take(uint8_t* p,int n){std::lock_guard<std::mutex> g(S.mu);if(S.state!=Done)return -1;if(!p)return (int)S.received.size();if(n<(int)S.received.size())return -1;int k=(int)S.received.size();if(k)memcpy(p,S.received.data(),k);S.received.clear();S.state=Idle;return k;}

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
