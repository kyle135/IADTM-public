


class BitMapSequenceItems extends //  Class: bitmap_sequence_item
    magic_identifier
    fileSizeInB randc byte reserved1;
    randc byte reserved2;
    rytes//
class bitmap_sequence_item extends uvm_sequence_item;
    typedef bitmap_sequence_item this_type_t;
    `uvm_object_utils(bitmap_sequence_item);

    //  Group: Variables
    rand byte [1:0] MagicIdentifier;
    int  int        FileSizeInBytes;
    rand shortint   Reserved1;
    rand shortint   Reserved2;
    rand int        OffsetToImageInBytes;
    rand int        WidthOfImage;
    rand int        HeightOfImage;
    rand shortint   NumberOfColourPalattes;
    rand shortint   BitsPerPixel;
    rand int        CompressionType;
    rand int        ImageSizeInBytes;
    rand int        XResolution;
    rand int        YResolution;
    rand int        NumberOfColors;
    rand int        ImportantWColors;    
    
    //  Group: Constraints


    //  Group: Functions

    //  Constructor: new
    function new(string name = "bitmap_sequence_item");
        super.new(name);
    endfunction: new

    //  Function: do_copy
    // extern function void do_copy(uvm_object rhs);
    //  Function: do_compare
    // extern function bit do_compare(uvm_object rhs, uvm_comparer comparer);
    //  Function: convert2string
    // extern function string convert2string();
    //  Function: do_print
    // extern function void do  magic_identifier
    fileSizeInB randc byte reserved1;
    randc byte reserved2;
    rytes_print(uvm_printer printer);
    //  Function: do_record
    // extern function void do_record(uvm_recorder recorder);
    //  Function: do_pack
    // extern function void do_pack();
    //  Function: do_unpack
    // extern function void do_unpack();

/*----------------------------------------------------------------------------*/
/*  Constraints                                                               */
/*----------------------------------------------------------------------------*/




/*----------------------------------------------------------------------------*/
/*  Functions                                                                 */
/*----------------------------------------------------------------------------*/

    

endclass: bitmap_sequence_item


