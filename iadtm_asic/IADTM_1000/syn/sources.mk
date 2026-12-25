# Author: Kyle D. Gilsdorf
# Explicit IADTM_1000 synthesis manifest.
#
# Keep this list limited to the instantiated hierarchy. Recursive source
# discovery previously pulled unrelated CPUs and duplicate module definitions
# into the ASIC build.

PACKAGE_HDL := \
    $(IADTM_IP)/units/math/hdl/math_common_pkg.sv \
    $(IADTM_IP)/units/cpu/mips32_1/hdl/mips32_1_hdl_pkg.sv \
    $(IADTM_IP)/units/cpu/mips32_1/alu/hdl/alu_hdl_pkg.sv \
    $(IADTM_IP)/units/cpu/mips32_1/coprocessor_0/hdl/coprocessor_0_hdl_pkg.sv \
    $(IADTM_IP)/units/cpu/mips32_1/coprocessor_1/hdl/coprocessor_1_hdl_pkg.sv \
    $(IADTM_IP)/units/math/floating_point/hdl/floating_point_hdl_pkg.sv

# The boot ROM's contents: this chip's package, not mips32_1x2's of the same name (make boot_rom).
# The four-core test puts its own program here.
BOOT_ROM_PKG ?= hdl/boot_rom_image_pkg.sv

CPU_HDL := \
    $(IADTM_IP)/units/cpu/mips32_1/hdl/mips32_1_ejtag.sv \
    $(IADTM_IP)/units/cpu/mips32_1/hdl/mips32_1.sv \
    $(IADTM_IP)/units/cpu/mips32_1/alu/hdl/alu.sv \
    $(IADTM_IP)/units/cpu/mips32_1/alu/hdl/alu_add_subtract.sv \
    $(IADTM_IP)/units/cpu/mips32_1/alu/hdl/alu_compare.sv \
    $(IADTM_IP)/units/cpu/mips32_1/alu/hdl/alu_count.sv \
    $(IADTM_IP)/units/cpu/mips32_1/alu/hdl/alu_logical.sv \
    $(IADTM_IP)/units/cpu/mips32_1/alu/hdl/alu_multiply_divide.sv \
    $(IADTM_IP)/units/cpu/mips32_1/alu/hdl/alu_divide.sv \
    $(IADTM_IP)/units/cpu/mips32_1/alu/hdl/alu_multiply.sv \
    $(IADTM_IP)/units/cpu/mips32_1/alu/hdl/alu_fast_add.sv \
    $(IADTM_IP)/units/cpu/mips32_1/alu/hdl/alu_shift.sv \
    $(IADTM_IP)/units/cpu/mips32_1/coprocessor_0/hdl/coprocessor_0.sv \
    $(IADTM_IP)/units/cpu/mips32_1/coprocessor_1/hdl/coprocessor_1.sv \
    $(IADTM_IP)/units/cpu/mips32_1/coprocessor_1/hdl/fp_sqrt.sv \
    $(IADTM_IP)/units/cpu/mips32_1/coprocessor_1/hdl/fp_convert.sv \
    $(IADTM_IP)/units/cpu/mips32_1/coprocessor_1/hdl/fp_convert_d.sv \
    $(IADTM_IP)/units/cpu/mips32_1/data_memory/hdl/data_memory.sv \
    $(IADTM_IP)/units/cpu/mips32_1/instruction_decoder/hdl/instruction_decoder.sv \
    $(IADTM_IP)/units/cpu/mips32_1/instruction_memory/hdl/instruction_memory.sv \
    $(IADTM_IP)/units/cpu/mips32_1/memory_management_unit/hdl/memory_management_unit.sv \
    $(IADTM_IP)/units/cpu/mips32_1/memory_management_unit/hdl/memory_management_unit_r3000.sv \
    $(IADTM_IP)/units/cpu/mips32_1/program_counter/hdl/program_counter.sv \
    $(IADTM_IP)/units/cpu/mips32_1/registers/hdl/registers.sv \
    $(IADTM_IP)/units/cpu/mips32_1x4/hdl/ahb_4_to_1_arbiter.sv \
    $(IADTM_IP)/units/cpu/mips32_1x4/hdl/ahb_n_to_1_arbiter.sv \
    $(IADTM_IP)/units/cpu/mips32_1x4/hdl/icache_4kb.sv \
    $(IADTM_IP)/units/cpu/mips32_1x4/hdl/dcache_4kb.sv \
    $(IADTM_IP)/units/cpu/mips32_1x4/hdl/mips32_1x4_irq_ctrl.sv \
    $(IADTM_IP)/units/cpu/mips32_1x4/hdl/mips32_1x4_debug.sv \
    $(IADTM_IP)/units/cpu/mips32_1x4/hdl/mips32_1x4.sv \
    $(IADTM_IP)/units/cpu/mips32_1x2/hdl/ahb_decoder.sv \
    $(BOOT_ROM_PKG) \
    $(IADTM_IP)/units/cpu/mips32_1x2/hdl/boot_rom_ahb.sv \
    hdl/cache_sram_1r1w.sv \
    hdl/asic_cpu_complex.sv

AHB_HDL := \
    $(IADTM_IP)/units/ahb/periph_top/hdl/periph_top.sv

BASIC_LOGIC_HDL := \
    $(IADTM_IP)/units/basic_synchronous_logic/synchronizer/reset_synchronizer/hdl/reset_synchronizer.sv \
    $(IADTM_IP)/units/basic_combinational_logic/bit_wise/hdl/behavioral_bit_wise_and.sv \
    $(IADTM_IP)/units/basic_combinational_logic/bit_wise/hdl/behavioral_bit_wise_nor.sv \
    $(IADTM_IP)/units/basic_combinational_logic/bit_wise/hdl/behavioral_bit_wise_or.sv \
    $(IADTM_IP)/units/basic_combinational_logic/bit_wise/hdl/behavioral_bit_wise_xor.sv

FIXED_POINT_HDL := \
    $(IADTM_IP)/units/math/fixed_point/hdl/fixed_point_add_subtract.sv \
    $(IADTM_IP)/units/math/fixed_point/hdl/fixed_point_compare.sv \
    $(IADTM_IP)/units/math/fixed_point/hdl/fixed_point_count_leading_ones.sv \
    $(IADTM_IP)/units/math/fixed_point/hdl/fixed_point_count_leading_zeros.sv \
    $(IADTM_IP)/units/math/fixed_point/hdl/fixed_point_divide.sv \
    $(IADTM_IP)/units/math/fixed_point/hdl/fixed_point_multiply.sv \
    $(IADTM_IP)/units/math/fixed_point/hdl/fixed_point_shift_rotate.sv \
    $(IADTM_IP)/units/math/fixed_point/add/hdl/add.sv \
    $(IADTM_IP)/units/math/fixed_point/add/hdl/block_carry_look_ahead_add.sv \
    $(IADTM_IP)/units/math/fixed_point/add/hdl/brent_kung_add.sv \
    $(IADTM_IP)/units/math/fixed_point/add/hdl/carry_look_ahead_add.sv \
    $(IADTM_IP)/units/math/fixed_point/add/hdl/carry_look_ahead_generator.sv \
    $(IADTM_IP)/units/math/fixed_point/add/hdl/carry_save_add.sv \
    $(IADTM_IP)/units/math/fixed_point/add/hdl/carry_select_add.sv \
    $(IADTM_IP)/units/math/fixed_point/add/hdl/carry_skip_add.sv \
    $(IADTM_IP)/units/math/fixed_point/add/hdl/full_add.sv \
    $(IADTM_IP)/units/math/fixed_point/add/hdl/half_add.sv \
    $(IADTM_IP)/units/math/fixed_point/add/hdl/kogge_stone_add.sv \
    $(IADTM_IP)/units/math/fixed_point/add/hdl/reduced_full_add.sv \
    $(IADTM_IP)/units/math/fixed_point/add/hdl/ripple_carry_add.sv \
    $(IADTM_IP)/units/math/fixed_point/compare/hdl/behavioral_compare.sv \
    $(IADTM_IP)/units/math/fixed_point/compare/hdl/compare.sv \
    $(IADTM_IP)/units/math/fixed_point/compare/hdl/parallel_prefix_compare.sv \
    $(IADTM_IP)/units/math/fixed_point/compare/hdl/subtraction_compare.sv \
    $(IADTM_IP)/units/math/fixed_point/count_leading/hdl/count_leading_ones.sv \
    $(IADTM_IP)/units/math/fixed_point/count_leading/hdl/count_leading_zeros.sv \
    $(IADTM_IP)/units/math/fixed_point/divide/hdl/digit_recurrence_divide.sv \
    $(IADTM_IP)/units/math/fixed_point/divide/hdl/divide.sv \
    $(IADTM_IP)/units/math/fixed_point/divide/hdl/goldschmidt_divide.sv \
    $(IADTM_IP)/units/math/fixed_point/divide/hdl/newton_raphson_divide.sv \
    $(IADTM_IP)/units/math/fixed_point/divide/hdl/non_restoring_divide.sv \
    $(IADTM_IP)/units/math/fixed_point/divide/hdl/radix4_srt_divide.sv \
    $(IADTM_IP)/units/math/fixed_point/divide/hdl/restoring_divide.sv \
    $(IADTM_IP)/units/math/fixed_point/multiply/hdl/array_multiplier.sv \
    $(IADTM_IP)/units/math/fixed_point/multiply/hdl/behavioral_multiply.sv \
    $(IADTM_IP)/units/math/fixed_point/multiply/hdl/booth_multiplier.sv \
    $(IADTM_IP)/units/math/fixed_point/multiply/hdl/dadda_multiplier.sv \
    $(IADTM_IP)/units/math/fixed_point/multiply/hdl/karatsuba_multiplier.sv \
    $(IADTM_IP)/units/math/fixed_point/multiply/hdl/multiply.sv \
    $(IADTM_IP)/units/math/fixed_point/multiply/hdl/shift_add_multiplier.sv \
    $(IADTM_IP)/units/math/fixed_point/multiply/hdl/wallace_multiplier.sv \
    $(IADTM_IP)/units/math/fixed_point/shift_rotate/hdl/shift_rotate.sv

FLOATING_POINT_HDL := \
    $(IADTM_IP)/units/math/floating_point/hdl/floating_point.sv \
    $(IADTM_IP)/units/math/floating_point/add_subtract/hdl/floating_point_add_subtract.sv \
    $(IADTM_IP)/units/math/floating_point/compare/hdl/floating_point_compare.sv \
    $(IADTM_IP)/units/math/floating_point/divide/hdl/floating_point_divide.sv \
    $(IADTM_IP)/units/math/floating_point/multiply/hdl/floating_point_multiply.sv

UART_HDL := \
    $(IADTM_IP)/units/axim/axim_uart/hdl/axim_uart.sv \
    $(IADTM_IP)/units/peripheral/uart/hdl/uart_parallel_to_serial.sv \
    $(IADTM_IP)/units/peripheral/uart/hdl/uart_receiver.sv \
    $(IADTM_IP)/units/peripheral/uart/hdl/uart_serial_to_parallel.sv \
    $(IADTM_IP)/units/peripheral/uart/hdl/uart_timing_generator.sv \
    $(IADTM_IP)/units/peripheral/uart/hdl/uart_transmitter.sv

AXI_HDL := \
    $(IADTM_IP)/units/ahb/ahb_to_axim/hdl/ahb_to_axim.sv \
    $(IADTM_IP)/units/axim/axim_xbar/hdl/axim_xbar_fifo.sv \
    $(IADTM_IP)/units/axim/axim_xbar/hdl/axim_xbar_arb.sv \
    $(IADTM_IP)/units/axim/axim_xbar/hdl/axim_xbar_decerr.sv \
    $(IADTM_IP)/units/axim/axim_xbar/hdl/axim_xbar.sv \
    $(IADTM_IP)/units/axim/axim_to_axil/hdl/axim_to_axil.sv

MEMORY_HDL := \
    $(IADTM_IP)/units/axim/axim_sram/hdl/sram_controller.sv \
    $(IADTM_IP)/units/axim/axim_sram/hdl/axim_sram.sv \
    $(IADTM_IP)/units/memory/ddr_arb/hdl/ddr_arb.sv

ALL_HDL := \
    $(PACKAGE_HDL) \
    $(CPU_HDL) \
    $(AHB_HDL) \
    $(BASIC_LOGIC_HDL) \
    $(FIXED_POINT_HDL) \
    $(FLOATING_POINT_HDL) \
    $(AXI_HDL) \
    $(UART_HDL) \
    $(MEMORY_HDL) \
    syn/blackbox_stubs.sv \
    syn/sky130_cell_stubs.sv \
    hdl/sky130_prefix_add.sv \
    hdl/asic_top.sv
