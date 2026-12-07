#include <zimg.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include <stdint.h>

int main(void)
{
    zimg_image_format src, dst;

    zimg_image_format_default(&src,ZIMG_API_VERSION);
    zimg_image_format_default(&dst,ZIMG_API_VERSION);

    src.width=64;
    src.height=64;
    src.pixel_type=ZIMG_PIXEL_BYTE;
    src.color_family=ZIMG_COLOR_GREY;

    dst=src;
    dst.width=32;
    dst.height=32;

    zimg_filter_graph *g=
        zimg_filter_graph_build(&src,&dst,NULL);

    if(!g) return 1;

    size_t n=0;
    if(zimg_filter_graph_get_tmp_size(g,&n)) return 2;

    void *input=NULL,*output=NULL,*tmp=NULL;

    if(posix_memalign(&input,64,4096)) return 3;
    if(posix_memalign(&output,64,2048)) return 4;
    if(posix_memalign(&tmp,64,n?n:64)) return 5;

    memset(input,96,4096);
    memset(output,0,2048);

    zimg_image_buffer_const a={0};
    zimg_image_buffer b={0};

    a.version=ZIMG_API_VERSION;
    b.version=ZIMG_API_VERSION;

    a.plane[0].data=input;
    a.plane[0].stride=64;
    a.plane[0].mask=ZIMG_BUFFER_MAX;

    b.plane[0].data=output;
    b.plane[0].stride=64;
    b.plane[0].mask=ZIMG_BUFFER_MAX;

    int ret=zimg_filter_graph_process(
        g,&a,&b,tmp,NULL,NULL,NULL,NULL
    );

    if(ret) return 6;

    for(int y=0;y<32;y++)
        for(int x=0;x<32;x++)
            if(((uint8_t*)output)[y*64+x]!=96)
                return 7;

    free(input);
    free(output);
    free(tmp);

    zimg_filter_graph_free(g);

    puts("64x64 to 32x32 scaling: PASS");
    return 0;
}
