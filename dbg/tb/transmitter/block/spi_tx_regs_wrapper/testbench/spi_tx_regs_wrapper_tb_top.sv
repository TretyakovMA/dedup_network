`ifndef SPI_TX_REGS_WRAPPER_TB_TOP
`define SPI_TX_REGS_WRAPPER_TB_TOP
`timescale 1ns/1ns
module spi_tx_regs_wrapper_tb_top;
    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import spi_pkg::*;
    import clock_uvc_pkg::*;
    import reset_uvc_pkg::*;

    clock_uvc_if clk_if();
    reset_uvc_if rst_if();

    tx_regs_pkg::tx_regs__in_t  hwif_in;
    tx_regs_pkg::tx_regs__out_t hwif_out;

    spi_interface spi_if(clk_if.clk, rst_if.rst);
    logic spi_addr_err_event;
    logic soft_req, clr_counters_cmd, force_req;
    spi_irq_check_if irq_if(clk_if.clk, rst_if.rst, spi_if.spi_irq);
    bit test_passed = 0;

    spi_tx_regs_wrapper dut(
        .clk     (clk_if.clk),
        .rst_n   (rst_if.rst),
        .spi_sclk(spi_if.sclk),
        .spi_cs_n(spi_if.cs_n),
        .spi_mosi(spi_if.mosi),
        .spi_miso(spi_if.miso),
        .spi_irq (spi_if.spi_irq),
        .spi_addr_err_event(spi_addr_err_event),
        .soft_req(soft_req),
        .clr_counters_cmd(clr_counters_cmd),
        .force_req(force_req),
        .hwif_in (hwif_in),
        .hwif_out(hwif_out)
    );

    always_comb begin
        hwif_in = '{default: '0};
        hwif_in.INT_STATUS_REG.spi_addr_err.hwset = spi_addr_err_event;
    end

    // Сверяем команды на фронте записи CSR, включая доступы к другим адресам.
    always @(posedge clk_if.clk) begin
        logic [2:0] expected;
        expected = '0;
        if (rst_if.rst && dut.bus_req && dut.bus_req_is_wr && dut.bus_addr == 6'h05 &&
            dut.cpuif_wr_ack && !dut.cpuif_req_stall_wr && !dut.cpuif_wr_err)
            expected = dut.bus_wr_data[2:0];
        if ({force_req, clr_counters_cmd, soft_req} !== expected)
            `uvm_error("SPI_CMD", $sformatf("Expected CMD_REG pulses %b, got %b", expected,
                       {force_req, clr_counters_cmd, soft_req}))
    end

    always @(posedge clk_if.clk) begin
        if (!rst_if.rst) begin
            irq_if.accesses <= 0;
            irq_if.errors   <= 0;
        end else begin
            if (dut.bus_complete)
                irq_if.accesses <= irq_if.accesses + 1;
            if (spi_addr_err_event)
                irq_if.errors <= irq_if.errors + 1;
        end
    end

    initial begin
        automatic clock_uvc_config clk_config = clock_uvc_config::type_id::create("clk_config");
        clk_config.set_period(10, CLOCK_UVC_TIME_NS);
		clk_config.vif = clk_if;
        uvm_config_db#(clock_uvc_config)::set(null, "", "clk_config", clk_config);
    end

    initial begin
        automatic reset_uvc_config rst_config = reset_uvc_config::type_id::create("rst_config");
        rst_config.vif = rst_if;
        rst_config.active_level = 0; // Указываем, что у нас активный низкий уровень (rst_n)
        uvm_config_db#(reset_uvc_config)::set(null, "", "rst_config", rst_config);
    end

    initial begin
        uvm_report_server server;
        $timeformat(-9, 0, " ns", 5);

        uvm_config_db #(virtual interface spi_interface.driver)::set(null, "uvm_test_top.env.spi_agent.driver", "vif", spi_if);
        uvm_config_db #(virtual interface spi_interface.monitor)::set(null, "uvm_test_top.env.spi_agent.write_monitor", "vif", spi_if);
        uvm_config_db #(virtual interface spi_interface.monitor)::set(null, "uvm_test_top.env.spi_agent.read_monitor", "vif", spi_if);
        uvm_config_db #(virtual interface spi_interface.irq_monitor)::set(null, "uvm_test_top.env.spi_agent.irq_monitor", "vif", spi_if);
        uvm_config_db #(virtual spi_irq_check_if.monitor)::set(null, "uvm_test_top", "irq_vif", irq_if);

        uvm_top.finish_on_completion = 0;
        run_test();
        server = uvm_report_server::get_server();
        test_passed = server.get_severity_count(UVM_ERROR) == 0 && server.get_severity_count(UVM_FATAL) == 0;
        $finish;
    end

endmodule: spi_tx_regs_wrapper_tb_top
`endif
