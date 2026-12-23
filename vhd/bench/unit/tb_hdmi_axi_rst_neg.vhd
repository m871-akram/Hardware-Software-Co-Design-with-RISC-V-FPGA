-- deps: vhd/reset_sync.vhd vhd/hdmi/HDMI_pkg.vhd vhd/hdmi/ControlEncoder.vhd vhd/hdmi/TERC4Encoder.vhd vhd/hdmi/VideoEncoder.vhd vhd/hdmi/TMDSEncoder.vhd vhd/hdmi/VIC_Interpreter.vhd vhd/hdmi/OutputSERDES.vhd vhd/hdmi/ClockGenApprox.vhd vhd/hdmi/HDMI_PC.vhd vhd/hdmi/HDMI_PO.vhd vhd/hdmi/HDMI_Controller.vhd vhd/hdmi/HDMI_simple.vhd vhd/hdmi/HDMI_AXI_Slave.vhd vhd/hdmi/HDMI_AXI_Master.vhd vhd/hdmi/HDMI_AXI.vhd vhd/bench/unit/tb_hdmi_axi_rst.vhd
-- libs: unisim=vhd/sim/unisim_mock.vhd
-- =============================================================================
-- tb_hdmi_axi_rst_neg: the negative control of tb_hdmi_axi_rst, run by the
-- unit runner (scripts/run_unit_tests.sh) like any other bench.
--
-- tb_hdmi_axi_rst passes when every frame it checks is aligned. That proves
-- something only if its detector (the HDMI sink and check_frame) can see a
-- misaligned picture at all. This wrapper runs the same bench with the
-- rejected reset policy, POLICY = "axi_only" (the reset button also resets the
-- AXI side, i.e. the DDR reader, but not HDMI_simple): the press leaves the
-- picture shifted (frames 3 to 5) until the loss of lock of case (iv) resets
-- both sides again. With EXPECT_MISALIGNED = true the failed checks are only
-- noted, and the bench prints PASS only if the main bench's own misalignment
-- check failed on at least one complete frame. So if the sink went blind, or
-- the misalignment check were disabled, this bench would fail.
--
-- The runner analyzes the deps above, tb_hdmi_axi_rst.vhd included, into this
-- bench's own work dir (ghdl_work/unit/tb_hdmi_axi_rst_neg/), then elaborates
-- the entity named like this file.
-- =============================================================================

entity tb_hdmi_axi_rst_neg is
end entity;

architecture wrapper of tb_hdmi_axi_rst_neg is
begin
    neg : entity work.tb_hdmi_axi_rst
        generic map (POLICY => "axi_only", EXPECT_MISALIGNED => true);
end architecture;
