ifndef ENVIRONMENT_MK
ENVIRONMENT_MK := 1

export DESIGN_HOME     := $(PROGRAM_ROOT)/IP
export SIMULATION_HOME := $(PROGRAM_ROOT)/IP
export SYNTHESIS_HOME  := $(PROGRAM_ROOT)/hdl/synthesis
export CHECK_HOME      := $(PROGRAM_ROOT)/hdl/check

.PHONY: all env clean sim_recipe chk_recipe phy_recipe rep_recipe

all: ## clean sim_recipe chk_recipe phy_recipe rep_recipe

env:
	$(eval CLOCK_TIME    = $(shell if [ -e $(PHY_HOME)/.time ]; then cat $(PHY_HOME)/.time; else echo "00"; fi ))
	$(eval CALENDAR_DATE = $(shell if [ -e $(PHY_HOME)/.date ]; then cat $(PHY_HOME)/.date; else echo "00"; fi ))
	@echo "[CLOCK_TIME]    $(CLOCK_TIME)"
	@echo "[CALENDAR_DATE] $(CALENDAR_DATE)"

clean: env
	- find . -name "*.log" -delete
	- find . -name "*.jou" -delete

########################################################################################################################
# Simulation Design
########################################################################################################################
sim_recipe:
	@echo $(SIM_HOME)
	$(MAKE) -C $(SIM_HOME) all

########################################################################################################################
# Check design using lint
########################################################################################################################
chk_recipe:
	$(MAKE) -C $(CHK_HOME) all

########################################################################################################################
# Create design using Vivado Synthesis
########################################################################################################################
phy_recipe:
	$(MAKE) -C $(PHY_HOME) all

endif # ENVIRONMENT_MK
# 	@printf "//                                      _____ ___ __  __ ___ _   _  ____\n"                                >>${FPGA_NAME}.report
# 	@printf "//                                     |_   _|_ _|  \/  |_ _| \ | |/ ___|\n"                               >>${FPGA_NAME}.report
# 	@printf "//                                       | |  | || |\/| || ||  \| | |  _\n"                                >>${FPGA_NAME}.report
# 	@printf "//                                       | |  | || |  | || || |\  | |_| |\n"                               >>${FPGA_NAME}.report
# 	@printf "//                                       |_| |___|_|  |_|___|_| \_|\____|\n"                               >>${FPGA_NAME}.report
# 	@printf "//             :======================:======================:==================:==================:\n"    >>${FPGA_NAME}.report
# 	@printf "//             | Worst Negative Slave | Total Negative Slack | Worst Hold Slack | Total Hold Slack |\n"    >>${FPGA_NAME}.report
# 	@printf "//             :======================:======================:==================:==================:\n"    >>${FPGA_NAME}.report
# 	@printf "//             | %20.3f | %20.3f | %16.3f | %16.3f |\n" "$(WNS)" "$(TNS)" "$(WHS)" "$(THS)"    >>${FPGA_NAME}.report
# 	@printf "//             '----------------------'----------------------'------------------'------------------'\n"    >>${FPGA_NAME}.report
# 	@printf "//                                              ____ ____   ____\n"                                        >>${FPGA_NAME}.report
# 	@printf "//                                             / ___|  _ \ / ___|\n"                                       >>${FPGA_NAME}.report
# 	@printf "//                                            | |   | | | | |\n"                                           >>${FPGA_NAME}.report
# 	@printf "//                                            | |___| |_| | |___\n"                                        >>${FPGA_NAME}.report
# 	@printf "//                                             \____|____/ \____|\n"                                       >>${FPGA_NAME}.report
# 	@printf "//             :===================================================================================:\n"    >>${FPGA_NAME}.report
# 	@printf "//             |                                       TBD                                         |\n"    >>${FPGA_NAME}.report
# 	@printf "//             :===================================================================================:\n"    >>${FPGA_NAME}.report
# 	@printf "//                                           _     ___ _   _ _____\n"                                      >>${FPGA_NAME}.report
# 	@printf "//                                          | |   |_ _| \ | |_   _|   source env/setup_env\n"              >>${FPGA_NAME}.report
# 	@printf "//                                          | |    | ||  \| | | |     cd src/top/chk\n"                    >>${FPGA_NAME}.report
# 	@printf "//                                          | |___ | || |\  | | |     make -B lint_recipe\n"               >>${FPGA_NAME}.report
# 	@printf "//                                          |_____|___|_| \_| |_|\n"                                       >>${FPGA_NAME}.report
# 	@printf "//                \n"                                                                                      >>${FPGA_NAME}.report
# 	@printf "//                            :================:=======:=======:=========:======:\n"                       >>${FPGA_NAME}.report
# 	@printf "//                            | Rules Violated | FATAL | ERROR | WARNING | NOTE |\n"                       >>${FPGA_NAME}.report
# 	@printf "//                            :================:=======:=======:=========:======:\n"                       >>${FPGA_NAME}.report
# 	@printf "//                            | %14d | %5d | %5d | %7d | %4d |\n" "$(LNT_R)" "$(LNT_F)" "$(LNT_E)" "$(LNT_W)" "$(LNT_N)"                      >>${FPGA_NAME}.report
# 	@printf "//                            '----------------'-------'-------'---------'------'"                         >>${FPGA_NAME}.report

else

endif
