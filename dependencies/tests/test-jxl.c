#include <jxl/encode.h>
#include <jxl/decode.h>
#include <jxl/thread_parallel_runner.h>
#include <stdio.h>
#include <stdint.h>
#include <string.h>

int main(void)
{
    uint8_t pixels[32*32*3];
    uint8_t decoded[sizeof(pixels)];
    uint8_t compressed[65536];

    for(size_t i=0;i<sizeof(pixels);i++)
        pixels[i]=(uint8_t)(i%251);

    JxlEncoder *enc=JxlEncoderCreate(NULL);

    if(!enc) return 1;

    void *runner=JxlThreadParallelRunnerCreate(NULL,2);

    if(!runner) return 2;

    if(JxlEncoderSetParallelRunner(
        enc,JxlThreadParallelRunner,runner
    )!=JXL_ENC_SUCCESS) return 3;

    JxlBasicInfo info;

    JxlEncoderInitBasicInfo(&info);

    info.xsize=32;
    info.ysize=32;
    info.bits_per_sample=8;
    info.num_color_channels=3;
    info.uses_original_profile=JXL_TRUE;

    if(JxlEncoderSetBasicInfo(
        enc,&info
    )!=JXL_ENC_SUCCESS) return 4;

    JxlColorEncoding color;

    JxlColorEncodingSetToSRGB(&color,JXL_FALSE);

    if(JxlEncoderSetColorEncoding(
        enc,&color
    )!=JXL_ENC_SUCCESS) return 5;

    JxlEncoderFrameSettings *settings=
        JxlEncoderFrameSettingsCreate(enc,NULL);

    if(!settings) return 6;

    if(JxlEncoderSetFrameLossless(
        settings,JXL_TRUE
    )!=JXL_ENC_SUCCESS) return 7;

    JxlPixelFormat format={
        3,JXL_TYPE_UINT8,JXL_NATIVE_ENDIAN,0
    };

    if(JxlEncoderAddImageFrame(
        settings,&format,pixels,sizeof(pixels)
    )!=JXL_ENC_SUCCESS) return 8;

    JxlEncoderCloseInput(enc);

    uint8_t *next=compressed;
    size_t available=sizeof(compressed);

    if(JxlEncoderProcessOutput(
        enc,&next,&available
    )!=JXL_ENC_SUCCESS) return 9;

    size_t size=sizeof(compressed)-available;

    if(!size) return 10;

    JxlEncoderDestroy(enc);
    JxlThreadParallelRunnerDestroy(runner);

    JxlDecoder *dec=JxlDecoderCreate(NULL);

    if(!dec) return 11;

    if(JxlDecoderSubscribeEvents(
        dec,JXL_DEC_BASIC_INFO|JXL_DEC_FULL_IMAGE
    )!=JXL_DEC_SUCCESS) return 12;

    if(JxlDecoderSetInput(
        dec,compressed,size
    )!=JXL_DEC_SUCCESS) return 13;

    JxlDecoderCloseInput(dec);

    int frames=0;

    for(int i=0;i<64;i++){

        JxlDecoderStatus status=
            JxlDecoderProcessInput(dec);

        if(status==JXL_DEC_BASIC_INFO){

            if(JxlDecoderGetBasicInfo(
                dec,&info
            )!=JXL_DEC_SUCCESS) return 14;

            if(info.xsize!=32 || info.ysize!=32)
                return 15;

        }else if(status==JXL_DEC_NEED_IMAGE_OUT_BUFFER){

            if(JxlDecoderSetImageOutBuffer(
                dec,&format,decoded,sizeof(decoded)
            )!=JXL_DEC_SUCCESS) return 16;

        }else if(status==JXL_DEC_FULL_IMAGE){

            frames++;

        }else if(status==JXL_DEC_SUCCESS){

            break;

        }else{

            return 17;
        }
    }

    JxlDecoderDestroy(dec);

    if(frames!=1 ||
       memcmp(pixels,decoded,sizeof(pixels)))
        return 18;

    printf("JPEG XL encoded bytes: %zu\n",size);

    puts("JPEG XL lossless round-trip: PASS");

    return 0;
}
