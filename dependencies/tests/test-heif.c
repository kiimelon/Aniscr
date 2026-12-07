#include <libheif/heif.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static void check(struct heif_error e)
{
    if(e.code!=heif_error_Ok){
        fprintf(stderr,"HEIF: %s\n",e.message);
        exit(1);
    }
}

int main(void)
{
    struct heif_context *ctx=heif_context_alloc();
    struct heif_encoder *enc=NULL;
    struct heif_image *img=NULL;
    struct heif_image_handle *handle=NULL;

    if(!ctx) return 1;

    check(heif_context_get_encoder_for_format(
        ctx,heif_compression_AV1,&enc
    ));

    check(heif_encoder_set_lossy_quality(enc,90));

    check(heif_image_create(
        64,64,
        heif_colorspace_RGB,
        heif_chroma_interleaved_RGB,
        &img
    ));

    check(heif_image_add_plane(
        img,heif_channel_interleaved,64,64,8
    ));

    int stride=0;

    unsigned char *pixels=heif_image_get_plane(
        img,heif_channel_interleaved,&stride
    );

    if(!pixels) return 2;

    for(int y=0;y<64;y++)
        memset(pixels+y*stride,128,64*3);

    check(heif_context_encode_image(
        ctx,img,enc,NULL,&handle
    ));

    char path[]="/tmp/aniscr-avif-XXXXXX";

    int fd=mkstemp(path);
    if(fd<0) return 3;
    close(fd);

    check(heif_context_write_to_file(ctx,path));

    heif_image_handle_release(handle);
    heif_image_release(img);
    heif_encoder_release(enc);
    heif_context_free(ctx);

    ctx=heif_context_alloc();

    check(heif_context_read_from_file(ctx,path,NULL));

    check(heif_context_get_primary_image_handle(
        ctx,&handle
    ));

    if(heif_image_handle_get_width(handle)!=64 ||
       heif_image_handle_get_height(handle)!=64)
        return 4;

    check(heif_decode_image(
        handle,&img,
        heif_colorspace_RGB,
        heif_chroma_interleaved_RGB,NULL
    ));

    const unsigned char *out=
        heif_image_get_plane_readonly(
            img,heif_channel_interleaved,&stride
        );

    if(!out) return 5;

    for(int y=0;y<64;y++)
        for(int x=0;x<64*3;x++)
            if(abs((int)out[y*stride+x]-128)>8)
                return 6;

    heif_image_release(img);
    heif_image_handle_release(handle);
    heif_context_free(ctx);

    unlink(path);

    puts("AVIF encode/decode: PASS");
    return 0;
}
