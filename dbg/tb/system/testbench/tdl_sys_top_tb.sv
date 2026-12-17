`ifndef TDL_SYS_TOP_TB
`define TDL_SYS_TOP_TB
`timescale 1ns/1ns
`include "pkgs/sys_defines.sv"
module tdl_sys_top_tb;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    import clock_uvc_pkg::*;
    import reset_uvc_pkg::*;
    import sys_pkg::*;

    clock_uvc_if clk_if();
    reset_uvc_if rst_if();
    bit test_passed;

    wire [`NUM_CHANNELS-1:0] tx_clk   = {`NUM_CHANNELS{clk_if.clk}};
    wire [`NUM_CHANNELS-1:0] tx_rst_n = {`NUM_CHANNELS{rst_if.rst}};

    i2c_bus_interface #(`NUM_CHANNELS) i2c_if(clk_if.clk, rst_if.rst);
    spi_interface #(`NUM_CHANNELS)     spi_if(tx_clk, tx_rst_n);
    axis_interface                     axis_if(clk_if.clk, rst_if.rst);
    iolink_interface                   iolink_if(clk_if.clk, rst_if.rst);

    // Обе стороны могут удерживать линию в нуле. Подтяжки есть в i2c_interface.
    for (genvar i = 0; i < `NUM_CHANNELS; i++) begin : gen_i2c
        tran (i2c_if.sda[i], i2c_if.channel[i].sda);
        tran (i2c_if.scl[i], i2c_if.channel[i].scl);
    end

    tdl_sys_top #(
        .NUM_CHANNELS(`NUM_CHANNELS),
        .DICT_SIZE(SYS_DICT_SIZE)
    ) dut (
        .tx_clk   (tx_clk),
        .tx_rst_n (tx_rst_n),
        .rx_clk   (clk_if.clk),
        .rx_rst_n (rst_if.rst),

        .i2c_scl (i2c_if.scl),
        .i2c_sda (i2c_if.sda),

        .spi_sclk(spi_if.sclk),
        .spi_cs_n(spi_if.cs_n),
        .spi_mosi(spi_if.mosi),
        .spi_miso(spi_if.miso),
        .spi_irq (spi_if.spi_irq),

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
        uvm_report_server server;
        automatic clock_uvc_config clk_config = clock_uvc_config::type_id::create("clk_config");
        automatic reset_uvc_config rst_config = reset_uvc_config::type_id::create("rst_config");
        $timeformat(-9, 0, " ns", 5);

        clk_config.set_period(20, CLOCK_UVC_TIME_NS);
        clk_config.vif = clk_if;
        rst_config.vif = rst_if;
        rst_config.active_level = 0;
        uvm_config_db #(clock_uvc_config)::set(null, "uvm_test_top", "clk_config", clk_config);
        uvm_config_db #(reset_uvc_config)::set(null, "uvm_test_top", "rst_config", rst_config);

        uvm_config_db #(virtual spi_interface#(`NUM_CHANNELS).driver)::set(null, "uvm_test_top.env.spi_agent_h.driver", "vif", spi_if);
        uvm_config_db #(virtual spi_interface#(`NUM_CHANNELS).monitor)::set(null, "uvm_test_top.env.spi_agent_h.write_monitor", "vif", spi_if);
        uvm_config_db #(virtual spi_interface#(`NUM_CHANNELS).monitor)::set(null, "uvm_test_top.env.spi_agent_h.read_monitor", "vif", spi_if);
        uvm_config_db #(virtual spi_interface#(`NUM_CHANNELS).irq_monitor)::set(null, "uvm_test_top.env.spi_agent_h.irq_monitor", "vif", spi_if);

        uvm_config_db #(virtual axis_interface.driver)::set(null, "uvm_test_top.env.axis_agent_h.driver", "vif", axis_if);
        uvm_config_db #(virtual axis_interface.monitor)::set(null, "uvm_test_top.env.axis_agent_h.monitor", "vif", axis_if);
        uvm_config_db #(virtual iolink_interface.driver)::set(null, "uvm_test_top.env.iolink_agent_h.driver", "vif", iolink_if);
        uvm_config_db #(virtual iolink_interface.monitor)::set(null, "uvm_test_top.env.iolink_agent_h.monitor", "vif", iolink_if);

        for (int i = 0; i < `NUM_CHANNELS; i++) begin
            automatic string agent_path = $sformatf("uvm_test_top.env.i2c_agent_h[%0d]", i);
            uvm_config_db #(virtual i2c_interface.driver)::set(null, {agent_path, ".driver"}, "vif", i2c_if.channel[i]);
            uvm_config_db #(virtual i2c_interface.monitor)::set(null, {agent_path, ".monitor"}, "vif", i2c_if.channel[i]);
        end

        uvm_top.finish_on_completion = 0;
        run_test();
        server = uvm_report_server::get_server();
        test_passed = server.get_severity_count(UVM_ERROR) == 0 && server.get_severity_count(UVM_FATAL) == 0;
        $finish;
    end
endmodule
`endif
