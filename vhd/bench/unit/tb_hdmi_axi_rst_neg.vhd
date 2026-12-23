-- deps: vhd/reset_sync.vhd vhd/hdmi/HDMI_pkg.vhd vhd/hdmi/ControlEncoder.vhd vhd/hdmi/TERC4Encoder.vhd vhd/hdmi/VideoEncoder.vhd vhd/hdmi/TMDSEncoder.vhd vhd/hdmi/VIC_Interpreter.vhd vhd/hdmi/OutputSERDES.vhd vhd/hdmi/ClockGenApprox.vhd vhd/hdmi/HDMI_PC.vhd vhd/hdmi/HDMI_PO.vhd vhd/hdmi/HDMI_Controller.vhd vhd/hdmi/HDMI_simple.vhd vhd/bench/unit/hdmi_tap.vhd vhd/hdmi/HDMI_AXI_Slave.vhd vhd/hdmi/HDMI_AXI_Master.vhd vhd/hdmi/HDMI_AXI.vhd vhd/bench/unit/tb_hdmi_axi_rst.vhd
-- libs: unisim=vhd/sim/unisim_mock.vhd
--
-- Negative control of tb_hdmi_axi_rst: the same bench with the rejected reset policy
-- (the button also resets the DDR reader, but not HDMI_simple). It passes only if
-- the bench reports a complete misaligned frame, so a sink that sees nothing fails
-- here.

entity tb_hdmi_axi_rst_neg is
end entity;

architecture wrapper of tb_hdmi_axi_rst_neg is
begin
    neg : entity work.tb_hdmi_axi_rst
        generic map (POLICY => "axi_only", EXPECT_MISALIGNED => true);
end architecture;
