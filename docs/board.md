# Board checklist

This version has only been simulated. Everything below is still to be done or checked, with a Vivado 2019.1 build
(source its `settings64.sh` first), the board or a monitor.

## Before the build

- Rebuild the block design from `config/ps_link.tcl`, or use "Refresh Changed Modules" on PROC_AXI_0. Its `busy`
  pin must drive the output port `ddr_busy`, and its `m_axi` must still reach the SmartConnect (HP2). Run Validate
  Design (F6), then regenerate the output products and the HDL wrapper: PS_Link must have `ddr_busy`, like the
  component in `vhd/PROC.vhd`.
- Remove `PROC_AXI_Master.vhd` from any saved project: the file no longer exists.
- `config/ps_link.tcl` declares `axi_clk` at 125 MHz, but clk_proc drives it at 100 MHz. Note any validation
  warning about it; the real timing comes from the MMCM constraints.
- `config/tb_PROC_beh.prj` lists no source for PS_Link or HDMI_simple, so `make simulation` may not elaborate PROC.
  `scripts/run_sim.sh` simulates it with GHDL.

## Synthesis and timing

- PROC_AXI_0 has no latch, and its two 16×32 FIFO arrays are in distributed RAM.
- WNS ≥ 0 at 100 MHz, especially from the CPU through `mem_busy` and the bus decode to `ddr_we` and PROC_AXI_0,
  and at 74.25 MHz from HDMI_PO's `ack` through HDMI_AXI to the FIFO's `rd_en`.
- `vhd/reset_sync.vhd` sets `ASYNC_REG` on all 16 flip-flops of each reset chain. If Vivado reports placement or
  methodology problems, keep it on the first 2 only.

## Clock crossings

The two `set_false_path` lines at the end of `config/PROC_xc7z010clg400-1.xdc` (BUGBUSTER Bug 27) use cell names
that no build has confirmed. Vivado reads that file before and after `synth_design`, and `make synthesis` writes
Vivado's output to the file `log` (or prints it with `VERB=1`). After the `synth_design` lines, `log` must hold no
`[Vivado 12-4739] set_false_path:No valid object(s) found` for them. For a direct check, add this after
`route_design` in `config/synthesis.vivado.tcl`; `log` must then show `false paths: 2 1`:

```tcl
puts "false paths: [llength [get_pins -hier -filter {NAME =~ *C_HDMI_simple/rst_meta_reg/PRE || NAME =~ *C_HDMI_simple/rst_sync_reg/PRE}]] [llength [get_pins -hier -filter {NAME =~ *HDMI_AXI_Slave_inst/reset_mem_meta_reg/D}]]"
```

`PROC_clock_interaction_opt.rpt`, in the `synth` folder of the cache (`make print-TMP_DIR`), must show no failing or
unconstrained path between clk_proc and the pixel clock, apart from those false paths and the FIFO generator's own
crossings (`fifo_generator_0`, whose constraints must stay in place; look at how its `rst` input, `reset_mem`, is
reported). For `report_cdc`, un-comment `write_checkpoint synth_route.dcp` in the same script and run it on that
checkpoint.

## On the board

- One button press gives exactly one interrupt: the 10 ms debounce is only simulated with 16 cycles.
- If the game freezes at start-up, the HP2 port is not accepting writes: check that the PS and its DDR are
  initialized. The CPU waits for each DDR store instead of losing it.
- On a real monitor: a picture right after programming and after each reset (BUGBUSTER Bug 24), the first
  framebuffer pixel in the top-left corner (Bug 21), and a signal seen as 1280×720 at 60 Hz, 16:9 (Bugs 22 and 23).
- A reset in the middle of a game restarts the game without moving the picture (Bug 19).
