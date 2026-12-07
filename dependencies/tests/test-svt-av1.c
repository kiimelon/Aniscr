#include <stdio.h>
#include <string.h>
#include <EbSvtAv1Enc.h>

int main(void)
{
    printf("===== SVT-AV1 API Test =====\n");

    printf("Version: %s\n", svt_av1_get_version());

    EbComponentType *encoder = NULL;
    EbSvtAv1EncConfiguration config;

    memset(&config, 0, sizeof(config));

    EbErrorType result =
        svt_av1_enc_init_handle(&encoder, &config);

    if (result != EB_ErrorNone || !encoder) {
        printf("Encoder handle: FAIL (%d)\n", result);
        return 1;
    }

    printf("Encoder handle: PASS\n");

    config.source_width = 128;
    config.source_height = 128;
    config.frame_rate_numerator = 30;
    config.frame_rate_denominator = 1;
    config.encoder_bit_depth = 8;
    config.enc_mode = 8;

    result = svt_av1_enc_set_parameter(
        encoder, &config
    );

    if (result != EB_ErrorNone) {
        printf("Encoder configuration: FAIL (%d)\n",
               result);
        svt_av1_enc_deinit_handle(encoder);
        return 1;
    }

    printf("Encoder configuration: PASS\n");

    result = svt_av1_enc_deinit_handle(encoder);

    if (result != EB_ErrorNone) {
        printf("Encoder destruction: FAIL (%d)\n",
               result);
        return 1;
    }

    printf("Encoder destruction: PASS\n");

    printf("===== RESULT: PASS =====\n");

    return 0;
}
