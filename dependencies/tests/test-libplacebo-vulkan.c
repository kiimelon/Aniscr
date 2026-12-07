#include <stdio.h>
#include <stdint.h>
#include <stdbool.h>

#include <libplacebo/config.h>
#include <libplacebo/log.h>
#include <libplacebo/gpu.h>
#include <libplacebo/vulkan.h>

#ifndef PL_HAVE_VULKAN
#error Vulkan support is missing
#endif

#ifndef PL_HAVE_GLSLANG
#error glslang support is missing
#endif

#ifndef PL_HAVE_OPENGL
#error OpenGL support is missing
#endif

int main(void)
{
    bool ok = false;
    pl_tex tex = NULL;

    pl_log log = pl_log_create(
        PL_API_VER,
        pl_log_params(
            .log_cb = pl_log_simple,
            .log_level = PL_LOG_INFO,
        )
    );

    if (!log)
        return 1;

    pl_vulkan vk = pl_vulkan_create(log, NULL);

    if (!vk) {
        printf("Vulkan context: FAIL\n");
        pl_log_destroy(&log);
        return 1;
    }

    printf("Vulkan context: PASS\n");

    pl_gpu gpu = vk->gpu;

    if (!gpu)
        goto cleanup;

    printf("GPU initialization: PASS\n");

    pl_fmt fmt = pl_find_named_fmt(gpu, "rgba8");

    if (!fmt) {
        printf("RGBA8 texture format: FAIL\n");
        goto cleanup;
    }

    printf("RGBA8 texture format: PASS\n");

    tex = pl_tex_create(gpu, pl_tex_params(
        .w = 4,
        .h = 4,
        .format = fmt,
        .renderable = true,
        .blit_dst = true,
        .host_readable = true,
    ));

    if (!tex) {
        printf("GPU texture creation: FAIL\n");
        goto cleanup;
    }

    printf("GPU texture creation: PASS\n");

    const float color[4] = {
        1.0f, 0.0f, 0.0f, 1.0f
    };

    pl_tex_clear(gpu, tex, color);

    uint8_t pixels[4 * 4 * 4] = {0};

    if (!pl_tex_download(gpu, pl_tex_transfer_params(
            .tex = tex,
            .ptr = pixels,
        ))) {
        printf("GPU texture download: FAIL\n");
        goto cleanup;
    }

    pl_gpu_finish(gpu);

    printf("GPU texture download: PASS\n");

    ok = true;

    for (int i = 0; i < 16; i++) {
        if (pixels[i * 4]     != 255 ||
            pixels[i * 4 + 1] != 0   ||
            pixels[i * 4 + 2] != 0   ||
            pixels[i * 4 + 3] != 255) {
            ok = false;
            break;
        }
    }

    printf("Pixel RGBA: %u %u %u %u\n",
           pixels[0], pixels[1],
           pixels[2], pixels[3]);

    printf("GPU pixel verification: %s\n",
           ok ? "PASS" : "FAIL");

cleanup:

    pl_tex_destroy(gpu, &tex);
    pl_vulkan_destroy(&vk);
    pl_log_destroy(&log);

    printf("===== RESULT: %s =====\n",
           ok ? "PASS" : "FAIL");

    return ok ? 0 : 1;
}
