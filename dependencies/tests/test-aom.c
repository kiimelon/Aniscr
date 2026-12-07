#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <aom/aom_encoder.h>
#include <aom/aom_decoder.h>
#include <aom/aomcx.h>
#include <aom/aomdx.h>

#define WIDTH 64
#define HEIGHT 64

static void check(aom_codec_err_t status,
                  const char *name)
{
    if (status != AOM_CODEC_OK) {
        fprintf(stderr, "%s: FAIL (%s)\n",
                name,
                aom_codec_err_to_string(status));
        exit(1);
    }

    printf("%s: PASS\n", name);
}

int main(void)
{
    printf("===== libaom API Test =====\n");
    printf("Version: %s\n",
           aom_codec_version_str());

    aom_codec_ctx_t encoder = {0};
    aom_codec_ctx_t decoder = {0};
    aom_codec_enc_cfg_t config;

    check(
        aom_codec_enc_config_default(
            aom_codec_av1_cx(), &config, 0),
        "Default encoder configuration"
    );

    config.g_w = WIDTH;
    config.g_h = HEIGHT;
    config.g_threads = 1;
    config.g_lag_in_frames = 0;
    config.g_timebase.num = 1;
    config.g_timebase.den = 30;
    config.rc_target_bitrate = 100;

    check(
        aom_codec_enc_init(
            &encoder,
            aom_codec_av1_cx(),
            &config, 0),
        "Encoder initialization"
    );

    check(
        aom_codec_dec_init(
            &decoder,
            aom_codec_av1_dx(),
            NULL, 0),
        "Decoder initialization"
    );

    aom_image_t image;

    if (!aom_img_alloc(
            &image, AOM_IMG_FMT_I420,
            WIDTH, HEIGHT, 32))
        return 1;

    for (int y = 0; y < HEIGHT; y++) {
        memset(
            image.planes[0] + y * image.stride[0],
            96, WIDTH
        );
    }

    for (int p = 1; p <= 2; p++) {
        for (int y = 0; y < HEIGHT / 2; y++) {
            memset(
                image.planes[p] + y * image.stride[p],
                128, WIDTH / 2
            );
        }
    }

    check(
        aom_codec_encode(
            &encoder, &image, 0, 1, 0),
        "AV1 frame encoding"
    );

    size_t encoded_bytes = 0;
    int decoded_frames = 0;

    for (int pass = 0; pass < 8; pass++) {
        aom_codec_iter_t iter = NULL;
        const aom_codec_cx_pkt_t *packet;
        int packets = 0;

        while ((packet = aom_codec_get_cx_data(
                    &encoder, &iter)) != NULL) {

            if (packet->kind != AOM_CODEC_CX_FRAME_PKT)
                continue;

            packets++;
            encoded_bytes += packet->data.frame.sz;

            check(
                aom_codec_decode(
                    &decoder,
                    packet->data.frame.buf,
                    packet->data.frame.sz,
                    NULL),
                "AV1 packet decoding"
            );

            aom_codec_iter_t di = NULL;
            aom_image_t *decoded;

            while ((decoded = aom_codec_get_frame(
                        &decoder, &di)) != NULL) {

                if (decoded->d_w != WIDTH ||
                    decoded->d_h != HEIGHT) {
                    fprintf(stderr,
                            "Invalid decoded dimensions\n");
                    return 1;
                }

                printf("Decoded dimensions: %ux%u PASS\n",
                       decoded->d_w, decoded->d_h);

                decoded_frames++;
            }
        }

        if (pass > 0 && packets == 0)
            break;

        if (pass < 7) {
            check(
                aom_codec_encode(
                    &encoder, NULL, 0, 0, 0),
                "Encoder flush"
            );
        }
    }

    printf("Encoded bytes: %zu\n", encoded_bytes);
    printf("Decoded frames: %d\n", decoded_frames);

    if (encoded_bytes == 0 || decoded_frames != 1)
        return 1;

    aom_img_free(&image);

    check(aom_codec_destroy(&encoder),
          "Encoder destruction");

    check(aom_codec_destroy(&decoder),
          "Decoder destruction");

    printf("===== RESULT: PASS =====\n");

    return 0;
}
