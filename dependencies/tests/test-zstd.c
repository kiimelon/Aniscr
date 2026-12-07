#include <zstd.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int main(void)
{
    const size_t n = 1024 * 1024;

    unsigned char *src = malloc(n);
    unsigned char *dst = malloc(n);

    size_t bound = ZSTD_compressBound(n);

    void *compressed = malloc(bound);

    if (!src || !dst || !compressed)
        return 1;

    for (size_t i = 0; i < n; i++)
        src[i] = (unsigned char)((i / 128) % 251);

    ZSTD_CCtx *ctx = ZSTD_createCCtx();

    if (!ctx)
        return 2;

    size_t result = ZSTD_CCtx_setParameter(
        ctx, ZSTD_c_compressionLevel, 3
    );

    if (ZSTD_isError(result))
        return 3;

    result = ZSTD_CCtx_setParameter(
        ctx, ZSTD_c_nbWorkers, 2
    );

    if (ZSTD_isError(result)) {
        fprintf(stderr, "%s\n", ZSTD_getErrorName(result));
        return 4;
    }

    size_t size = ZSTD_compress2(
        ctx, compressed, bound, src, n
    );

    if (ZSTD_isError(size) || size >= n)
        return 5;

    size_t decoded = ZSTD_decompress(
        dst, n, compressed, size
    );

    if (ZSTD_isError(decoded) ||
        decoded != n ||
        memcmp(src, dst, n))
        return 6;

    printf("Zstandard version: %s\n",
           ZSTD_versionString());

    printf("Input: %zu bytes\n", n);
    printf("Compressed: %zu bytes\n", size);
    printf("Decoded: %zu bytes\n", decoded);

    ZSTD_freeCCtx(ctx);

    free(compressed);
    free(dst);
    free(src);

    puts("Multithreading configuration: PASS");
    puts("Zstandard lossless round-trip: PASS");

    return 0;
}
