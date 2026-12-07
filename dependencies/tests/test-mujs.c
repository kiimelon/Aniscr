#include <mujs.h>
#include <stdio.h>

int main(void)
{
    js_State *J = js_newstate(NULL, NULL, 0);

    if (!J) return 1;

    const char *script =
        "var result = 0;"
        "for(var i=1;i<=10000;i++){result+=i;}";

    if (js_dostring(J, script))
        return 2;

    js_getglobal(J, "result");

    double result = js_tonumber(J, -1);

    if (result != 50005000.0)
        return 3;

    printf("JavaScript result: %.0f\n", result);

    js_pop(J, 1);
    js_freestate(J);

    puts("JavaScript execution: PASS");

    return 0;
}
