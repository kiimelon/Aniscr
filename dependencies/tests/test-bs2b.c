#include <bs2b/bs2b.h>
#include <stdio.h>
#include <math.h>
#include <string.h>

#define FRAMES 4096

int main(void)
{
    t_bs2bdp ctx=bs2b_open();

    if(!ctx) return 1;

    bs2b_set_srate(ctx,48000);

    if(bs2b_get_srate(ctx)!=48000)
        return 2;

    float audio[FRAMES*2];

    for(int i=0;i<FRAMES;i++){

        audio[i*2]=(float)(
            0.25*sin(
                6.283185307*440.0*i/48000.0
            )
        );

        audio[i*2+1]=0.0f;
    }

    bs2b_cross_feed_f(ctx,audio,FRAMES);

    double left=0;
    double right=0;

    for(int i=0;i<FRAMES;i++){

        if(!isfinite(audio[i*2]) ||
           !isfinite(audio[i*2+1]))
            return 3;

        left+=(double)audio[i*2]*audio[i*2];

        right+=(double)audio[i*2+1]*
            audio[i*2+1];
    }

    bs2b_close(ctx);

    if(left<=0 || right<=0)
        return 4;

    printf("Left energy: %.8f\n",left);
    printf("Right energy: %.8f\n",right);

    puts("Stereo crossfeed: PASS");

    return 0;
}
