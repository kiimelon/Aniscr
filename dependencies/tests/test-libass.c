#include <stdio.h>
#include <string.h>
#include <ass/ass.h>

int main(void)
{
    ASS_Library *library = ass_library_init();

    if (!library) {
        fprintf(stderr, "Library initialization: FAIL\n");
        return 1;
    }

    ASS_Renderer *renderer = ass_renderer_init(library);

    if (!renderer) {
        ass_library_done(library);
        return 1;
    }

    printf("===== libass API Test =====\n");
    printf("Library version: 0x%08x\n",
           ass_library_version());

    ass_set_frame_size(renderer, 1920, 1080);
    ass_set_storage_size(renderer, 1920, 1080);

    ass_set_fonts(renderer, NULL, "Helvetica",
                  ASS_FONTPROVIDER_CORETEXT, NULL, 0);

    char script[] =
        "[Script Info]\n"
        "ScriptType: v4.00+\n"
        "PlayResX: 1920\n"
        "PlayResY: 1080\n"
        "[V4+ Styles]\n"
        "Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding\n"
        "Style: Default,Helvetica,48,&H00FFFFFF,&H000000FF,&H00000000,&H00000000,0,0,0,0,100,100,0,0,1,2,0,2,20,20,40,1\n"
        "[Events]\n"
        "Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\n"
        "Dialogue: 0,0:00:00.00,0:00:05.00,Default,,0,0,0,,Aniscr Subtitle Test\n";

    ASS_Track *track = ass_read_memory(
        library, script, strlen(script), NULL);

    if (!track) {
        fprintf(stderr, "ASS parsing: FAIL\n");
        ass_renderer_done(renderer);
        ass_library_done(library);
        return 1;
    }

    printf("Library initialization: PASS\n");
    printf("Renderer initialization: PASS\n");
    printf("ASS parsing: PASS\n");

    int changed = 0;

    ASS_Image *image = ass_render_frame(
        renderer, track, 1000, &changed);

    int images = 0;

    for (ASS_Image *p = image; p; p = p->next) {
        if (p->bitmap && p->w > 0 && p->h > 0)
            images++;
    }

    printf("Rendered images: %d\n", images);
    printf("Subtitle rendering: %s\n",
           images > 0 ? "PASS" : "FAIL");

    ass_free_track(track);
    ass_renderer_done(renderer);
    ass_library_done(library);

    printf("===== RESULT: %s =====\n",
           images > 0 ? "PASS" : "FAIL");

    return images > 0 ? 0 : 1;
}
