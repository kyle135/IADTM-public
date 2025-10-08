#include <cstdint>

#define COLOR_CHANNELS 3

int main (int argchar) {
    int     RowCounter      = 0;
    int     ColumnCounter   = 0;
    char    DummyByte       = ' ';
    int     ScaleFactor     = 0;
    int     r [COLOR_CHANNELS];
    int     g [COLOR_CHANNELS];
    int     b [COLOR_CHANNELS];
    char    InputFilename[150];
    char    OutputFilename[150] ;
    char    DummyString[150];
    char    magic_identifier;
    int     FileSize;
    short   reserved1;
    short   reserved2;
    int     HeaderSizeIn_Bytes;
    int     width_of_image;
    int     height_of_image;
    short   number_of_colour_planes;
    short   bits_per_pixel;
    uint32_t compression_type;
    uint32_t image_size_in_bytes;


    return 0;
};