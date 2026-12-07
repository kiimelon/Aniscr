#include <openjpeg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

int main(void)
{
    char path[]="/tmp/aniscr-jp2-XXXXXX";

    int fd=mkstemp(path);
    if(fd<0) return 1;
    close(fd);

    opj_cparameters_t p;
    opj_set_default_encoder_parameters(&p);

    p.tcp_numlayers=1;
    p.tcp_rates[0]=0;
    p.cp_disto_alloc=1;
    p.numresolution=3;
    p.irreversible=0;

    opj_image_cmptparm_t comp={0};

    comp.dx=comp.dy=1;
    comp.w=comp.h=32;
    comp.prec=8;
    comp.sgnd=0;

    opj_image_t *im=opj_image_create(
        1,&comp,OPJ_CLRSPC_GRAY
    );

    if(!im) return 2;

    im->x1=im->y1=32;

    for(int i=0;i<1024;i++)
        im->comps[0].data[i]=i%256;

    opj_codec_t *enc=opj_create_compress(OPJ_CODEC_JP2);

    if(!enc || !opj_setup_encoder(enc,&p,im))
        return 3;

    opj_stream_t *s=
        opj_stream_create_default_file_stream(path,0);

    if(!s) return 4;

    if(!opj_start_compress(enc,im,s) ||
       !opj_encode(enc,s) ||
       !opj_end_compress(enc,s))
        return 5;

    opj_stream_destroy(s);
    opj_destroy_codec(enc);
    opj_image_destroy(im);

    opj_dparameters_t d;
    opj_set_default_decoder_parameters(&d);

    opj_codec_t *dec=
        opj_create_decompress(OPJ_CODEC_JP2);

    if(!dec || !opj_setup_decoder(dec,&d))
        return 6;

    s=opj_stream_create_default_file_stream(path,1);

    if(!s) return 7;

    im=NULL;

    if(!opj_read_header(s,dec,&im) ||
       !opj_decode(dec,s,im) ||
       !opj_end_decompress(dec,s))
        return 8;

    if(im->comps[0].w!=32 ||
       im->comps[0].h!=32)
        return 9;

    for(int i=0;i<1024;i++)
        if(im->comps[0].data[i]!=i%256)
            return 10;

    opj_image_destroy(im);
    opj_destroy_codec(dec);
    opj_stream_destroy(s);

    unlink(path);

    puts("JPEG 2000 lossless round-trip: PASS");
    return 0;
}
