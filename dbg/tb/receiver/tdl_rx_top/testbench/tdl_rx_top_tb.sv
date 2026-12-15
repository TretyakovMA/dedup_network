`ifndef TDL_RX_TOP_TB
`define TDL_RX_TOP_TB
`timescale 1ns/1ns
`include "pkgs/rx_defines.sv"

module tdl_rx_top_tb;
    import uvm_pkg::*;
    import clock_uvc_pkg::*;
    import reset_uvc_pkg::*;
    import rx_pkg::*;

    clock_uvc_if clk_if();
    reset_uvc_if rst_if();

    sdr_bus_interface #(`NUM_CHANNELS) sdr_if(clk_if.clk, rst_if.rst);
    axis_interface   axis_if(clk_if.clk, rst_if.rst);
    iolink_interface iolink_if(clk_if.clk, rst_if.rst);

    tdl_rx_top #(
        .NUM_CHANNELS(`NUM_CHANNELS)
    ) dut (
        .clk   (clk_if.clk),
        .rst_n (rst_if.rst),

        .sdr_clk   (sdr_if.sdr_clk),
        .sdr_data  (sdr_if.sdr_data),
        .sdr_ready (sdr_if.sdr_ready),

        .m_axis_out_tdata  (axis_if.tdata),
        .m_axis_out_tid    (axis_if.tid),
        .m_axis_out_tvalid (axis_if.tvalid),
        .m_axis_out_tready (axis_if.tready),
        .m_axis_out_tlast  (axis_if.tlast),

        .iolink_rx_val  (iolink_if.iolink_rx_val),
        .iolink_rx_data (iolink_if.iolink_rx_data),
        .iolink_rx_rdy  (iolink_if.iolink_rx_rdy),
        .iolink_tx_val  (iolink_if.iolink_tx_val),
        .iolink_tx_data (iolink_if.iolink_tx_data),
        .iolink_tx_rdy  (iolink_if.iolink_tx_rdy)
    );

    initial begin
        automatic clock_uvc_config clk_config = clock_uvc_config::type_id::create("clk_config");
        automatic reset_uvc_config rst_config = reset_uvc_config::type_id::create("rst_config");
        $timeformat(-9, 0, " ns", 5);

        clk_config.set_period(20, CLOCK_UVC_TIME_NS);
        clk_config.vif = clk_if;
        rst_config.vif = rst_if;
        rst_config.active_level = 0;
        uvm_config_db #(clock_uvc_config)::set(null, "uvm_test_top", "clk_config", clk_config);
        uvm_config_db #(reset_uvc_config)::set(null, "uvm_test_top", "rst_config", rst_config);

        uvm_config_db #(virtual axis_interface.driver)::set(null, "uvm_test_top.env.axis_agent_h.driver", "vif", axis_if);
        uvm_config_db #(virtual axis_interface.monitor)::set(null, "uvm_test_top.env.axis_agent_h.monitor", "vif", axis_if);
        uvm_config_db #(virtual iolink_interface.driver)::set(null, "uvm_test_top.env.iolink_agent_h.driver", "vif", iolink_if);
        uvm_config_db #(virtual iolink_interface.monitor)::set(null, "uvm_test_top.env.iolink_agent_h.monitor", "vif", iolink_if);

        for (int i = 0; i < `NUM_CHANNELS; i++) begin
            automatic string agent_path = $sformatf("uvm_test_top.env.sdr_agent_h[%0d]", i);
            uvm_config_db #(virtual sdr_interface.driver)::set(null, {agent_path, ".driver"}, "vif", sdr_if.channel[i]);
            uvm_config_db #(virtual sdr_interface.monitor)::set(null, {agent_path, ".monitor"}, "vif", sdr_if.channel[i]);
        end

        // Дождаться установки всех SDR-интерфейсов из gen_sdr.
        #0;
        run_test();
    end
endmodule
`endif
