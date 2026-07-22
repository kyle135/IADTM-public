package require ::quartus::jtag 1.0

# Find the programmer attached at the requested physical USB path.
set usb_path "3-2.3"

if {$argc >= 1} {
    set usb_path [lindex $argv 0]
}

set hardware_name ""

foreach hardware [get_hardware_names] {
    puts "Hardware: $hardware"

    if {[string first "\[$usb_path\]" $hardware] >= 0} {
        set hardware_name $hardware
        break
    }
}

if {$hardware_name eq ""} {
    error "USB-Blaster [$usb_path] was not found"
}

# Find the EP4CE6-class device by its IDCODE.
set device_name ""

foreach device [get_device_names -hardware_name $hardware_name] {
    puts "Device: $device"

    if {[string match -nocase {*020f10dd*} $device]} {
        set device_name $device
        break
    }
}

if {$device_name eq ""} {
    error "Device ID 020F10DD was not found on USB-Blaster [$usb_path]"
}

puts "Testing hardware: $hardware_name"
puts "Testing device:   $device_name"

open_device \
    -hardware_name $hardware_name \
    -device_name $device_name

if {[catch {
    device_lock -timeout 10000

    # IDCODE instruction is 0x006.
    # Repeat the explicit IR-write/DR-read sequence to catch instability.
    for {set iteration 1} {$iteration <= 100} {incr iteration} {
        device_ir_shift \
            -ir_value 0x006 \
            -no_captured_ir_value

        set idcode [
            device_dr_shift \
                -length 32 \
                -value_in_hex
        ]

        if {![string match -nocase {*20f10dd} $idcode]} {
            error \
                "Iteration $iteration: expected 020F10DD, received $idcode"
        }
    }

    puts "PASS: 100 explicit IDCODE instruction writes and reads"

    # Put the FPGA in BYPASS. Cyclone IV has a 10-bit IR, and the
    # standard all-ones instruction selects the one-bit BYPASS register.
    device_ir_shift \
        -ir_value 0x3ff \
        -no_captured_ir_value

    set bypass_ones [
        device_dr_shift \
            -length 32 \
            -dr_value FFFFFFFF \
            -value_in_hex
    ]

    puts "BYPASS input  FFFFFFFF"
    puts "BYPASS output $bypass_ones"
    puts "Expected one-TCK delay; normally FFFFFFFE for one TAP"

    device_ir_shift \
        -ir_value 0x3ff \
        -no_captured_ir_value

    set bypass_alt [
        device_dr_shift \
            -length 32 \
            -dr_value AAAAAAAA \
            -value_in_hex
    ]

    puts "BYPASS input  AAAAAAAA"
    puts "BYPASS output $bypass_alt"
    puts "Expected one-TCK delay; normally 55555554 for one TAP"

    device_unlock
    close_device
} message]} {
    catch {device_unlock}
    catch {close_device}

    puts stderr "FAIL: $message"
    exit 1
}
