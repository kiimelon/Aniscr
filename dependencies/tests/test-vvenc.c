#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <stdbool.h>
#include <string.h>

#include <vvenc/vvenc.h>
#include <vvdec/vvdec.h>

#define WIDTH 128
#define HEIGHT 128
#define CAPACITY (4 * 1024 * 1024)

static int decoded_frames = 0;

static void fail(const char *message, int code)
{
    fprintf(stderr, "%s: FAIL (%d)\n",
            message, code);
    exit(1);
}

static void check_frame(
    vvdecDecoder *decoder,
    vvdecFrame *frame)
{
    if (!frame)
        return;

    printf("Decoded frame: %ux%u, %u-bit\n",
           (unsigned)frame->width,
           (unsigned)frame->height,
           (unsigned)frame->bitDepth);

    if (frame->width != WIDTH ||
        frame->height != HEIGHT ||
        frame->bitDepth != 10)
        fail("Decoded frame metadata", -1);

    if (!frame->planes[0].ptr)
        fail("Decoded frame data", -1);

    decoded_frames++;

    vvdec_frame_unref(decoder, frame);
}

int main(void)
{
    setvbuf(stdout, NULL, _IONBF, 0);

    printf("===== VVC Joint API Test =====\n");

    printf("VVenC version: %s\n",
           vvenc_get_version());

    printf("VVdeC version: %s\n",
           vvdec_get_version());

    vvenc_config config;

    vvenc_config_default(&config);

    int ret = vvenc_init_default(
        &config,
        WIDTH, HEIGHT,
        30, 0, 32,
        VVENC_FASTER
    );

    if (ret != 0)
        fail("Encoder configuration", ret);

    config.m_framesToBeEncoded = 1;
    config.m_numThreads = 1;

    config.m_inputBitDepth[0] = 10;
    config.m_inputBitDepth[1] = 10;

    config.m_internalBitDepth[0] = 10;
    config.m_internalBitDepth[1] = 10;

    vvencEncoder *encoder =
        vvenc_encoder_create();

    if (!encoder)
        fail("Encoder creation", -1);

    ret = vvenc_encoder_open(
        encoder, &config
    );

    if (ret != 0)
        fail("Encoder initialization", ret);

    printf("Encoder initialization: PASS\n");

    vvdecParams params;

    vvdec_params_default(&params);

    vvdecDecoder *decoder =
        vvdec_decoder_open(&params);

    if (!decoder)
        fail("Decoder initialization", -1);

    printf("Decoder initialization: PASS\n");

    vvencYUVBuffer *image =
        vvenc_YUVBuffer_alloc();

    if (!image)
        fail("YUV allocation", -1);

    vvenc_YUVBuffer_alloc_buffer(
        image,
        VVENC_CHROMA_420,
        WIDTH, HEIGHT
    );

    for (int p = 0; p < 3; p++) {

        if (!image->planes[p].ptr)
            fail("YUV plane allocation", -1);

        int width = p == 0 ? WIDTH : WIDTH / 2;
        int height = p == 0 ? HEIGHT : HEIGHT / 2;

        for (int y = 0; y < height; y++) {

            for (int x = 0; x < width; x++) {

                image->planes[p].ptr[
                    y * image->planes[p].stride + x
                ] = p == 0
                    ? (int16_t)(256 + x + y)
                    : 512;
            }
        }
    }

    printf("10-bit YUV input: PASS\n");

    vvencAccessUnit *encoded =
        vvenc_accessUnit_alloc();

    vvdecAccessUnit *input =
        vvdec_accessUnit_alloc();

    if (!encoded || !input)
        fail("Access unit allocation", -1);

    vvenc_accessUnit_alloc_payload(
        encoded, CAPACITY
    );

    vvdec_accessUnit_alloc_payload(
        input, CAPACITY
    );

    if (!encoded->payload || !input->payload)
        fail("Payload allocation", -1);

    bool done = false;
    size_t total_bytes = 0;

    for (int pass = 0;
         pass < 256 && !done;
         pass++) {

        ret = vvenc_encode(
            encoder,
            pass == 0 ? image : NULL,
            encoded,
            &done
        );

        if (ret != 0)
            fail("VVC encoding", ret);

        if (encoded->payloadUsedSize <= 0)
            continue;

        if (encoded->payloadUsedSize >
            input->payloadSize)
            fail("Payload capacity", -1);

        total_bytes +=
            (size_t)encoded->payloadUsedSize;

        memcpy(
            input->payload,
            encoded->payload,
            (size_t)encoded->payloadUsedSize
        );

        input->payloadUsedSize =
            encoded->payloadUsedSize;

        input->cts = encoded->cts;
        input->dts = encoded->dts;
        input->ctsValid = encoded->ctsValid;
        input->dtsValid = encoded->dtsValid;

        vvdecFrame *frame = NULL;

        ret = vvdec_decode(
            decoder, input, &frame
        );

        if (ret != VVDEC_OK &&
            ret != VVDEC_TRY_AGAIN &&
            ret != VVDEC_EOF)
            fail("VVC decoding", ret);

        check_frame(decoder, frame);
    }

    if (!done || total_bytes == 0)
        fail("Encoder completion", -1);

    printf("Encoded bytes: %zu\n", total_bytes);
    printf("VVC encoding: PASS\n");

    bool flushed = false;

    for (int pass = 0; pass < 256; pass++) {

        vvdecFrame *frame = NULL;

        ret = vvdec_flush(
            decoder, &frame
        );

        check_frame(decoder, frame);

        if (ret == VVDEC_EOF ||
            (ret == VVDEC_OK && !frame)) {

            flushed = true;
            break;
        }

        if (ret != VVDEC_OK &&
            ret != VVDEC_TRY_AGAIN)
            fail("Decoder flush", ret);
    }

    if (!flushed || decoded_frames != 1)
        fail("Decoded frame count", decoded_frames);

    printf("Decoded frames: %d\n", decoded_frames);
    printf("VVC decoding: PASS\n");

    /*
     * Free each access unit once.
     * Do not separately free its payload.
     */
    vvenc_accessUnit_free(encoded, true);
    vvdec_accessUnit_free(input);

    vvenc_YUVBuffer_free(image, true);

    ret = vvenc_encoder_close(encoder);

    if (ret != 0)
        fail("Encoder destruction", ret);

    ret = vvdec_decoder_close(decoder);

    if (ret != VVDEC_OK)
        fail("Decoder destruction", ret);

    printf("Resource cleanup: PASS\n");
    printf("===== RESULT: PASS =====\n");

    return 0;
}
