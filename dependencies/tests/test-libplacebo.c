#include <stdio.h>
#include <libplacebo/log.h>
#include <libplacebo/colorspace.h>

int main(void)
{
    printf("===== libplacebo API Test =====\n");
    printf("API version: %d\n", PL_API_VER);

    pl_log log = pl_log_create(PL_API_VER, NULL);

    if (!log) {
        fprintf(stderr, "Log initialization: FAIL\n");
        return 1;
    }

    printf("Log initialization: PASS\n");

    struct pl_color_space sdr = pl_color_space_bt709;
    struct pl_color_space hdr = pl_color_space_hdr10;

    int sdr_ok =
        sdr.primaries == PL_COLOR_PRIM_BT_709;

    int hdr_ok =
        hdr.primaries == PL_COLOR_PRIM_BT_2020 &&
        hdr.transfer == PL_COLOR_TRC_PQ;

    printf("BT.709 color space: %s\n",
           sdr_ok ? "PASS" : "FAIL");

    printf("HDR10 color space: %s\n",
           hdr_ok ? "PASS" : "FAIL");

    pl_log_destroy(&log);

    int ok = sdr_ok && hdr_ok && !log;

    printf("===== RESULT: %s =====\n",
           ok ? "PASS" : "FAIL");

    return ok ? 0 : 1;
}
