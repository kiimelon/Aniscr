#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <vpx/vpx_encoder.h>
#include <vpx/vpx_decoder.h>
#include <vpx/vp8cx.h>
#include <vpx/vp8dx.h>

#define WIDTH 64
#define HEIGHT 64

static void check(vpx_codec_err_t result,
                  const char *operation)
{
    if (result != VPX_CODEC_OK) {
        fprintf(stderr, "%s: FAIL (%s)\n",
                operation,
                vpx_codec_err_to_string(result));
        exit(1);
    }

    printf("%s: PASS\n", operation);
}

static int test_codec(int vp9, int depth)
{
    printf("\n===== VP%d %d-bit =====\n",
           vp9 ? 9 : 8, depth);

    vpx_codec_iface_t *enc_iface =
        vp9 ? vpx_codec_vp9_cx()
            : vpx_codec_vp8_cx();

    vpx_codec_iface_t *dec_iface =
        vp9 ? vpx_codec_vp9_dx()
            : vpx_codec_vp8_dx();

    vpx_codec_ctx_t encoder = {0};
    vpx_codec_ctx_t decoder = {0};
    vpx_codec_enc_cfg_t config;

    check(
        vpx_codec_enc_config_default(
            enc_iface, &config, 0),
        "Default configuration"
    );

    config.g_w = WIDTH;
    config.g_h = HEIGHT;
    config.g_threads = 1;
    config.g_lag_in_frames = 0;
    config.g_timebase.num = 1;
    config.g_timebase.den = 30;
    config.rc_target_bitrate = 100;
    config.g_profile = depth > 8 ? 2 : 0;

    config.g_bit_depth =
        depth == 12 ? VPX_BITS_12 :
        depth == 10 ? VPX_BITS_10 :
                      VPX_BITS_8;

    config.g_input_bit_depth = (unsigned int)depth;

    vpx_codec_flags_t flags =
        depth > 8 ? VPX_CODEC_USE_HIGHBITDEPTH : 0;

    check(
        vpx_codec_enc_init(
            &encoder, enc_iface, &config, flags),
        "Encoder initialization"
    );

    check(
        vpx_codec_dec_init(
            &decoder, dec_iface, NULL, 0),
        "Decoder initialization"
    );

    vpx_image_t image;

    if (!vpx_img_alloc(
            &image,
            depth > 8 ? VPX_IMG_FMT_I42016
                      : VPX_IMG_FMT_I420,
            WIDTH, HEIGHT, 32))
        return 1;

    image.bit_depth = (unsigned int)depth;

    for (int p = 0; p < 3; p++) {
        int width = p == 0 ? WIDTH : WIDTH / 2;
        int height = p == 0 ? HEIGHT : HEIGHT / 2;

        for (int y = 0; y < height; y++) {
            uint8_t *row =
                image.planes[p] +
                y * image.stride[p];

            int value = p == 0 ? 96 : 128;

            if (depth == 8) {
                memset(row, value, (size_t)width);
            } else {
                uint16_t *samples = (uint16_t *)row;

                for (int x = 0; x < width; x++)
                    samples[x] =
                        (uint16_t)(value << (depth - 8));
            }
        }
    }

    check(
        vpx_codec_encode(
            &encoder, &image, 0, 1,
            VPX_EFLAG_FORCE_KF,
            VPX_DL_GOOD_QUALITY),
        "Frame encoding"
    );

    size_t encoded_bytes = 0;
    int decoded_frames = 0;

    for (int pass = 0; pass < 8; pass++) {
        vpx_codec_iter_t iter = NULL;
        const vpx_codec_cx_pkt_t *packet;
        int packets = 0;

        while ((packet = vpx_codec_get_cx_data(
                    &encoder, &iter)) != NULL) {

            if (packet->kind != VPX_CODEC_CX_FRAME_PKT)
                continue;

            packets++;
            encoded_bytes += packet->data.frame.sz;

            check(
                vpx_codec_decode(
                    &decoder,
                    packet->data.frame.buf,
                    (unsigned int)packet->data.frame.sz,
                    NULL, 0),
                "Packet decoding"
            );

            vpx_codec_iter_t di = NULL;
            vpx_image_t *decoded;

            while ((decoded = vpx_codec_get_frame(
                        &decoder, &di)) != NULL) {

                if (decoded->d_w != WIDTH ||
                    decoded->d_h != HEIGHT ||
                    decoded->bit_depth !=
                        (unsigned int)depth) {

                    fprintf(stderr,
                            "Decoded frame mismatch\n");
                    return 1;
                }

                printf(
                    "Decoded: %ux%u, %u-bit PASS\n",
                    decoded->d_w,
                    decoded->d_h,
                    decoded->bit_depth
                );

                decoded_frames++;
            }
        }

        if (pass > 0 && packets == 0)
            break;

        if (pass < 7) {
            check(
                vpx_codec_encode(
                    &encoder, NULL, 1, 1, 0,
                    VPX_DL_GOOD_QUALITY),
                "Encoder flush"
            );
        }
    }

    printf("Encoded bytes: %zu\n", encoded_bytes);
    printf("Decoded frames: %d\n", decoded_frames);

    vpx_img_free(&image);

    check(vpx_codec_destroy(&encoder),
          "Encoder destruction");

    check(vpx_codec_destroy(&decoder),
          "Decoder destruction");

    if (encoded_bytes == 0 || decoded_frames != 1)
        return 1;

    printf("VP%d %d-bit encode/decode: PASS\n",
           vp9 ? 9 : 8, depth);

    return 0;
}

int main(void)
{
    printf("===== libvpx API Test =====\n");

    printf("Version: %s\n",
           vpx_codec_version_str());

    if (test_codec(0, 8))
        return 1;

    if (test_codec(1, 8))
        return 1;

    if (test_codec(1, 10))
        return 1;

    if (test_codec(1, 12))
        return 1;

    printf("\n===== RESULT: PASS =====\n");

    return 0;
}
