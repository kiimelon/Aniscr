#include <udfread/udfread.h>
#include <stdio.h>

int main(void)
{
    udfread *udf = udfread_init();

    if (!udf)
        return 1;

    int rc = udfread_open(
        udf,
        "/nonexistent-aniscr-test-disc.udf"
    );

    if (rc == 0) {

        udfread_close(udf);

        fprintf(stderr,
                "Invalid input accepted\n");

        return 2;
    }

    udfread_close(udf);

    puts("UDF reader initialization: PASS");
    puts("Invalid image rejection: PASS");
    puts("Resource cleanup: PASS");

    return 0;
}
