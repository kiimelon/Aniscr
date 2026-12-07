#include <speex/speex.h>
#include <stdio.h>
#include <math.h>
#include <stdlib.h>

int main(void)
{
    const SpeexMode *mode=
        speex_lib_get_mode(SPEEX_MODEID_WB);

    if(!mode) return 1;

    void *enc=speex_encoder_init(mode);
    void *dec=speex_decoder_init(mode);

    if(!enc || !dec)
        return 2;

    int quality=8;
    int rate=16000;
    int frame_size=0;

    if(speex_encoder_ctl(
        enc,SPEEX_SET_QUALITY,&quality
    )) return 3;

    if(speex_encoder_ctl(
        enc,SPEEX_SET_SAMPLING_RATE,&rate
    )) return 4;

    if(speex_decoder_ctl(
        dec,SPEEX_SET_SAMPLING_RATE,&rate
    )) return 5;

    if(speex_encoder_ctl(
        enc,SPEEX_GET_FRAME_SIZE,&frame_size
    )) return 6;

    if(frame_size!=320)
        return 7;

    spx_int16_t *input=malloc(
        frame_size*sizeof(*input)
    );

    spx_int16_t *output=malloc(
        frame_size*sizeof(*output)
    );

    if(!input || !output)
        return 8;

    SpeexBits bits;
    speex_bits_init(&bits);

    char packet[2048];

    size_t total_bytes=0;
    double energy=0.0;

    for(int frame=0;frame<20;frame++){

        for(int i=0;i<frame_size;i++){

            input[i]=(spx_int16_t)(
                8000*sin(
                    6.283185307*440.0*
                    (frame*frame_size+i)/16000.0
                )
            );
        }

        speex_bits_reset(&bits);

        if(speex_encode_int(
            enc,input,&bits
        )<=0) return 9;

        int n=speex_bits_write(
            &bits,packet,sizeof(packet)
        );

        if(n<=0) return 10;

        total_bytes+=n;

        speex_bits_read_from(
            &bits,packet,n
        );

        if(speex_decode_int(
            dec,&bits,output
        )) return 11;

        for(int i=0;i<frame_size;i++)
            energy+=(double)output[i]*output[i];
    }

    speex_bits_destroy(&bits);

    speex_encoder_destroy(enc);
    speex_decoder_destroy(dec);

    free(input);
    free(output);

    if(total_bytes==0 || energy<=0)
        return 12;

    printf("Frame size: %d\n",frame_size);
    printf("Encoded bytes: %zu\n",total_bytes);
    printf("Decoded samples: %d\n",20*frame_size);

    puts("Speex wideband encode/decode: PASS");

    return 0;
}
