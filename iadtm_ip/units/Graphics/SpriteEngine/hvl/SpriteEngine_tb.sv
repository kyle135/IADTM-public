


module SpriteEngine_tb (


);


    bit[31:0] RegisterReadData;


    initial begin
        Wishbone_WriteRegister ( );


        RegisterReadData = Wishbone_ReadRegister ( );
    
    end




endmodule : SpriteEngine_tb