#include <stdio.h>
#include <stdint.h>
#include <inttypes.h>
#include <xxhash.h>

int main(void)
{
    unsigned version = XXH_versionNumber();

    printf("===== xxHash API Test =====\n");

    printf("Version: %u.%u.%u\n",
           version / 10000,
           (version / 100) % 100,
           version % 100);

    uint32_t h32 = XXH32("", 0, 0);
    uint64_t h64 = XXH64("", 0, 0);

    int ok32 = h32 == UINT32_C(0x02CC5D05);
    int ok64 = h64 == UINT64_C(0xEF46DB3751D8E999);

    printf("XXH32: %08" PRIx32 " %s\n",
           h32, ok32 ? "PASS" : "FAIL");

    printf("XXH64: %016" PRIx64 " %s\n",
           h64, ok64 ? "PASS" : "FAIL");

    printf("===== RESULT: %s =====\n",
           ok32 && ok64 ? "PASS" : "FAIL");

    return ok32 && ok64 ? 0 : 1;
}
