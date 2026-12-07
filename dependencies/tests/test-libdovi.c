#include <stdio.h>
#include <stdint.h>
#include <libdovi/rpu_parser.h>

int main(void)
{
    printf("===== libdovi C API Test =====\n");

    printf("Version: %d.%d.%d\n",
           RPU_PARSER_MAJOR,
           RPU_PARSER_MINOR,
           RPU_PARSER_PATCH);

    const uint8_t invalid_rpu[] = {
        0x00, 0x00, 0x00, 0x00
    };

    DoviRpuOpaque *rpu =
        dovi_parse_rpu(invalid_rpu, sizeof(invalid_rpu));

    if (!rpu) {
        fprintf(stderr, "RPU object creation: FAIL\n");
        return 1;
    }

    const char *error = dovi_rpu_get_error(rpu);

    int ok = error != NULL;

    printf("RPU object creation: PASS\n");
    printf("Invalid RPU rejection: %s\n",
           ok ? "PASS" : "FAIL");

    if (error)
        printf("Parser error: %s\n", error);

    dovi_rpu_free(rpu);

    printf("Memory release: completed\n");
    printf("===== RESULT: %s =====\n",
           ok ? "PASS" : "FAIL");

    return ok ? 0 : 1;
}
