#include <libyuv.h>
#include <cstdio>
#include <cstring>
#include <cstdint>

int main()
{
    uint8_t y[64*64];
    uint8_t u[32*32];
    uint8_t v[32*32];

    uint8_t dy[32*32];
    uint8_t du[16*16];
    uint8_t dv[16*16];

    uint8_t argb[32*32*4];

    std::memset(y,128,sizeof(y));
    std::memset(u,128,sizeof(u));
    std::memset(v,128,sizeof(v));

    if(libyuv::I420Scale(
        y,64,u,32,v,32,64,64,
        dy,32,du,16,dv,16,32,32,
        libyuv::kFilterBox
    )) return 1;

    for(uint8_t p:dy)
        if(p!=128) return 2;

    for(uint8_t p:du)
        if(p!=128) return 3;

    for(uint8_t p:dv)
        if(p!=128) return 4;

    if(libyuv::I420ToARGB(
        dy,32,du,16,dv,16,
        argb,128,32,32
    )) return 5;

    for(int i=0;i<32*32;i++){

        if(argb[i*4+3]!=255)
            return 6;

        if(argb[i*4]!=argb[i*4+1] ||
           argb[i*4+1]!=argb[i*4+2])
            return 7;
    }

    std::puts("I420 scaling and ARGB conversion: PASS");

    return 0;
}
