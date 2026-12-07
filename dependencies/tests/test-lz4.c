#include <lz4.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int main(void)
{
    enum { N = 262144 };

    char *src = malloc(N);
    char *dst = malloc(N);

    int bound = LZ4_compressBound(N);

    char *compressed = malloc(bound);

    if (!src || !dst || !compressed)
        return 1;

    for (int i = 0; i < N; i++)
        src[i] = (char)((i / 64) % 251);

    int size = LZ4_compress_default(
        src, compressed, N, bound
    );

    if (size <= 0 || size >= N)
        return 2;

    int decoded = LZ4_decompress_safe(
        compressed, dst, size, N
    );

    if (decoded != N || memcmp(src, dst, N))
        return 3;

    printf("LZ4 version: %s\n", LZ4_versionString());
    printf("Input: %d bytes\n", N);
    printf("Compressed: %d bytes\n", size);
    printf("Decoded: %d bytes\n", decoded);

    free(compressed);
    free(dst);
    free(src);

    puts("LZ4 lossless round-trip: PASS");

    return 0;
}
