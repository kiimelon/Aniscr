#include <stdio.h>
#include <stdint.h>
#include <mpv/client.h>
#include <mpv/render.h>

static int check(int status, const char *name)
{
    if (status < 0) {
        printf("%s: FAIL (%s)\n",
               name, mpv_error_string(status));
        return 0;
    }

    printf("%s: PASS\n", name);
    return 1;
}

int main(void)
{
    unsigned long api = mpv_client_api_version();

    printf("Client API version: %lu.%lu\n",
           api >> 16, api & 0xffff);

    mpv_handle *mpv = mpv_create();

    if (!mpv) {
        printf("mpv_create: FAIL\n");
        return 1;
    }

    printf("mpv_create: PASS\n");

    if (!check(mpv_set_option_string(mpv, "config", "no"),
               "Disable external configuration") ||
        !check(mpv_set_option_string(mpv, "vo", "null"),
               "Video output configuration") ||
        !check(mpv_set_option_string(mpv, "ao", "null"),
               "Audio output configuration") ||
        !check(mpv_initialize(mpv),
               "mpv_initialize")) {
        mpv_terminate_destroy(mpv);
        return 1;
    }

    char *version =
        mpv_get_property_string(mpv, "mpv-version");

    char *ffmpeg =
        mpv_get_property_string(mpv, "ffmpeg-version");

    printf("mpv version: %s\n",
           version ? version : "unavailable");

    printf("FFmpeg version: %s\n",
           ffmpeg ? ffmpeg : "unavailable");

    int ok = version != NULL && ffmpeg != NULL;

    mpv_free(version);
    mpv_free(ffmpeg);

    mpv_node list = {0};

    if (mpv_get_property(
            mpv, "decoder-list",
            MPV_FORMAT_NODE, &list) >= 0) {

        if (list.format == MPV_FORMAT_NODE_ARRAY) {
            printf("Available decoders: %d\n",
                   list.u.list->num);

            ok = ok && list.u.list->num > 0;
        } else {
            ok = 0;
        }

        mpv_free_node_contents(&list);
    } else {
        ok = 0;
    }

    const char *cmd[] = {
        "set", "pause", "yes", NULL
    };

    ok = check(mpv_command(mpv, cmd),
               "Command API") && ok;

    mpv_event *event = mpv_wait_event(mpv, 0);

    printf("Event API: %s\n",
           event ? "PASS" : "FAIL");

    ok = ok && event != NULL;

    mpv_terminate_destroy(mpv);

    printf("Player destruction: PASS\n");

    printf("===== RESULT: %s =====\n",
           ok ? "PASS" : "FAIL");

    return ok ? 0 : 1;
}
