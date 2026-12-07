#include <stdio.h>
#include <lcms2.h>

int main(void)
{
    printf("===== Little CMS API Test =====\n");
    printf("Encoded version: %d\n",
           cmsGetEncodedCMMversion());

    cmsHPROFILE input = cmsCreate_sRGBProfile();
    cmsHPROFILE output = cmsCreate_sRGBProfile();

    if (!input || !output)
        return 1;

    cmsHTRANSFORM transform = cmsCreateTransform(
        input, TYPE_RGB_8,
        output, TYPE_RGB_8,
        INTENT_PERCEPTUAL, 0);

    if (!transform)
        return 1;

    unsigned char src[3] = {120, 80, 200};
    unsigned char dst[3] = {0};

    cmsDoTransform(transform, src, dst, 1);

    printf("Input:  %u %u %u\n",
           src[0], src[1], src[2]);
    printf("Output: %u %u %u\n",
           dst[0], dst[1], dst[2]);

    int ok = src[0] == dst[0] &&
             src[1] == dst[1] &&
             src[2] == dst[2];

    cmsDeleteTransform(transform);
    cmsCloseProfile(input);
    cmsCloseProfile(output);

    printf("===== RESULT: %s =====\n",
           ok ? "PASS" : "FAIL");

    return ok ? 0 : 1;
}
