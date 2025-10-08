export FPGA_NAME = FPGA_NAME

export PHY_HOME  = ${WORK}/phy
export SYN_DIR   = ${PHY_HOME}/syn
export OPT_DIR   = ${PHY_HOME}/opt
export PLC_DIR   = ${PHY_HOME}/plc
export RTE_DIR   = ${PHY_HOME}/rte
export PHY_DIR   = ${PHY_HOME}/phy
export BIT_DIR   = ${PHY_HOME}/bit

export SYN_CLOCK_TIME     = $(shell if [ -e .time ]; then cat .time; else echo "00"; fi )
export SYN_CALENDAR_DATE  = $(shell if [ -e .date ]; then cat .date; else echo "00"; fi )
export SYN_MINUTE         = $(shell cat .time | cut -c 3,4)
export SYN_HOUR           = $(shell cat .time | cut -c 1,2)
export SYN_DAY            = $(shell cat .date | cut -c 3,4)
export SYN_MONTH          = $(shell cat .date | cut -c 1,2)
export SYN_YEAR           = $(shell cat .date | cut -c 5,6)

export OPT_CLOCK_TIME     = $(shell if [ -e ${OPT_DIR}/.time ]; then cat ${OPT_DIR}/.time; else echo "00"; fi )
export PLC_CLOCK_TIME     = $(shell if [ -e ${PLC_DIR}/.time ]; then cat ${PLC_DIR}/.time; else echo "00"; fi )
export RTE_CLOCK_TIME     = $(shell if [ -e ${RTE_DIR}/.time ]; then cat ${RTE_DIR}/.time; else echo "00"; fi )
export PHY_CLOCK_TIME     = $(shell if [ -e ${PHY_DIR}/.time ]; then cat ${PHY_DIR}/.time; else echo "00"; fi )
export BIT_CLOCK_TIME     = $(shell if [ -e ${BIT_DIR}/.time ]; then cat ${BIT_DIR}/.time; else echo "00"; fi )

export OPT_CALENDAR_DATE  = $(shell if [ -e ${OPT_DIR}/.date ]; then cat ${OPT_DIR}/.date; else echo "00"; fi )
export PLC_CALENDAR_DATE  = $(shell if [ -e ${PLC_DIR}/.date ]; then cat ${PLC_DIR}/.date; else echo "00"; fi )
export RTE_CALENDAR_DATE  = $(shell if [ -e ${RTE_DIR}/.date ]; then cat ${RTE_DIR}/.date; else echo "00"; fi )
export PHY_CALENDAR_DATE  = $(shell if [ -e ${PHY_DIR}/.date ]; then cat ${PHY_DIR}/.date; else echo "00"; fi )
export BIT_CALENDAR_DATE  = $(shell if [ -e ${BIT_DIR}/.date ]; then cat ${BIT_DIR}/.date; else echo "00"; fi )

export SYN_OUT_DIR   = ${SYN_DIR}/run/${FPGA_NAME}_${SYN_CALENDAR_DATE}_${SYN_CLOCK_TIME}
export OPT_OUT_DIR   = ${OPT_DIR}/run/${FPGA_NAME}_${OPT_CALENDAR_DATE}_${OPT_CLOCK_TIME}
export PLC_OUT_DIR   = ${PLC_DIR}/run/${FPGA_NAME}_${PLC_CALENDAR_DATE}_${PLC_CLOCK_TIME}
export RTE_OUT_DIR   = ${RTE_DIR}/run/${FPGA_NAME}_${RTE_CALENDAR_DATE}_${RTE_CLOCK_TIME}
export PHY_OUT_DIR   = ${PHY_DIR}/run/${FPGA_NAME}_${PHY_CALENDAR_DATE}_${PHY_CLOCK_TIME}
export BIT_OUT_DIR   = ${BIT_DIR}/run/${FPGA_NAME}_${BIT_CALENDAR_DATE}_${BIT_CLOCK_TIME}

all: clean pre_all syn_recipe opt_recipe plc_recipe rte_recipe phy_recipe bit_recipe

clean :
	- rm -rf *.log
	- rm -rf *.jou
	- rm -rf project_*

pre_all :
	- rm -rf .time .date
	date +%H%M        > .time
	date +%m%d%y      > .date

########################################################################################################################
# Synthesize a design using Vivado Synthesis
########################################################################################################################
syn_recipe : pre_syn syn post_syn

pre_syn : 
	- rm -rf .synth.done
	- rm -rf ${SYN_DIR}/run/*
	- mkdir ${SYN_OUT_DIR}
	cp .time ${SYN_OUT_DIR}/.time
	cp .date ${SYN_OUT_DIR}/.date
	- mkdir ${SYN_OUT_DIR}/rep
	- mkdir ${SYN_OUT_DIR}/hdl
	- mkdir ${SYN_OUT_DIR}/xci
	- mkdir ${SYN_OUT_DIR}/xdc
	- mkdir ${SYN_OUT_DIR}/scr
	cp -L -p -r ${SYN_DIR}/scr/* ${SYN_OUT_DIR}/scr/.
	chmod -R 777 ${SYN_OUT_DIR}/*

syn :
	nc run \
		-Ir \
		-autokill 5000m \
		-p high \
		-r RAM/32000 \
		-r+ CORES/8 \
		-r+ SLOTS/8 \
		-J "${FPGA_NAME} Synthesis Run" \
		-rundir "${SYN_OUT_DIR}" \
		-ep \
			vivado \
				-mode batch \
				-source ${SYN_OUT_DIR}/scr/syn.tcl  

post_syn :
	- mkdir -p ${OPT_DIR}/dcp
	cp  ${SYN_OUT_DIR}/rep/${FPGA_NAME}_post_syn.dcp ${OPT_DIR}/dcp/.
	cp  ${SYN_OUT_DIR}/.time ${OPT_DIR}/.time
	cp  ${SYN_OUT_DIR}/.date ${OPT_DIR}/.date
	touch .synth.done

########################################################################################################################
# Optimize the current netlist. This will perform the retarget, propconst, and sweep optimizations by default.
########################################################################################################################
opt_recipe : pre_opt opt post_opt

pre_opt:
	- rm -rf .optimize.done
	- mkdir ${OPT_OUT_DIR}
	- mkdir ${OPT_OUT_DIR}/rep
	- mkdir ${OPT_OUT_DIR}/dcp
	- mkdir ${OPT_OUT_DIR}/xdc
	- mkdir ${OPT_OUT_DIR}/scr
	cp -L -p -r ${OPT_DIR}/scr/* ${OPT_OUT_DIR}/scr/.
	cp -L -p -r ${OPT_DIR}/dcp/* ${OPT_OUT_DIR}/dcp/.
	cp -L -p -r ${OPT_DIR}/.time ${OPT_OUT_DIR}/.time
	cp -L -p -r ${OPT_DIR}/.date ${OPT_OUT_DIR}/.date

opt:
	nc run \
		-Ir \
		-autokill 5000m \
		-p high \
		-r RAM/32000 \
		-r+ CORES/8 \
		-r+ SLOTS/8 \
		-J "${FPGA_NAME} Optimization Run" \
		-rundir "${OPT_OUT_DIR}" \
		-ep \
			vivado \
				-mode batch \
				-source ${OPT_OUT_DIR}/scr/opt.tcl

post_opt:
	- mkdir -p ${PLC_DIR}/dcp
	cp  ${OPT_OUT_DIR}/rep/${FPGA_NAME}_post_opt_syn.dcp ${PLC_DIR}/dcp/.
	cp  ${OPT_OUT_DIR}/.time ${PLC_DIR}/.time
	cp  ${OPT_OUT_DIR}/.date ${PLC_DIR}/.date
	touch .optimize.done

########################################################################################################################
# Automatically place the ports and leaf-level instances.
########################################################################################################################
plc_recipe : pre_plc plc post_plc

pre_plc :
	- rm -rf .place.done
	- mkdir ${PLC_OUT_DIR}
	- mkdir ${PLC_OUT_DIR}/rep
	- mkdir ${PLC_OUT_DIR}/dcp
	- mkdir ${PLC_OUT_DIR}/xdc
	- mkdir ${PLC_OUT_DIR}/scr
	cp -L -p -r ${PLC_DIR}/scr/* ${PLC_OUT_DIR}/scr/.
	cp -L -p -r ${PLC_DIR}/dcp/* ${PLC_OUT_DIR}/dcp/.
	cp -L -p -r ${PLC_DIR}/.time ${PLC_OUT_DIR}/.time
	cp -L -p -r ${PLC_DIR}/.date ${PLC_OUT_DIR}/.date

plc :
	nc run \
		-Ir \
		-autokill 5000m \
		-p high \
		-r RAM/32000 \
		-r+ CORES/8 \
		-r+ SLOTS/8 \
		-J "${FPGA_NAME} Placement Run" \
		-rundir "${PLC_OUT_DIR}" \
		-ep \
			vivado \
				-mode batch \
				-source ${PLC_OUT_DIR}/scr/plc.tcl

post_plc :
	- mkdir -p ${RTE_DIR}/dcp
	cp  ${PLC_OUT_DIR}/rep/${FPGA_NAME}_post_plc_opt_syn.dcp ${RTE_DIR}/dcp/.
	cp  ${PLC_OUT_DIR}/.time ${RTE_DIR}/.time
	cp  ${PLC_OUT_DIR}/.date ${RTE_DIR}/.date
	touch .place.done

########################################################################################################################
# Route the current design.
########################################################################################################################
rte_recipe : pre_rte rte post_rte

pre_rte :
	- rm -rf .route.done
	- mkdir ${RTE_OUT_DIR}
	- mkdir ${RTE_OUT_DIR}/rep
	- mkdir ${RTE_OUT_DIR}/dcp
	- mkdir ${RTE_OUT_DIR}/xdc
	- mkdir ${RTE_OUT_DIR}/scr
	cp -L -p -r ${RTE_DIR}/scr/* ${RTE_OUT_DIR}/scr/.
	cp -L -p -r ${RTE_DIR}/dcp/* ${RTE_OUT_DIR}/dcp/.
	cp -L -p -r ${RTE_DIR}/.time ${RTE_OUT_DIR}/.time
	cp -L -p -r ${RTE_DIR}/.date ${RTE_OUT_DIR}/.date

rte :
	nc run \
		-Ir \
		-autokill 5000m \
		-p high \
		-r RAM/32000 \
		-r+ CORES/8 \
		-r+ SLOTS/8 \
		-J "${FPGA_NAME} Route Run" \
		-rundir "${RTE_OUT_DIR}" \
		-ep \
			vivado \
				-mode batch \
				-source ${RTE_OUT_DIR}/scr/rte.tcl

post_rte :
	- mkdir -p ${PHY_DIR}/dcp
	cp  ${RTE_OUT_DIR}/rep/${FPGA_NAME}_post_rte_plc_opt_syn.dcp ${PHY_DIR}/dcp/.
	cp  ${RTE_OUT_DIR}/.time ${PHY_DIR}/.time
	cp  ${RTE_OUT_DIR}/.date ${PHY_DIR}/.date
	touch .route.done

########################################################################################################################
# Optimize the current placed netlist.
########################################################################################################################
phy_recipe : pre_phy phy post_phy

pre_phy :
	- rm -rf .phy.done
	- mkdir ${PHY_OUT_DIR}
	- mkdir ${PHY_OUT_DIR}/rep
	- mkdir ${PHY_OUT_DIR}/dcp
	- mkdir ${PHY_OUT_DIR}/xdc
	- mkdir ${PHY_OUT_DIR}/scr
	cp -L -p -r ${PHY_DIR}/scr/* ${PHY_OUT_DIR}/scr/.
	cp -L -p -r ${PHY_DIR}/dcp/* ${PHY_OUT_DIR}/dcp/.
	cp -L -p -r ${PHY_DIR}/.time ${PHY_OUT_DIR}/.time
	cp -L -p -r ${PHY_DIR}/.date ${PHY_OUT_DIR}/.date

phy :
	nc run \
		-Ir \
		-autokill 5000m \
		-p high \
		-r RAM/32000 \
		-r+ CORES/8 \
		-r+ SLOTS/8 \
		-J "${FPGA_NAME} Post Place & Route Physical Optimization Run" \
		-rundir "${PHY_OUT_DIR}" \
		-ep \
			vivado \
				-mode batch \
				-source ${PHY_OUT_DIR}/scr/phy.tcl

post_phy :
	- mkdir -p ${BIT_DIR}/dcp
	cp  ${PHY_OUT_DIR}/rep/${FPGA_NAME}_post_phy_rte_plc_opt_syn.dcp ${BIT_DIR}/dcp/.
	cp  ${PHY_OUT_DIR}/.time ${BIT_DIR}/.time
	cp  ${PHY_OUT_DIR}/.date ${BIT_DIR}/.date
	touch .phy.done

########################################################################################################################
# Generate the progam bitstream.
########################################################################################################################
bit_recipe : pre_bit bit post_bit

pre_bit:
	- rm -rf .phy.done
	- mkdir ${BIT_OUT_DIR}
	- mkdir ${BIT_OUT_DIR}/bit
	- mkdir ${BIT_OUT_DIR}/rep
	- mkdir ${BIT_OUT_DIR}/dcp
	- mkdir ${BIT_OUT_DIR}/xdc
	- mkdir ${BIT_OUT_DIR}/scr
	cp -L -p -r ${BIT_DIR}/scr/* ${BIT_OUT_DIR}/scr/.
	cp -L -p -r ${BIT_DIR}/dcp/* ${BIT_OUT_DIR}/dcp/.
	cp -L -p -r ${BIT_DIR}/.time ${BIT_OUT_DIR}/.time
	cp -L -p -r ${BIT_DIR}/.date ${BIT_OUT_DIR}/.date

bit:
	nc run \
		-Ir \
		-autokill 5000m \
		-p high \
		-r RAM/32000 \
		-r+ CORES/8 \
		-r+ SLOTS/8 \
		-J "${FPGA_NAME} Post Place & Route Physical Optimization Run" \
		-rundir "${BIT_OUT_DIR}" \
		-ep \
			vivado \
				-mode batch \
				-source ${BIT_OUT_DIR}/scr/bit.tcl

post_bit:
