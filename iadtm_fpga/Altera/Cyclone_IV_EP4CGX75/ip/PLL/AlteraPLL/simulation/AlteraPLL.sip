set_global_assignment -entity "AlteraPLL" -library "lib_AlteraPLL" -name IP_TOOL_NAME "Qsys"
set_global_assignment -entity "AlteraPLL" -library "lib_AlteraPLL" -name IP_TOOL_VERSION "24.1"
set_global_assignment -entity "AlteraPLL" -library "lib_AlteraPLL" -name IP_TOOL_ENV "Qsys"
set_global_assignment -library "lib_AlteraPLL" -name SPD_FILE [file join $::quartus(sip_path) "../AlteraPLL.spd"]
set_global_assignment -library "lib_AlteraPLL" -name MISC_FILE [file join $::quartus(sip_path) "../../AlteraPLL.qsys"]

set_global_assignment -library "lib_AlteraPLL" -name MISC_FILE [file join $::quartus(sip_path) "AlteraPLL.v"]
set_global_assignment -library "lib_AlteraPLL" -name MISC_FILE [file join $::quartus(sip_path) "submodules/AlteraPLL_altclkctrl_0.v"]
