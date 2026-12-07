#include <stdio.h>
#include <string.h>

#include <hb.h>
#include <hb-ft.h>
#include <hb-gpu.h>
#include <hb-raster.h>
#include <hb-vector.h>
#include <hb-subset.h>

int main(void)
{
    int ok = 1;

    printf("===== HarfBuzz Static Library Test =====\n");
    printf("Version: %s\n", hb_version_string());

    ok &= strcmp(hb_version_string(), "15.2.0") == 0;

    /* Core */
    hb_buffer_t *buffer = hb_buffer_create();
    hb_buffer_add_utf8(buffer, "Aniscr", -1, 0, -1);
    hb_buffer_guess_segment_properties(buffer);

    int core_ok = hb_buffer_get_length(buffer) == 6;
    printf("libharfbuzz: %s\n", core_ok ? "PASS" : "FAIL");
    ok &= core_ok;
    hb_buffer_destroy(buffer);

    /* GPU */
    hb_gpu_draw_t *gpu = hb_gpu_draw_create_or_fail();
    printf("libharfbuzz-gpu: %s\n", gpu ? "PASS" : "FAIL");
    ok &= gpu != NULL;
    if (gpu)
        hb_gpu_draw_destroy(gpu);

    /* Raster */
    hb_raster_draw_t *raster = hb_raster_draw_create_or_fail();
    printf("libharfbuzz-raster: %s\n", raster ? "PASS" : "FAIL");
    ok &= raster != NULL;
    if (raster)
        hb_raster_draw_destroy(raster);

    /* Vector */
    hb_vector_draw_t *vector =
        hb_vector_draw_create_or_fail(HB_VECTOR_FORMAT_SVG);

    printf("libharfbuzz-vector: %s\n", vector ? "PASS" : "FAIL");
    ok &= vector != NULL;
    if (vector)
        hb_vector_draw_destroy(vector);

    /* Subset */
    hb_subset_input_t *subset =
        hb_subset_input_create_or_fail();

    printf("libharfbuzz-subset: %s\n", subset ? "PASS" : "FAIL");
    ok &= subset != NULL;
    if (subset)
        hb_subset_input_destroy(subset);

    printf("\n===== RESULT: %s =====\n", ok ? "PASS" : "FAIL");

    return ok ? 0 : 1;
}
