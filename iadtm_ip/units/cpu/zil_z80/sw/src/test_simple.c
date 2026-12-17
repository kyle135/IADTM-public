// Author: Kyle D. Gilsdorf
//  Simple instruction test
void main(void) {
    unsigned char a = 0x42;
    unsigned char b = 0x55;
    unsigned char c = a + b;
    
    __asm
        halt
    __endasm;
}
