#include <stdio.h>
#include <ft2build.h>
#include FT_FREETYPE_H

int main(void)
{
    FT_Library library;
    FT_Int major, minor, patch;

    if (FT_Init_FreeType(&library)) {
        fprintf(stderr, "FreeType initialization: FAIL\n");
        return 1;
    }

    FT_Library_Version(library, &major, &minor, &patch);

    printf("FreeType: %d.%d.%d\n", major, minor, patch);
    printf("Library initialization: PASS\n");

    FT_Done_FreeType(library);

    if (major != 2 || minor != 15 || patch != 0) {
        fprintf(stderr, "Version mismatch: FAIL\n");
        return 1;
    }

    printf("===== RESULT: PASS =====\n");

    return 0;
}
