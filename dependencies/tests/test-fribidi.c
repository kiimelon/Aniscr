#include <stdio.h>
#include <fribidi.h>

int main(void)
{
    const FriBidiChar logical[] = {
        0x05D0, 0x05D1, 0x05D2
    };

    FriBidiChar visual[4] = {0};
    FriBidiParType direction = FRIBIDI_PAR_RTL;

    printf("===== FriBidi API Test =====\n");
    printf("Version: %s\n", FRIBIDI_VERSION);

    if (!fribidi_log2vis(
            logical, 3, &direction,
            visual, NULL, NULL, NULL)) {
        fprintf(stderr, "Bidi conversion: FAIL\n");
        return 1;
    }

    if (visual[0] != 0x05D2 ||
        visual[1] != 0x05D1 ||
        visual[2] != 0x05D0) {
        fprintf(stderr, "Visual order: FAIL\n");
        return 1;
    }

    printf("Bidi conversion: PASS\n");
    printf("Visual order: PASS\n");
    printf("===== RESULT: PASS =====\n");

    return 0;
}
