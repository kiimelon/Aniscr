#include <soxr.h>
#include <stdio.h>
#include <math.h>
#include <stdlib.h>

#define INPUT 4800
#define OUTPUT 12000

int main(void)
{
    float input[INPUT];
    float output[OUTPUT];

    for(int i=0;i<INPUT;i++){

        input[i]=(float)(
            0.5*sin(
                6.283185307*440.0*i/48000.0
            )
        );
    }

    size_t consumed=0;
    size_t produced=0;

    soxr_io_spec_t io=
        soxr_io_spec(
            SOXR_FLOAT32_I,SOXR_FLOAT32_I
        );

    soxr_quality_spec_t quality=
        soxr_quality_spec(SOXR_HQ,0);

    soxr_error_t error=soxr_oneshot(
        48000.0,
        96000.0,
        1,
        input,
        INPUT,
        &consumed,
        output,
        OUTPUT,
        &produced,
        &io,
        &quality,
        NULL
    );

    if(error){

        fprintf(stderr,"soxr: %s\n",error);
        return 1;
    }

    if(consumed!=INPUT || produced!=9600)
        return 2;

    double energy=0;

    for(size_t i=0;i<produced;i++){

        if(!isfinite(output[i]))
            return 3;

        energy+=(double)output[i]*output[i];
    }

    double rms=sqrt(energy/produced);

    if(rms<0.30 || rms>0.40)
        return 4;

    printf("Version: %s\n",soxr_version());
    printf("Input samples: %zu\n",consumed);
    printf("Output samples: %zu\n",produced);
    printf("RMS: %.6f\n",rms);

    puts("48kHz to 96kHz resampling: PASS");

    return 0;
}
