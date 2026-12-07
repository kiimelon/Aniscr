#include <bzlib.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int main(void)
{
    const unsigned int n = 262144;

    char *src = malloc(n);
    char *dst = malloc(n);

    unsigned int size = n + n / 100 + 601;

    char *compressed = malloc(size);

    if (!src || !dst || !compressed)
        return 1;

    for (unsigned int i = 0; i < n; i++)
        src[i] = (char)((i / 64) % 251);

    int rc = BZ2_bzBuffToBuffCompress(
        compressed, &size, src, n, 9, 0, 30
    );

    if (rc != BZ_OK || size >= n)
        return 2;

    unsigned int decoded = n;

    rc = BZ2_bzBuffToBuffDecompress(
        dst, &decoded, compressed, size, 0, 0
    );

    if (rc != BZ_OK ||
        decoded != n ||
        memcmp(src, dst, n))
        return 3;

    printf("bzip2 version: %s\n", BZ2_bzlibVersion());
    printf("Input: %u bytes\n", n);
    printf("Compressed: %u bytes\n", size);
    printf("Decoded: %u bytes\n", decoded);

    free(compressed);
    free(dst);
    free(src);

    puts("bzip2 lossless round-trip: PASS");

    return 0;
}
