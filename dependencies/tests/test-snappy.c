#include <snappy-c.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int main(void)
{
    const size_t n = 262144;

    char *src = malloc(n);
    char *dst = malloc(n);

    size_t bound = snappy_max_compressed_length(n);

    char *compressed = malloc(bound);

    if (!src || !dst || !compressed)
        return 1;

    for (size_t i = 0; i < n; i++)
        src[i] = (char)((i / 64) % 251);

    size_t size = bound;

    if (snappy_compress(
        src, n, compressed, &size
    ) != SNAPPY_OK)
        return 2;

    if (size >= n)
        return 3;

    if (snappy_validate_compressed_buffer(
        compressed, size
    ) != SNAPPY_OK)
        return 4;

    size_t decoded = n;

    if (snappy_uncompress(
        compressed, size, dst, &decoded
    ) != SNAPPY_OK)
        return 5;

    if (decoded != n || memcmp(src, dst, n))
        return 6;

    printf("Input: %zu bytes\n", n);
    printf("Compressed: %zu bytes\n", size);
    printf("Decoded: %zu bytes\n", decoded);

    free(compressed);
    free(dst);
    free(src);

    puts("Snappy lossless round-trip: PASS");

    return 0;
}
