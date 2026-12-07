#include <uchardet/uchardet.h>
#include <stdio.h>
#include <string.h>

int main(void)
{
    const char *sample=
        "这是一个中文字符编码检测测试。"
        "我们需要验证字符编码识别是否正确。"
        "这是使用 UTF-8 保存的文本内容。";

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
