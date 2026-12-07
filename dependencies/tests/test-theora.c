#include <stdio.h>
#include <stdint.h>
#include <string.h>

#include <theora/theora.h>
#include <theora/theoraenc.h>
#include <theora/theoradec.h>

#define WIDTH 64
#define HEIGHT 64

int main(void)
{
    printf("===== Theora API Test =====\n");

    printf("Current API version: %s\n",
           th_version_string());

    printf("Legacy API version: %s\n",
           theora_version_string());

    theora_info legacy;

    theora_info_init(&legacy);
    theora_info_clear(&legacy);

    printf("Legacy API: PASS\n");

    th_info enc_info;
    th_info dec_info;

    th_info_init(&enc_info);
    th_info_init(&dec_info);

    enc_info.frame_width = WIDTH;
    enc_info.frame_height = HEIGHT;
    enc_info.pic_width = WIDTH;
    enc_info.pic_height = HEIGHT;
    enc_info.pic_x = 0;
    enc_info.pic_y = 0;

    enc_info.fps_numerator = 30;
    enc_info.fps_denominator = 1;

    enc_info.aspect_numerator = 1;
    enc_info.aspect_denominator = 1;

    enc_info.colorspace = TH_CS_UNSPECIFIED;
    enc_info.pixel_fmt = TH_PF_420;
    enc_info.target_bitrate = 0;
    enc_info.quality = 32;
    enc_info.keyframe_granule_shift = 6;

    th_enc_ctx *encoder =
        th_encode_alloc(&enc_info);

    if (!encoder)
        return 1;

    printf("Encoder initialization: PASS\n");

    th_comment enc_comment;
    th_comment dec_comment;

    th_comment_init(&enc_comment);
    th_comment_init(&dec_comment);

    th_setup_info *setup = NULL;
    ogg_packet packet = {0};

    int headers = 0;
    int result;

    while ((result = th_encode_flushheader(
                encoder,
                &enc_comment,
                &packet)) > 0) {

        int status = th_decode_headerin(
            &dec_info,
            &dec_comment,
            &setup,
            &packet
        );

        if (status <= 0)
            return 1;

        headers++;
    }

    if (result < 0 || headers != 3 || !setup)
        return 1;

    printf("Header generation and parsing: PASS\n");
    printf("Header packets: %d\n", headers);

    th_dec_ctx *decoder =
        th_decode_alloc(&dec_info, setup);

    if (!decoder)
        return 1;

    th_setup_free(setup);

    printf("Decoder initialization: PASS\n");

    unsigned char y[WIDTH * HEIGHT];
    unsigned char u[WIDTH * HEIGHT / 4];
    unsigned char v[WIDTH * HEIGHT / 4];

    memset(y, 96, sizeof(y));
    memset(u, 128, sizeof(u));
    memset(v, 128, sizeof(v));

    th_ycbcr_buffer image = {
        {WIDTH, HEIGHT, WIDTH, y},
        {WIDTH / 2, HEIGHT / 2, WIDTH / 2, u},
        {WIDTH / 2, HEIGHT / 2, WIDTH / 2, v}
    };

    if (th_encode_ycbcr_in(
            encoder, image) != 0)
        return 1;

    printf("Frame submission: PASS\n");

    result = th_encode_packetout(
        encoder, 1, &packet
    );

    if (result != 1 || packet.bytes <= 0)
        return 1;

    printf("Theora encoding: PASS\n");
    printf("Encoded bytes: %ld\n", packet.bytes);

    if (th_decode_packetin(
            decoder, &packet, NULL) != 0)
        return 1;

    th_ycbcr_buffer decoded;

    if (th_decode_ycbcr_out(
            decoder, decoded) != 0)
        return 1;

    if (decoded[0].width != WIDTH ||
        decoded[0].height != HEIGHT ||
        !decoded[0].data)
        return 1;

    printf("Decoded dimensions: %dx%d PASS\n",
           decoded[0].width,
           decoded[0].height);

    printf("Theora decoding: PASS\n");

    th_decode_free(decoder);
    th_encode_free(encoder);

    th_comment_clear(&enc_comment);
    th_comment_clear(&dec_comment);

    th_info_clear(&enc_info);
    th_info_clear(&dec_info);

    printf("Resource cleanup: PASS\n");
    printf("===== RESULT: PASS =====\n");

    return 0;
}
