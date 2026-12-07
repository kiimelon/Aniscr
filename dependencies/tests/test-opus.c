#include <opus/opus.h>
#include <stdio.h>
#include <math.h>
#include <stdint.h>

int main(void)
{
    int error=0;

    OpusEncoder *enc=opus_encoder_create(
        48000,2,OPUS_APPLICATION_AUDIO,&error
    );

    if(!enc || error!=OPUS_OK) return 1;

    OpusDecoder *dec=opus_decoder_create(
        48000,2,&error
    );

    if(!dec || error!=OPUS_OK) return 2;

    if(opus_encoder_ctl(enc,OPUS_SET_BITRATE(96000)))
        return 3;

    opus_int16 input[960*2];
    opus_int16 output[960*2];

    unsigned char packet[4096];

    int bytes=0;
    int samples=0;
    double energy=0;

    for(int frame=0;frame<5;frame++){

        for(int i=0;i<960;i++){

            opus_int16 v=(opus_int16)(
                8000.0*sin(
                    6.283185307*440.0*
                    (frame*960+i)/48000.0
                )
            );

            input[2*i]=v;
            input[2*i+1]=v;
        }

        int n=opus_encode(
            enc,input,960,packet,sizeof(packet)
        );

        if(n<=0) return 4;

        bytes+=n;

        int count=opus_decode(
            dec,packet,n,output,960,0
        );

        if(count!=960) return 5;

        samples+=count;

        for(int i=0;i<count*2;i++)
            energy+=(double)output[i]*output[i];
    }

    opus_encoder_destroy(enc);
    opus_decoder_destroy(dec);

    if(samples!=4800 || energy<=0.0)
        return 6;

    printf("Version: %s\n",opus_get_version_string());
    printf("Encoded bytes: %d\n",bytes);
    printf("Decoded samples/channel: %d\n",samples);

    puts("Opus stereo encode/decode: PASS");

    return 0;
}
