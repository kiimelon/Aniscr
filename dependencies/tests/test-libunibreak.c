#include <stdio.h>
#include <linebreak.h>

int main(void)
{
    const utf32_t chinese[] = {
        0x4E2D, 0x6587, 0x5B57, 0x5E55
    };

    const utf32_t english[] = {
        'A', ' ', 'B'
    };

    char zh[4] = {0};
    char en[3] = {0};

    init_linebreak();

    set_linebreaks_utf32(chinese, 4, "zh", zh);
    set_linebreaks_utf32(english, 3, "en", en);

    int zh_ok =
        zh[0] == LINEBREAK_ALLOWBREAK &&
        zh[1] == LINEBREAK_ALLOWBREAK &&
        zh[2] == LINEBREAK_ALLOWBREAK &&
        zh[3] == LINEBREAK_INDETERMINATE;

    int en_ok =
        en[0] == LINEBREAK_NOBREAK &&
        en[1] == LINEBREAK_ALLOWBREAK &&
        en[2] == LINEBREAK_INDETERMINATE;

    printf("===== libunibreak API Test =====\n");
    printf("Chinese line breaking: %s\n",
           zh_ok ? "PASS" : "FAIL");
    printf("English line breaking: %s\n",
           en_ok ? "PASS" : "FAIL");

    printf("===== RESULT: %s =====\n",
           zh_ok && en_ok ? "PASS" : "FAIL");

    return zh_ok && en_ok ? 0 : 1;
}
