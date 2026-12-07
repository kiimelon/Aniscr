#include <tiffio.h>
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include <unistd.h>

int main(void)
{
    char path[]="/tmp/aniscr-tiff-XXXXXX";

    int fd=mkstemp(path);
    if(fd<0) return 1;
    close(fd);

    TIFF *t=TIFFOpen(path,"w");
    if(!t) return 2;

    TIFFSetField(t,TIFFTAG_IMAGEWIDTH,32);
    TIFFSetField(t,TIFFTAG_IMAGELENGTH,32);
    TIFFSetField(t,TIFFTAG_SAMPLESPERPIXEL,1);
    TIFFSetField(t,TIFFTAG_BITSPERSAMPLE,8);
    TIFFSetField(t,TIFFTAG_ROWSPERSTRIP,8);
    TIFFSetField(t,TIFFTAG_PLANARCONFIG,PLANARCONFIG_CONTIG);
    TIFFSetField(t,TIFFTAG_PHOTOMETRIC,PHOTOMETRIC_MINISBLACK);
    TIFFSetField(t,TIFFTAG_COMPRESSION,COMPRESSION_ADOBE_DEFLATE);

    uint8_t row[32];

    for(int y=0;y<32;y++){

        for(int x=0;x<32;x++)
            row[x]=(uint8_t)(x+y);

        if(TIFFWriteScanline(t,row,y,0)<0)
            return 3;
    }

    TIFFClose(t);

    t=TIFFOpen(path,"r");
    if(!t) return 4;

    uint32_t w=0,h=0;

    TIFFGetField(t,TIFFTAG_IMAGEWIDTH,&w);
    TIFFGetField(t,TIFFTAG_IMAGELENGTH,&h);

    if(w!=32 || h!=32) return 5;

    for(int y=0;y<32;y++){

        if(TIFFReadScanline(t,row,y,0)<0)
            return 6;

        for(int x=0;x<32;x++)
            if(row[x]!=(uint8_t)(x+y))
                return 7;
    }

    TIFFClose(t);
    unlink(path);

    puts("TIFF Deflate round-trip: PASS");

    printf("JPEG codec: %s\n",
        TIFFIsCODECConfigured(COMPRESSION_JPEG)
        ?"enabled":"unavailable");

    return 0;
}
