#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <jpeglib.h>
#include <turbojpeg.h>

int main(void)
{
    unsigned char input[32*32*3];
    unsigned char output[32*32*3];

    memset(input,128,sizeof(input));

    unsigned char *jpeg=NULL;
    size_t size=0;

    tjhandle enc=tj3Init(TJINIT_COMPRESS);
    tjhandle dec=tj3Init(TJINIT_DECOMPRESS);

    if(!enc || !dec) return 1;

    if(tj3Set(enc,TJPARAM_QUALITY,90)) return 2;
    if(tj3Set(enc,TJPARAM_SUBSAMP,TJSAMP_420)) return 3;

    if(tj3Compress8(
        enc,input,32,0,32,TJPF_RGB,&jpeg,&size
    )) return 4;

    if(tj3DecompressHeader(dec,jpeg,size)) return 5;

    if(tj3Get(dec,TJPARAM_JPEGWIDTH)!=32 ||
       tj3Get(dec,TJPARAM_JPEGHEIGHT)!=32)
        return 6;

    if(tj3Decompress8(dec,jpeg,size,output,0,TJPF_RGB))
        return 7;

    for(size_t i=0;i<sizeof(output);i++)
        if(abs((int)output[i]-128)>2)
            return 8;

    struct jpeg_compress_struct c;
    struct jpeg_error_mgr err;

    c.err=jpeg_std_error(&err);
    jpeg_create_compress(&c);
    jpeg_destroy_compress(&c);

    printf("JPEG encoded bytes: %zu\n",size);

    tj3Free(jpeg);
    tj3Destroy(enc);
    tj3Destroy(dec);

    puts("JPEG and TurboJPEG APIs: PASS");
    return 0;
}
