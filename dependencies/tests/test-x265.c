#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <x265.h>

static int test_depth(int depth)
{
    const x265_api *api = x265_api_get(depth);

    if (!api || api->bit_depth != depth) {
        fprintf(stderr,
                "%d-bit API retrieval: FAIL\n", depth);
        return 1;
    }

    printf("%d-bit API retrieval: PASS\n", depth);

    x265_param *param = api->param_alloc();

    if (!param)
        return 1;

    if (api->param_default_preset(
            param, "ultrafast", "zerolatency") < 0) {
        api->param_free(param);
        return 1;
    }

    param->sourceWidth = 64;
    param->sourceHeight = 64;
    param->fpsNum = 30;
    param->fpsDenom = 1;
    param->internalCsp = X265_CSP_I420;
    param->internalBitDepth = depth;
    param->frameNumThreads = 1;
    param->bframes = 0;
    param->lookaheadDepth = 0;
    param->bRepeatHeaders = 1;

    const char *profile =
        depth == 8 ? "main" :
        depth == 10 ? "main10" : "main12";

    if (api->param_apply_profile(param, profile) < 0) {
        api->param_free(param);
        return 1;
    }

    x265_encoder *encoder = api->encoder_open(param);

    if (!encoder) {
        fprintf(stderr,
                "%d-bit encoder initialization: FAIL\n",
                depth);

        api->param_free(param);
        return 1;
    }

    printf("%d-bit encoder initialization: PASS\n",
           depth);

    x265_picture *pic = api->picture_alloc();

    if (!pic) {
        api->encoder_close(encoder);
        api->param_free(param);
        return 1;
    }

    api->picture_init(param, pic);

    pic->bitDepth = depth;
    pic->colorSpace = X265_CSP_I420;
    pic->pts = 0;

    uint8_t y8[64 * 64];
    uint8_t u8[32 * 32];
    uint8_t v8[32 * 32];

    uint16_t y16[64 * 64];
    uint16_t u16[32 * 32];
    uint16_t v16[32 * 32];

    if (depth == 8) {
        memset(y8, 96, sizeof(y8));
        memset(u8, 128, sizeof(u8));
        memset(v8, 128, sizeof(v8));

        pic->planes[0] = y8;
        pic->planes[1] = u8;
        pic->planes[2] = v8;

        pic->stride[0] = 64;
        pic->stride[1] = 32;
        pic->stride[2] = 32;

    } else {
        int shift = depth - 8;

        for (int i = 0; i < 64 * 64; i++)
            y16[i] = (uint16_t)(96 << shift);

        for (int i = 0; i < 32 * 32; i++) {
            u16[i] = (uint16_t)(128 << shift);
            v16[i] = (uint16_t)(128 << shift);
        }

        pic->planes[0] = y16;
        pic->planes[1] = u16;
        pic->planes[2] = v16;

        pic->stride[0] = 128;
        pic->stride[1] = 64;
        pic->stride[2] = 64;
    }

    size_t bytes = 0;
    int frames = 0;
    int failed = 0;

    for (int pass = 0; pass < 16; pass++) {
        x265_nal *nals = NULL;
        uint32_t nal_count = 0;

        int ret = api->encoder_encode(
            encoder,
            &nals,
            &nal_count,
            pass == 0 ? pic : NULL,
            NULL
        );

        if (ret < 0) {
            failed = 1;
            break;
        }

        frames += ret;

        for (uint32_t i = 0; i < nal_count; i++)
            bytes += nals[i].sizeBytes;

        if (pass > 0 && ret == 0)
            break;
    }

    printf("%d-bit encoded frames: %d\n",
           depth, frames);

    printf("%d-bit encoded bytes: %zu\n",
           depth, bytes);

    api->picture_free(pic);
    api->encoder_close(encoder);
    api->param_free(param);

    int ok = !failed && frames == 1 && bytes > 0;

    printf("%d-bit HEVC encoding: %s\n",
           depth, ok ? "PASS" : "FAIL");

    return ok ? 0 : 1;
}

int main(void)
{
    printf("===== x265 Multilib API Test =====\n");
    printf("API Build: %d\n", X265_BUILD);

    if (test_depth(8))
        return 1;

    if (test_depth(10))
        return 1;

    if (test_depth(12))
        return 1;

    printf("===== RESULT: PASS =====\n");

    return 0;
}
