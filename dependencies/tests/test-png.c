#include <png.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int main(void)
{
    unsigned char input[16*16*4];
    unsigned char output[16*16*4];

    memset(input,123,sizeof(input));

    png_image img={0};
    img.version=PNG_IMAGE_VERSION;
    img.width=16;
    img.height=16;
    img.format=PNG_FORMAT_RGBA;

    png_alloc_size_t n=0;

    if(!png_image_write_to_memory(
        &img,NULL,&n,0,input,0,NULL
    )) return 1;

    void *data=malloc(n);
    if(!data) return 2;

    if(!png_image_write_to_memory(
        &img,data,&n,0,input,0,NULL
    )) return 3;

    png_image read={0};
    read.version=PNG_IMAGE_VERSION;

    if(!png_image_begin_read_from_memory(
        &read,data,n
    )) return 4;

    if(read.width!=16 || read.height!=16)
        return 5;

    read.format=PNG_FORMAT_RGBA;

    if(!png_image_finish_read(
        &read,NULL,output,0,NULL
    )) return 6;

    if(memcmp(input,output,sizeof(input)))
        return 7;

    printf("PNG encoded bytes: %zu\n",(size_t)n);

    png_image_free(&img);
    png_image_free(&read);
    free(data);

    puts("PNG lossless round-trip: PASS");
    return 0;
}
