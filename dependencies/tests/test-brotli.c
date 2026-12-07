#include <brotli/encode.h>
#include <brotli/decode.h>
#include <stdio.h>
#include <string.h>

int main(void)
{
    unsigned char input[4096];
    unsigned char output[4096];
    unsigned char encoded[8192];

    for(size_t i=0;i<sizeof(input);i++)
        input[i]=(unsigned char)(i%31);

    size_t n=sizeof(encoded);

    if(!BrotliEncoderCompress(
        5,22,BROTLI_MODE_GENERIC,
        sizeof(input),input,&n,encoded
    )) return 1;

    size_t decoded=sizeof(output);

    if(BrotliDecoderDecompress(
        n,encoded,&decoded,output
    )!=BROTLI_DECODER_RESULT_SUCCESS)
        return 2;

    if(decoded!=sizeof(input) ||
       memcmp(input,output,sizeof(input)))
        return 3;

    printf("Brotli: %zu -> %zu bytes\n",
           sizeof(input),n);

    puts("Brotli lossless round-trip: PASS");
    return 0;
}
