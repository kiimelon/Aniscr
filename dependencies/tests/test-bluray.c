#include <libbluray/bluray.h>
#include <stdio.h>

int main(void)
{
    int major = 0;
    int minor = 0;
    int micro = 0;

    bd_get_version(&major, &minor, &micro);

    printf("libbluray version: %d.%d.%d\n",
           major, minor, micro);

    if (major <= 0)
        return 1;

    BLURAY *bd = bd_init();

    if (!bd)
        return 2;

    puts("Blu-ray context initialization: PASS");

    int rc = bd_open_disc(
        bd,
        "/nonexistent-aniscr-test-bluray",
        NULL
    );

    if (rc != 0) {

        bd_close(bd);

        fprintf(stderr,
                "Invalid disc accepted\n");

        return 3;
    }

    bd_close(bd);

    puts("Invalid disc rejection: PASS");
    puts("Resource cleanup: PASS");

    return 0;
}
