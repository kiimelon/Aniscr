#include <lame/lame.h>
#include <stdio.h>
#include <math.h>
#include <stdint.h>

int main(void)
{
    lame_t enc=lame_init();

    if(!enc) return 1;

    lame_set_in_samplerate(enc,44100);
    lame_set_num_channels(enc,2);
    lame_set_brate(enc,192);
    lame_set_quality(enc,2);

    if(lame_init_params(enc)<0)
        return 2;

    short pcm[1152*2];

    unsigned char mp3[16384];

    int total=0;

    for(int frame=0;frame<10;frame++){

        for(int i=0;i<1152;i++){

            short sample=(short)(
                10000*sin(
                    6.283185307*440.0*
                    (frame*1152+i)/44100.0
                )
            );

            pcm[2*i]=sample;
            pcm[2*i+1]=sample;
        }

        int n=lame_encode_buffer_interleaved(
            enc,pcm,1152,mp3,sizeof(mp3)
        );

        if(n<0) return 3;

        total+=n;
    }

    int n=lame_encode_flush(
        enc,mp3,sizeof(mp3)
    );

    if(n<0) return 4;

    total+=n;

    lame_close(enc);

    if(total<=0) return 5;

    printf("MP3 encoded bytes: %d\n",total);

    puts("LAME stereo MP3 encoding: PASS");

    return 0;
}
