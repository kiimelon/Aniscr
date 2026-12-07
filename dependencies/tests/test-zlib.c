#include <zlib.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int main(void)
{
    const uLong n = 262144;

    Bytef *src = malloc(n);
    Bytef *dst = malloc(n);

    uLongf size = compressBound(n);

    Bytef *compressed = malloc(size);

    if (!src || !dst || !compressed)
        return 1;

    for (uLong i = 0; i < n; i++)
        src[i] = (Bytef)((i / 64) % 251);

    if (compress2(
        compressed, &size, src, n, 6
    ) != Z_OK)
        return 2;

    if (size >= n)
        return 3;

    uLongf decoded = n;

    if (uncompress(
        dst, &decoded, compressed, size
    ) != Z_OK)
        return 4;

    if (decoded != n || memcmp(src, dst, n))
        return 5;

    uLong crc = crc32(
        0, (const Bytef *)"123456789", 9
    );

    if (crc != 0xcbf43926UL)
        return 6;

    printf("zlib version: %s\n", zlibVersion());
    printf("Input: %lu bytes\n", n);
    printf("Compressed: %lu bytes\n", size);
    printf("Decoded: %lu bytes\n", decoded);

    free(compressed);
    free(dst);
    free(src);

    puts("CRC32 known-answer test: PASS");
    puts("zlib lossless round-trip: PASS");

    return 0;
}
