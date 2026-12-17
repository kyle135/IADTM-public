// Author: Kyle D. Gilsdorf
/**
 * Minimal test - just reach HALT
 */

int main(void) {
    // Do absolutely nothing, just halt
    __asm
        halt
    __endasm;
    
    return 0;
}
