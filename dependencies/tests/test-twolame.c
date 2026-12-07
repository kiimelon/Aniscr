#include <twolame.h>
#include <stdio.h>
#include <math.h>

int main(void)
{
    twolame_options *enc=twolame_init();

    if(!enc) return 1;

    twolame_set_num_channels(enc,2);
    twolame_set_in_samplerate(enc,48000);
    twolame_set_out_samplerate(enc,48000);
    twolame_set_bitrate(enc,192);
    twolame_set_mode(enc,TWOLAME_STEREO);

    if(twolame_init_params(enc))
        return 2;

    short pcm[1152*2];

    unsigned char output[16384];

    int total=0;

    for(int frame=0;frame<5;frame++){

        for(int i=0;i<1152;i++){

            short v=(short)(
                8000*sin(
                    6.283185307*440.0*
                    (frame*1152+i)/48000.0
                )
            );

            pcm[2*i]=v;
            pcm[2*i+1]=v;
        }

        int n=twolame_encode_buffer_interleaved(
            enc,pcm,1152,output,sizeof(output)
        );

        if(n<0) return 3;

        total+=n;
    }

    int n=twolame_encode_flush(
        enc,output,sizeof(output)
    );

    if(n<0) return 4;

    total+=n;

    twolame_close(&enc);

    if(total<=0) return 5;

    printf("MP2 encoded bytes: %d\n",total);

    puts("TwoLAME stereo MP2 encoding: PASS");

    return 0;
}
