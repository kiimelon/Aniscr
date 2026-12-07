#include <webp/encode.h>
#include <webp/decode.h>
#include <webp/mux.h>
#include <webp/demux.h>
#include <stdio.h>
#include <string.h>

int main(void)
{
    unsigned char pixels[16*16*4];

    for(int i=0;i<16*16;i++){
        pixels[4*i]=i%256;
        pixels[4*i+1]=100;
        pixels[4*i+2]=200;
        pixels[4*i+3]=255;
    }

    uint8_t *encoded=NULL;

    size_t n=WebPEncodeLosslessRGBA(
        pixels,16,16,64,&encoded
    );

    if(!n || !encoded) return 1;

    int w=0,h=0;

    uint8_t *decoded=
        WebPDecodeRGBA(encoded,n,&w,&h);

    if(!decoded || w!=16 || h!=16)
        return 2;

    if(memcmp(pixels,decoded,sizeof(pixels)))
        return 3;

    WebPData data={encoded,n};

    WebPDemuxer *demux=WebPDemux(&data);

    if(!demux) return 4;

    WebPMux *mux=WebPMuxCreate(&data,1);

    if(!mux) return 5;

    printf("WebP encoded bytes: %zu\n",n);

    WebPMuxDelete(mux);
    WebPDemuxDelete(demux);

    WebPFree(decoded);
    WebPFree(encoded);

    puts("WebP lossless, mux and demux: PASS");
    return 0;
}
