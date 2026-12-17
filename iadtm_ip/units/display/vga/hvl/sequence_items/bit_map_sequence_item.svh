// Author: Kyle D. Gilsdorf


`ifndef BITMAP_SEQUENCE_ITEM_SVH
`define BITMAP_SEQUENCE_ITEM_SVH

//------------------------------------------------------------------------------
// Class: bitmap_sequence_item
// Description:
//   UVM sequence item representing a Windows BMP file header and
//   BITMAPINFOHEADER DIB header.  Fields and constraints follow the BMP
//   specification (little-endian, 54-byte combined header for 24/32-bpp).
//------------------------------------------------------------------------------
class bitmap_sequence_item extends uvm_sequence_item;
    typedef bitmap_sequence_item this_type_t;
    `uvm_object_utils(bitmap_sequence_item)

    //--------------------------------------------------------------------------
    // Variables — BMP file header (14 bytes) + BITMAPINFOHEADER (40 bytes)
    //--------------------------------------------------------------------------
    rand logic [15:0]  MagicIdentifier;      // "BM" = 16'h424D
    rand int unsigned  FileSizeInBytes;      // Total file size in bytes
    rand shortint      Reserved1;            // Must be 0
    rand shortint      Reserved2;            // Must be 0
    rand int unsigned  OffsetToImageInBytes; // Byte offset to pixel data
    // BITMAPINFOHEADER fields
    rand int unsigned  WidthOfImage;         // Image width in pixels
    rand int unsigned  HeightOfImage;        // Image height in pixels (+ = bottom-up)
    rand shortint      NumberOfColourPlanes; // Must be 1
    rand shortint      BitsPerPixel;         // Colour depth: 1,4,8,16,24,32
    rand int unsigned  CompressionType;      // 0=BI_RGB, 1=BI_RLE8, 2=BI_RLE4
    rand int unsigned  ImageSizeInBytes;     // Pixel data size (0 for BI_RGB)
    rand int           XResolution;          // Horizontal pixels-per-metre
    rand int           YResolution;          // Vertical pixels-per-metre
    rand int unsigned  NumberOfColors;       // Colours in palette (0 = all)
    rand int unsigned  ImportantColors;      // Important colours (0 = all)

    //--------------------------------------------------------------------------
    // Constraints
    //--------------------------------------------------------------------------

    // Magic bytes must always be "BM"
    constraint c_magic        { MagicIdentifier     == 16'h424D; }

    // Reserved fields must be zero per the BMP specification
    constraint c_reserved     { Reserved1 == 0; Reserved2 == 0; }

    // Pixel data starts after the 54-byte combined header; allow up to 1 KB of
    // optional colour table space on top of that
    constraint c_offset       { OffsetToImageInBytes inside {[54 : 54+1024]}; }

    // Sane image dimensions: 1..4096 pixels in each axis
    constraint c_dims         { WidthOfImage  inside {[1:4096]};
                                 HeightOfImage inside {[1:4096]}; }

    // The BMP spec requires exactly one colour plane
    constraint c_planes       { NumberOfColourPlanes == 1; }

    // Only the standard bit depths are valid
    constraint c_bpp          { BitsPerPixel inside {1, 4, 8, 16, 24, 32}; }

    // Compression: BI_RGB (0), BI_RLE8 (1) for 8-bpp, BI_RLE4 (2) for 4-bpp
    constraint c_compress     { CompressionType inside {0, 1, 2}; }

    // For BI_RGB the image-size field may legally be 0; for RLE it must be > 0
    constraint c_imgsize      { if (CompressionType == 0) ImageSizeInBytes == 0;
                                 else                      ImageSizeInBytes >= 1; }

    // The file must be large enough to hold the pixel data
    constraint c_filesize     { FileSizeInBytes >= OffsetToImageInBytes; }

    // A palette with 0 entries means "use all colours for this bit depth"
    constraint c_ncolors      { NumberOfColors <= (1 << BitsPerPixel); }

    // RLE is only defined for 8-bpp (RLE8) and 4-bpp (RLE4)
    constraint c_rle_bpp      { if (CompressionType == 1) BitsPerPixel == 8;
                                 if (CompressionType == 2) BitsPerPixel == 4; }

    //--------------------------------------------------------------------------
    // Constructor
    //--------------------------------------------------------------------------
    function new(string name = "bitmap_sequence_item");
        super.new(name);
    endfunction : new

    //--------------------------------------------------------------------------
    // do_copy
    //--------------------------------------------------------------------------
    function void do_copy(uvm_object rhs);
        bitmap_sequence_item rhs_cast;
        super.do_copy(rhs);
        if (!$cast(rhs_cast, rhs))
            `uvm_fatal(get_name(), "do_copy: type mismatch")
        MagicIdentifier      = rhs_cast.MagicIdentifier;
        FileSizeInBytes      = rhs_cast.FileSizeInBytes;
        Reserved1            = rhs_cast.Reserved1;
        Reserved2            = rhs_cast.Reserved2;
        OffsetToImageInBytes = rhs_cast.OffsetToImageInBytes;
        WidthOfImage         = rhs_cast.WidthOfImage;
        HeightOfImage        = rhs_cast.HeightOfImage;
        NumberOfColourPlanes = rhs_cast.NumberOfColourPlanes;
        BitsPerPixel         = rhs_cast.BitsPerPixel;
        CompressionType      = rhs_cast.CompressionType;
        ImageSizeInBytes     = rhs_cast.ImageSizeInBytes;
        XResolution          = rhs_cast.XResolution;
        YResolution          = rhs_cast.YResolution;
        NumberOfColors       = rhs_cast.NumberOfColors;
        ImportantColors      = rhs_cast.ImportantColors;
    endfunction : do_copy

    //--------------------------------------------------------------------------
    // do_compare
    //--------------------------------------------------------------------------
    function bit do_compare(uvm_object rhs, uvm_comparer comparer);
        bitmap_sequence_item rhs_cast;
        bit result;
        result = super.do_compare(rhs, comparer);
        if (!$cast(rhs_cast, rhs)) return 0;
        result &= (MagicIdentifier      === rhs_cast.MagicIdentifier);
        result &= (FileSizeInBytes      === rhs_cast.FileSizeInBytes);
        result &= (WidthOfImage         === rhs_cast.WidthOfImage);
        result &= (HeightOfImage        === rhs_cast.HeightOfImage);
        result &= (BitsPerPixel         === rhs_cast.BitsPerPixel);
        result &= (CompressionType      === rhs_cast.CompressionType);
        result &= (ImageSizeInBytes     === rhs_cast.ImageSizeInBytes);
        return result;
    endfunction : do_compare

    //--------------------------------------------------------------------------
    // convert2string
    //--------------------------------------------------------------------------
    function string convert2string();
        return $sformatf(
            "BMP: magic=0x%04X size=%0dB W=%0d H=%0d bpp=%0d compress=%0d offset=%0d",
            MagicIdentifier, FileSizeInBytes,
            WidthOfImage, HeightOfImage,
            BitsPerPixel, CompressionType, OffsetToImageInBytes);
    endfunction : convert2string

endclass : bitmap_sequence_item

`endif // BITMAP_SEQUENCE_ITEM_SVH


