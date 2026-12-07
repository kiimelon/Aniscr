#include <FLAC/stream_encoder.h>
#include <FLAC/stream_decoder.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define SAMPLES 4096

static FLAC__int32 original[SAMPLES];
static unsigned decoded=0;
static int failed=0;

static FLAC__StreamDecoderWriteStatus write_cb(
    const FLAC__StreamDecoder *decoder,
    const FLAC__Frame *frame,
    const FLAC__int32 *const buffer[],
    void *client)
{
    (void)decoder;
    (void)client;

    for(unsigned i=0;i<frame->header.blocksize;i++){

        if(decoded>=SAMPLES ||
           buffer[0][i]!=original[decoded]){

            failed=1;

            return FLAC__STREAM_DECODER_WRITE_STATUS_ABORT;
        }

        decoded++;
    }

    return FLAC__STREAM_DECODER_WRITE_STATUS_CONTINUE;
}

static void error_cb(
    const FLAC__StreamDecoder *decoder,
    FLAC__StreamDecoderErrorStatus status,
    void *client)
{
    (void)decoder;
    (void)client;

    fprintf(stderr,"FLAC error: %d\n",status);

    failed=1;
}

int main(void)
{
    char path[]="/tmp/aniscr-flac-XXXXXX";

    int fd=mkstemp(path);

    if(fd<0) return 1;

    close(fd);

    for(int i=0;i<SAMPLES;i++)
        original[i]=(i*97)%30000-15000;

    FLAC__StreamEncoder *enc=
        FLAC__stream_encoder_new();

    if(!enc) return 2;

    if(!FLAC__stream_encoder_set_channels(enc,1) ||
       !FLAC__stream_encoder_set_bits_per_sample(enc,16) ||
       !FLAC__stream_encoder_set_sample_rate(enc,48000) ||
       !FLAC__stream_encoder_set_verify(enc,1) ||
       !FLAC__stream_encoder_set_compression_level(enc,5))
        return 3;

    if(FLAC__stream_encoder_init_file(
        enc,path,NULL,NULL
    )!=FLAC__STREAM_ENCODER_INIT_STATUS_OK)
        return 4;

    if(!FLAC__stream_encoder_process_interleaved(
        enc,original,SAMPLES))
        return 5;

    if(!FLAC__stream_encoder_finish(enc))
        return 6;

    FLAC__stream_encoder_delete(enc);

    FLAC__StreamDecoder *dec=
        FLAC__stream_decoder_new();

    if(!dec) return 7;

    if(FLAC__stream_decoder_init_file(
        dec,path,write_cb,NULL,error_cb,NULL
    )!=FLAC__STREAM_DECODER_INIT_STATUS_OK)
        return 8;

    if(!FLAC__stream_decoder_process_until_end_of_stream(dec))
        return 9;

    FLAC__stream_decoder_finish(dec);
    FLAC__stream_decoder_delete(dec);

    unlink(path);

    if(failed || decoded!=SAMPLES)
        return 10;

    printf("Lossless samples: %u\n",decoded);

    puts("FLAC bit-exact encode/decode: PASS");

    return 0;
}
