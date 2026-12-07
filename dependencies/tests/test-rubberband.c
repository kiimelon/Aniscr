#include <rubberband/rubberband-c.h>
#include <stdio.h>
#include <stdlib.h>
#include <math.h>

#define SAMPLES 24000
#define BLOCK 512

int main(void)
{
    float *input=malloc(
        SAMPLES*sizeof(float)
    );

    if(!input) return 1;

    for(size_t i=0;i<SAMPLES;i++){

        input[i]=(float)(
            0.25*sin(
                6.283185307*440.0*i/48000.0
            )
        );
    }

    RubberBandState state=rubberband_new(
        48000,
        1,
        RubberBandOptionProcessOffline |
        RubberBandOptionEngineFiner,
        1.5,
        1.0
    );

    if(!state) return 2;

    rubberband_set_expected_input_duration(
        state,SAMPLES
    );

    rubberband_set_max_process_size(
        state,BLOCK
    );

    /* Offline study pass. */

    for(size_t pos=0;pos<SAMPLES;){

        size_t n=SAMPLES-pos;

        if(n>BLOCK) n=BLOCK;

        const float *channels[1]={
            input+pos
        };

        rubberband_study(
            state,
            channels,
            n,
            pos+n==SAMPLES
        );

        pos+=n;
    }

    size_t produced=0;
    double energy=0.0;

    float output[BLOCK];

    float *channels_out[1]={
        output
    };

    /* Processing pass. */

    for(size_t pos=0;pos<SAMPLES;){

        size_t n=SAMPLES-pos;

        if(n>BLOCK) n=BLOCK;

        const float *channels[1]={
            input+pos
        };

        rubberband_process(
            state,
            channels,
            n,
            pos+n==SAMPLES
        );

        pos+=n;

        while(rubberband_available(state)>0){

            int ready=rubberband_available(state);

            size_t request=(ready<BLOCK)
                ? (size_t)ready : BLOCK;

            size_t got=rubberband_retrieve(
                state,channels_out,request
            );

            if(!got) return 3;

            produced+=got;

            for(size_t i=0;i<got;i++){

                if(!isfinite(output[i]))
                    return 4;

                energy+=(double)output[i]*output[i];
            }
        }
    }

    int completed=0;

    for(int retry=0;retry<200;retry++){

        int available=rubberband_available(state);

        if(available<0){

            completed=1;
            break;
        }

        if(available==0)
            continue;

        size_t request=(available<BLOCK)
            ? (size_t)available : BLOCK;

        size_t got=rubberband_retrieve(
            state,channels_out,request
        );

        if(!got) return 5;

        produced+=got;

        for(size_t i=0;i<got;i++){

            if(!isfinite(output[i]))
                return 6;

            energy+=(double)output[i]*output[i];
        }
    }

    rubberband_delete(state);
    free(input);

    if(!completed || energy<=0.0)
        return 7;

    /*
     * Expected duration: 24000 * 1.5 = 36000.
     * Allow a small output-length tolerance.
     */

    if(produced<35280 || produced>36720)
        return 8;

    printf("Input samples: %d\n",SAMPLES);
    printf("Output samples: %zu\n",produced);

    printf("Time ratio: %.6f\n",
           (double)produced/SAMPLES);

    puts("Rubber Band R3 time stretching: PASS");

    return 0;
}
