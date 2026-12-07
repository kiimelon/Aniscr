#include <libde265/de265.h>
#include <x265.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum {
    W = 128,
    H = 128
};

static int push_nals(
    de265_decoder_context *decoder,
    x265_nal *nals,
    uint32_t count
)
{
    for (uint32_t i = 0; i < count; i++) {

        de265_error rc = de265_push_data(
            decoder,
            nals[i].payload,
            (int)nals[i].sizeBytes,
            0,
            NULL
        );

        if (rc != DE265_OK) {

            fprintf(
                stderr,
                "HEVC input error: %s\n",
                de265_get_error_text(rc)
            );

            return 1;
        }
    }

    return 0;
}

static int verify_picture(
    const struct de265_image *image,
    const uint8_t *expected
)
{
    if (de265_get_image_width(image, 0) != W ||
        de265_get_image_height(image, 0) != H)
        return 1;

    if (de265_get_bits_per_pixel(image, 0) != 8)
        return 2;

    int stride = 0;

    const uint8_t *plane = de265_get_image_plane(
        image,
        0,
        &stride
    );

    if (!plane || stride < W)
        return 3;

    for (int y = 0; y < H; y++) {

        if (memcmp(
            plane + y * stride,
            expected + y * W,
            W
        ))
            return 4;
    }

    for (int channel = 1; channel <= 2; channel++) {

        if (de265_get_image_width(image, channel) != W/2 ||
            de265_get_image_height(image, channel) != H/2)
            return 5;

        plane = de265_get_image_plane(
            image,
            channel,
            &stride
        );

        if (!plane || stride < W/2)
            return 6;

        uint8_t value = channel == 1 ? 96 : 160;

        for (int y = 0; y < H/2; y++) {
            for (int x = 0; x < W/2; x++) {
                if (plane[y * stride + x] != value)
                    return 7;
            }
        }
    }

    return 0;
}

int main(void)
{
    uint8_t y[W * H];
    uint8_t u[W * H / 4];
    uint8_t v[W * H / 4];

    for (int row = 0; row < H; row++) {
        for (int col = 0; col < W; col++) {

            y[row * W + col] =
                (uint8_t)(16 + (row + col) % 220);
        }
    }

    memset(u, 96, sizeof(u));
    memset(v, 160, sizeof(v));

    const x265_api *api = x265_api_get(8);

    if (!api)
        return 1;

    x265_param *param = api->param_alloc();

    if (!param)
        return 2;

    if (api->param_default_preset(
        param,
        "ultrafast",
        "zerolatency"
    ) < 0)
        return 3;

    param->sourceWidth = W;
    param->sourceHeight = H;
    param->fpsNum = 1;
    param->fpsDenom = 1;
    param->internalCsp = X265_CSP_I420;
    param->internalBitDepth = 8;
    param->bLossless = 1;
    param->bAnnexB = 1;
    param->bRepeatHeaders = 1;
    param->keyframeMax = 1;
    param->bframes = 0;
    param->frameNumThreads = 1;
    param->logLevel = X265_LOG_ERROR;

    if (api->param_apply_profile(param, "main") < 0)
        return 4;

    x265_encoder *encoder = api->encoder_open(param);

    if (!encoder)
        return 5;

    de265_decoder_context *decoder =
        de265_new_decoder();

    if (!decoder)
        return 6;

    x265_picture picture;

    api->picture_init(param, &picture);

    picture.planes[0] = y;
    picture.planes[1] = u;
    picture.planes[2] = v;

    picture.stride[0] = W;
    picture.stride[1] = W / 2;
    picture.stride[2] = W / 2;

    picture.bitDepth = 8;
    picture.pts = 0;

    x265_nal *nals = NULL;
    uint32_t count = 0;

    int frames = api->encoder_encode(
        encoder,
        &nals,
        &count,
        &picture,
        NULL
    );

    if (frames < 0)
        return 7;

    size_t encoded_bytes = 0;

    for (uint32_t i = 0; i < count; i++)
        encoded_bytes += nals[i].sizeBytes;

    if (push_nals(decoder, nals, count))
        return 8;

    for (int i = 0; i < 32; i++) {

        frames = api->encoder_encode(
            encoder,
            &nals,
            &count,
            NULL,
            NULL
        );

        if (frames < 0)
            return 9;

        for (uint32_t j = 0; j < count; j++)
            encoded_bytes += nals[j].sizeBytes;

        if (push_nals(decoder, nals, count))
            return 10;

        if (frames == 0)
            break;

        if (i == 31)
            return 11;
    }

    if (!encoded_bytes)
        return 12;

    api->encoder_close(encoder);
    api->param_free(param);

    printf("x265 encoded: %zu bytes\n", encoded_bytes);

    if (de265_flush_data(decoder) != DE265_OK)
        return 13;

    int decoded = 0;

    for (int i = 0; i < 1024; i++) {

        int more = 0;

        de265_error rc = de265_decode(
            decoder,
            &more
        );

        const struct de265_image *image;

        while ((image =
            de265_get_next_picture(decoder)) != NULL) {

            int result = verify_picture(image, y);

            if (result != 0) {

                fprintf(
                    stderr,
                    "Decoded picture mismatch: %d\n",
                    result
                );

                return 14;
            }

            decoded++;

            de265_release_next_picture(decoder);
        }

        if (rc != DE265_OK &&
            rc != DE265_ERROR_WAITING_FOR_INPUT_DATA) {

            fprintf(
                stderr,
                "Decode error: %s\n",
                de265_get_error_text(rc)
            );

            return 15;
        }

        if (!more ||
            rc == DE265_ERROR_WAITING_FOR_INPUT_DATA)
            break;
    }

    if (decoded != 1)
        return 16;

    printf("libde265 version: %s\n",
           de265_get_version());

    printf("Decoded frames: %d\n", decoded);

    puts("HEVC 128x128 I420 lossless decode: PASS");
    puts("Y, U, V pixel equality: PASS");

    de265_free_decoder(decoder);

    puts("Resource cleanup: PASS");

    return 0;
}
