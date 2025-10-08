

// http://www.jhauser.us/arithmetic/SoftFloat.html

package floating_point_pkg;
    import "DPI-C" function void init();


    // This function multiplies two 128-bit floating point numbers and returns the result
    // as a 128-bit floating point number. The implementation will depend on the specific
    // requirements and the floating point representation used.    
    function fp64_s multiply_fp128;
    // Function parameters
    input fp128_s a;
    input fp128_s b;
    // Local variable to hold the result
    fp64_s result;
    begin
        // Implement the multiplication logic for 128-bit floating point numbers

        // Placeholder for actual multiplication logic
        result = fp64_s'(a) * fp64_s'(b);
        // Perform multiplication and set result

        return result;
    end
    endfunction : multiply_fp128; 

    function fp64_s multiply_fp64;

    endfunction : multiply_fp64;

    function fp32_s multiply_fp32;
        input fp32_s a;
        input fp32_s b;
        begin

        end
    endfunction : subst_fp32;

    function fp16_s subtract_fp16;
        input fp16_s a;
        input fp16_s b;
        begin

        end
    endfunction : subtract_fp16;

    function fp16_s add_fp16;
        input fp16_s a;
        input fp16_s b;
        begin

        end
    endfunction : add_fp16;

    function fp16_s divide_fp16;
        input fp16_s a;
        input fp16_s b;
        begin

        end
    endfunction : divide_fp16;

    function fp16_s multiply_fp16
        input fp16_s a;
        input fp16_s b;
        begin

        end
    endfunction : multiply_fp16;

endpackage : floating_point







//----------------------------------------------
// C++ file
//----------------------------------------------
#include stdio.h
#include iostream
#include svdpi.h

using namespace std;

extern "C" void sv_method();
extern "C" void c_method() {

  printf("  [C-Prog]   Hello World...!\n");
  sv_method();
}



