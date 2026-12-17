SRC = src/weights_rom.v src/top.v

train:
	python3 python/train_quantize.py
sim:
	iverilog -g2012 -Isrc -o sim.out $(SRC) tb/tb_top.v
	vvp sim.out
wave:
	gtkwave wave.vcd
sim-fpga:
	iverilog -g2012 -DSIM -Isrc -o sim_fpga.out $(SRC) fpga/fpga_top.v tb/tb_fpga.v
	cd data && vvp ../sim_fpga.out
synth:
	yosys -q -l synth.log scripts/synth.ys
	grep -A30 "Printing statistics" synth.log
gls: synth
	iverilog -g2012 -DGLS -o gls.out netlist.v tb/tb_top.v
	vvp gls.out
gds:
	librelane config.json
view:
	librelane --last-run --flow openinklayout config.json
