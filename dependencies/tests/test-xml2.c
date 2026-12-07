#include <libxml/parser.h>
#include <libxml/tree.h>
#include <libxml/xpath.h>
#include <stdio.h>
#include <string.h>

int main(void)
{
    const char *sample =
        "<library>"
        "<video codec=\"hevc\">Aniscr</video>"
        "<video codec=\"av1\">AV1</video>"
        "</library>";

    xmlDocPtr doc = xmlReadMemory(
        sample, (int)strlen(sample),
        "sample.xml", NULL, XML_PARSE_NONET
    );

    if (!doc) return 1;

    xmlXPathContextPtr ctx =
        xmlXPathNewContext(doc);

    if (!ctx) return 2;

    xmlXPathObjectPtr result =
        xmlXPathEvalExpression(
            BAD_CAST "/library/video[@codec='hevc']",
            ctx
        );

    if (!result ||
        !result->nodesetval ||
        result->nodesetval->nodeNr != 1)
        return 3;

    xmlChar *value = xmlNodeGetContent(
        result->nodesetval->nodeTab[0]
    );

    if (!value || strcmp((char *)value, "Aniscr"))
        return 4;

    printf("XPath result: %s\n", value);

    xmlFree(value);
    xmlXPathFreeObject(result);
    xmlXPathFreeContext(ctx);
    xmlFreeDoc(doc);

    puts("XML parsing and XPath query: PASS");

    return 0;
}
