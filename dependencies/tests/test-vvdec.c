#include <stdio.h>
#include <string.h>
#include <vvdec/vvdec.h>

int main(void)
{
    setvbuf(stdout, NULL, _IONBF, 0);
    printf("===== VVdeC API Test =====\n");

    const char *version = vvdec_get_version();

    if (!version || !*version)
        return 1;

    printf("Version: %s\n", version);

    vvdecParams params;

    vvdec_params_default(&params);

    printf("Default parameters: PASS\n");

    vvdecDecoder *decoder =
        vvdec_decoder_open(&params);

    if (!decoder) {
        fprintf(stderr,
                "Decoder initialization: FAIL\n");
        return 1;
    }

    printf("Decoder initialization: PASS\n");

    vvdecAccessUnit *au =
        vvdec_accessUnit_alloc();

    if (!au) {
        vvdec_decoder_close(decoder);
        return 1;
    }

    printf("Access unit allocation: PASS\n");

    vvdec_accessUnit_alloc_payload(au, 4096);

    if (!au->payload ||
        au->payloadSize < 4096) {

        vvdec_accessUnit_free(au);
        vvdec_decoder_close(decoder);

        return 1;
    }

    memset(au->payload, 0, 4096);

    printf("Payload allocation: PASS\n");

    vvdec_accessUnit_free(au);
    au = NULL;

    printf("Access unit and payload release: PASS\n");

    int result = vvdec_decoder_close(decoder);

    if (result != VVDEC_OK) {
        fprintf(stderr,
                "Decoder destruction: FAIL (%d)\n",
                result);

        return 1;
    }

    printf("Decoder destruction: PASS\n");
    printf("===== RESULT: PASS =====\n");

    return 0;
}
