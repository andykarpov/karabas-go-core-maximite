# Ф6: Verilator of the MiST top (mist_tb.v = ../maximite_mist.v + user_io / data_io / mist_video): obj/tb_mist
MM := ../mist-modules
MODS := ../../../modules/rtl
R := ../../rtl
RTL := mist_tb.v ../maximite_mist.v ../rtl/mist_blk.v ../rtl/mist_rtc.v ../rtl/mist_io.v \
       $(R)/mm_soc.v $(R)/mm_blk.v $(R)/mm_pwm.v $(R)/mm_sdram.v $(R)/mm_sram.v $(R)/mm_video.v $(R)/vexriscv/VexRiscv_16k2wd.v \
       $(MODS)/ctl/kg_sync.v $(MODS)/mem/kg_sdpram.v $(MODS)/mem/kg_tdpram.v \
       obj_src/user_io.v obj_src/data_io.v \
       $(MM)/mist_video.v $(MM)/osd.v $(MM)/rgb2ypbpr.v $(MM)/video_cleaner.v $(MM)/cofi.sv \
       $(filter-out %/scandoubler_scaledepth.v,$(wildcard $(MM)/scandoubler/*.v)) obj_src/scandoubler_scaledepth.v
# user_io / data_io for Verilator (no tristate regs there): Z -> 0, the SPI_DO inout of data_io an output
obj_src/%.v: $(MM)/%.v
	mkdir -p obj_src
	sed -e "s/1'bZ/1'b0/g" -e 's/^\tinout             SPI_DO,/\toutput            SPI_DO,/' $< > $@
# scandoubler_scaledepth: the unused branch at n = 0 has a zero-width slice (Verilator: an error) -> width 1
obj_src/scandoubler_scaledepth.v: $(MM)/scandoubler/scandoubler_scaledepth.v
	mkdir -p obj_src
	sed -e 's/d\[IN_DEPTH-1 -:n\]/d[IN_DEPTH-1 -:(n > 0 ? n : 1)]/' $< > $@
obj/tb_mist: tb_mist.cpp $(RTL)
	verilator --cc --exe --build -j 3 -O3 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-BLKANDNBLK \
	  --top-module mist_tb -Mdir obj -o tb_mist \
	  -CFLAGS "-O2" -MAKEFLAGS "OPT_FAST=-O3 OPT_SLOW=-O1" $(RTL) tb_mist.cpp >obj.log 2>&1 || { tail -30 obj.log; exit 1; }
clean:
	rm -rf obj obj_src obj.log
.PHONY: clean
