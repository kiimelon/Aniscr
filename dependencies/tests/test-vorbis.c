#include <stdio.h>
#include <stdlib.h>
#include <math.h>
#include <ogg/ogg.h>
#include <vorbis/codec.h>
#include <vorbis/vorbisenc.h>
#include <vorbis/vorbisfile.h>

static void drain(
    vorbis_dsp_state *vd,
    vorbis_block *vb,
    ogg_stream_state *os,
    FILE *fp)
{
    ogg_packet packet;
    ogg_page page;

    while(vorbis_analysis_blockout(vd,vb)==1){

        vorbis_analysis(vb,NULL);
        vorbis_bitrate_addblock(vb);

        while(vorbis_bitrate_flushpacket(vd,&packet)){

            ogg_stream_packetin(os,&packet);

            while(ogg_stream_pageout(os,&page)){

                fwrite(page.header,1,page.header_len,fp);
                fwrite(page.body,1,page.body_len,fp);
            }
        }
    }
}

int main(void)
{
    FILE *fp=tmpfile();

    if(!fp) return 1;

    vorbis_info vi;
    vorbis_info_init(&vi);

    if(vorbis_encode_init_vbr(&vi,1,48000,0.4f))
        return 2;

    vorbis_comment vc;
    vorbis_comment_init(&vc);

    vorbis_dsp_state vd;
    vorbis_block vb;

    if(vorbis_analysis_init(&vd,&vi))
        return 3;

    if(vorbis_block_init(&vd,&vb))
        return 4;

    ogg_stream_state os;

    if(ogg_stream_init(&os,12345))
        return 5;

    ogg_packet h1,h2,h3;
    ogg_page page;

    if(vorbis_analysis_headerout(
        &vd,&vc,&h1,&h2,&h3))
        return 6;

    ogg_stream_packetin(&os,&h1);
    ogg_stream_packetin(&os,&h2);
    ogg_stream_packetin(&os,&h3);

    while(ogg_stream_flush(&os,&page)){

        fwrite(page.header,1,page.header_len,fp);
        fwrite(page.body,1,page.body_len,fp);
    }

    float **pcm=vorbis_analysis_buffer(&vd,4800);

    for(int i=0;i<4800;i++)
        pcm[0][i]=0.2f*sinf(
            6.283185307f*440.0f*i/48000.0f
        );

    vorbis_analysis_wrote(&vd,4800);

    drain(&vd,&vb,&os,fp);

    vorbis_analysis_wrote(&vd,0);

    drain(&vd,&vb,&os,fp);

    while(ogg_stream_flush(&os,&page)){

        fwrite(page.header,1,page.header_len,fp);
        fwrite(page.body,1,page.body_len,fp);
    }

    ogg_stream_clear(&os);
    vorbis_block_clear(&vb);
    vorbis_dsp_clear(&vd);
    vorbis_comment_clear(&vc);
    vorbis_info_clear(&vi);

    rewind(fp);

    OggVorbis_File vf;

    if(ov_open(fp,&vf,NULL,0))
        return 7;

    vorbis_info *info=ov_info(&vf,-1);

    if(!info || info->rate!=48000 ||
       info->channels!=1)
        return 8;

    long samples=0;
    double energy=0.0;

    for(;;){

        float **out=NULL;
        int stream=0;

        long n=ov_read_float(&vf,&out,1024,&stream);

        if(n<0) return 9;
        if(n==0) break;

        samples+=n;

        for(long i=0;i<n;i++)
            energy+=out[0][i]*out[0][i];
    }

    ov_clear(&vf);

    if(samples!=4800 || energy<=0.0)
        return 10;

    printf("Decoded samples: %ld\n",samples);
    puts("Vorbis/Ogg/Vorbisfile round-trip: PASS");

    return 0;
}
