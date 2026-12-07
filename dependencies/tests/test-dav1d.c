#include <stdio.h>
#include <string.h>
#include <dav1d/dav1d.h>

int main(void)
{
    printf("===== dav1d API Test =====\n");

    const char *version = dav1d_version();

    if (!version || !*version)
        return 1;

    printf("dav1d version: %s\n", version);

    Dav1dSettings settings;

    dav1d_default_settings(&settings);

    printf("Default settings: PASS\n");

    Dav1dContext *ctx = NULL;

    int result = dav1d_open(&ctx, &settings);

    if (result < 0 || !ctx) {
        printf("Decoder initialization: FAIL (%d)\n", result);
        return 1;
    }

    printf("Decoder initialization: PASS\n");

    Dav1dData data = {0};

    uint8_t *buffer = dav1d_data_create(&data, 1024);

    if (!buffer || data.sz != 1024) {
        printf("Data allocation: FAIL\n");
        dav1d_data_unref(&data);
        dav1d_close(&ctx);
        return 1;
    }

    memset(buffer, 0, 1024);

    printf("Data allocation: PASS\n");

    dav1d_data_unref(&data);

    if (data.data != NULL) {
        dav1d_close(&ctx);
        return 1;
    }

    printf("Data release: PASS\n");

    dav1d_flush(ctx);

    printf("Decoder flush: PASS\n");

    dav1d_close(&ctx);

    if (ctx != NULL) {
        printf("Decoder destruction: FAIL\n");
        return 1;
    }

    printf("Decoder destruction: PASS\n");

    printf("===== RESULT: PASS =====\n");

    return 0;
}
