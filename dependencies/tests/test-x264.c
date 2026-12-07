#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <x264.h>

static int test_encoder(int bit_depth)
{
    x264_param_t param;

    if (x264_param_default_preset(
            &param, "medium", "zerolatency") < 0)
        return 1;

    param.i_width = 64;
    param.i_height = 64;
    param.i_csp = X264_CSP_I420;
    param.i_bitdepth = bit_depth;
    param.i_fps_num = 30;
    param.i_fps_den = 1;
    param.i_threads = 1;
    param.i_bframe = 0;
    param.b_repeat_headers = 1;
    param.b_annexb = 1;

    if (bit_depth > 8)
        param.i_csp |= X264_CSP_HIGH_DEPTH;

    x264_t *encoder = x264_encoder_open(&param);

    if (!encoder) {
        printf("%d-bit encoder initialization: FAIL\n",
               bit_depth);
        return 1;
    }

    printf("%d-bit encoder initialization: PASS\n",
           bit_depth);

    x264_picture_t input;
    x264_picture_t output;

    if (x264_picture_alloc(
            &input, param.i_csp, 64, 64) < 0) {
        x264_encoder_close(encoder);
        return 1;
    }

    for (int p = 0; p < 3; p++) {
        int width = p == 0 ? 64 : 32;
        int height = p == 0 ? 64 : 32;

        for (int y = 0; y < height; y++) {
            uint8_t *row =
                input.img.plane[p] +
                y * input.img.i_stride[p];

            if (bit_depth == 8) {
                memset(row, p == 0 ? 96 : 128,
                       (size_t)width);
            } else {
                uint16_t *samples = (uint16_t *)row;

                for (int x = 0; x < width; x++)
                    samples[x] = p == 0 ? 384 : 512;
            }
        }
    }

    input.i_pts = 0;

    x264_nal_t *nals = NULL;
    int nal_count = 0;

    int bytes = x264_encoder_encode(
        encoder, &nals, &nal_count,
        &input, &output
    );

    int total_bytes = 0;
    int has_idr = 0;

    if (bytes > 0) {
        total_bytes += bytes;

        for (int i = 0; i < nal_count; i++)
            if (nals[i].i_type == NAL_SLICE_IDR)
                has_idr = 1;
    }

    while (bytes >= 0 &&
           x264_encoder_delayed_frames(encoder) > 0) {

        bytes = x264_encoder_encode(
            encoder, &nals, &nal_count,
            NULL, &output
        );

        if (bytes > 0) {
            total_bytes += bytes;

            for (int i = 0; i < nal_count; i++)
                if (nals[i].i_type == NAL_SLICE_IDR)
                    has_idr = 1;
        }
    }

    printf("%d-bit encoded bytes: %d\n",
           bit_depth, total_bytes);

    int ok = bytes >= 0 &&
             total_bytes > 0 &&
             has_idr;

    printf("%d-bit H.264 encoding: %s\n",
           bit_depth, ok ? "PASS" : "FAIL");

    x264_picture_clean(&input);
    x264_encoder_close(encoder);

    return ok ? 0 : 1;
}

int main(void)
{
    printf("===== x264 API Test =====\n");
    printf("x264 API build: %d\n", X264_BUILD);

    if (test_encoder(8) != 0)
        return 1;

    if (test_encoder(10) != 0)
        return 1;

    printf("===== RESULT: PASS =====\n");

    return 0;
}
