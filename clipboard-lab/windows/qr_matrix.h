#pragma once
#include <array>
#include <cstdint>
#include <string>
#include <vector>

// QR Model 2, version 5-L, byte mode, mask 0. 106 ASCII bytes maximum.
// Fixed dimensions make the session link encoder independent of UI/network code.
namespace ocpqr {
constexpr int size=37;
using Matrix=std::array<std::array<int8_t,size>,size>;
inline uint8_t mul(uint8_t a,uint8_t b){uint8_t out=0;for(int j=0;j<8;j++){if(b&1)out^=a;bool high=a&128;a=uint8_t(a<<1);if(high)a^=0x1d;b>>=1;}return out;}
inline bool encode(const std::string& value,Matrix& m){
 if(value.size()>106)return false;
 std::vector<uint8_t> bits;
 auto put=[&](unsigned n,int count){for(int i=count-1;i>=0;i--)bits.push_back((n>>i)&1);};
 put(4,4);put((unsigned)value.size(),8);for(unsigned char c:value)put(c,8);
 for(int i=0;i<4&&bits.size()<864;i++)bits.push_back(0);
 while(bits.size()%8)bits.push_back(0);
 std::vector<uint8_t> words;
 for(size_t i=0;i<bits.size();i+=8){unsigned b=0;for(int j=0;j<8;j++)b=(b<<1)|bits[i+j];words.push_back((uint8_t)b);}
 for(int i=0;words.size()<108;i++)words.push_back(i%2?0x11:0xec);
 // One Reed-Solomon block: 108 data + 26 parity codewords.
 std::vector<uint8_t> poly{1};uint8_t root=1;
 for(int i=0;i<26;i++){std::vector<uint8_t> next(poly.size()+1);for(size_t j=0;j<poly.size();j++){next[j]^=poly[j];next[j+1]^=mul(poly[j],root);}poly.swap(next);root=mul(root,2);}
 std::array<uint8_t,26> rem{};
 for(uint8_t c:words){uint8_t factor=c^rem[0];for(int i=0;i<25;i++)rem[i]=rem[i+1];rem[25]=0;for(int i=0;i<26;i++)rem[i]^=mul(poly[i+1],factor);}
 words.insert(words.end(),rem.begin(),rem.end());
 for(auto& row:m)row.fill(-1);
 auto set=[&](int x,int y,int v){if(x>=0&&x<size&&y>=0&&y<size)m[y][x]=(int8_t)v;};
 auto finder=[&](int cx,int cy){for(int y=-4;y<=4;y++)for(int x=-4;x<=4;x++){int a=x<0?-x:x,b=y<0?-y:y,d=a>b?a:b;set(cx+x,cy+y,d!=2&&d!=4);}};
 finder(3,3);finder(size-4,3);finder(3,size-4);
 for(int y=-2;y<=2;y++)for(int x=-2;x<=2;x++){int a=x<0?-x:x,b=y<0?-y:y;set(30+x,30+y,(a>b?a:b)!=1);}
 for(int i=8;i<size-8;i++){set(i,6,i%2==0);set(6,i,i%2==0);}
 // L / mask 0 format code, BCH-protected and XOR-masked.
 constexpr unsigned format=0x77c4;
 auto f=[&](int i){return (format>>i)&1;};
 for(int i=0;i<=5;i++)set(8,i,f(i));set(8,7,f(6));set(8,8,f(7));set(7,8,f(8));for(int i=9;i<15;i++)set(14-i,8,f(i));
 for(int i=0;i<8;i++)set(size-1-i,8,f(i));for(int i=8;i<15;i++)set(8,size-15+i,f(i));set(8,size-8,1);
 size_t bit=0;bool up=true;
 for(int right=size-1;right>=1;right-=2){if(right==6)right=5;for(int j=0;j<size;j++){int y=up?size-1-j:j;for(int x=right;x>=right-1;x--){if(m[y][x]!=-1)continue;int v=bit<words.size()*8?(words[bit/8]>>(7-bit%8))&1:0;bit++;set(x,y,v^((x+y)%2==0));}}up=!up;}
 return bit==words.size()*8+7;
}
}
