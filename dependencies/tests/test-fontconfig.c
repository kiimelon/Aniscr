#include <fontconfig/fontconfig.h>
#include <stdio.h>

int main(void)
{
    FcConfig *config=FcInitLoadConfig();

    if(!config) return 1;

    if(!FcConfigAppFontAddDir(
        config,
        (const FcChar8 *)"/System/Library/Fonts"
    )) return 2;

    if(!FcConfigBuildFonts(config))
        return 3;

    FcPattern *pattern=FcPatternCreate();

    if(!pattern) return 4;

    FcPatternAddString(
        pattern,
        FC_FAMILY,
        (const FcChar8 *)"Helvetica"
    );

    FcConfigSubstitute(
        config,
        pattern,
        FcMatchPattern
    );

    FcDefaultSubstitute(pattern);

    FcResult result;

    FcPattern *match=FcFontMatch(
        config,
        pattern,
        &result
    );

    if(!match) return 5;

    FcChar8 *family=NULL;
    FcChar8 *file=NULL;

    if(FcPatternGetString(
        match,FC_FAMILY,0,&family
    )!=FcResultMatch) return 6;

    if(FcPatternGetString(
        match,FC_FILE,0,&file
    )!=FcResultMatch) return 7;

    printf("Fontconfig version: %d\n",
           FcGetVersion());

    printf("Matched family: %s\n",family);
    printf("Matched file: %s\n",file);

    FcPatternDestroy(match);
    FcPatternDestroy(pattern);
    FcConfigDestroy(config);
    FcFini();

    puts("System font discovery and matching: PASS");

    return 0;
}
