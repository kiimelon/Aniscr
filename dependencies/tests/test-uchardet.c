#include <uchardet/uchardet.h>
#include <stdio.h>
#include <string.h>

int main(void)
{
    const char *sample=
        "\350\277\231\346\230\257\344\270\200\344\270\252\344\270\255\346\226\207\345\255\227\347\254\246\347\274\226\347\240\201\346\243\200\346\265\213\346\265\213\350\257\225\343\200\202"
        "\346\210\221\344\273\254\351\234\200\350\246\201\351\252\214\350\257\201\345\255\227\347\254\246\347\274\226\347\240\201\350\257\206\345\210\253\346\230\257\345\220\246\346\255\243\347\241\256\343\200\202"
        "\350\277\231\346\230\257\344\275\277\347\224\250 UTF-8 \344\277\235\345\255\230\347\232\204\346\226\207\346\234\254\345\206\205\345\256\271\343\200\202";

    uchardet_t detector=uchardet_new();

    if(!detector) return 1;

    for(int i=0;i<64;i++){

        if(uchardet_handle_data(
            detector,sample,strlen(sample)
        )) return 2;

    }

    uchardet_data_end(detector);

    const char *encoding=
        uchardet_get_charset(detector);

    printf("Detected encoding: %s\n",encoding);

    int ok=strcmp(encoding,"UTF-8")==0;

    uchardet_delete(detector);

    if(!ok) return 3;

    puts("UTF-8 encoding detection: PASS");

    return 0;
}
