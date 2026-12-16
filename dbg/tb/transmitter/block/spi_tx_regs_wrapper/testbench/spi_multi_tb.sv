`timescale 1ns/1ns
// Один SPI-мастер и несколько независимых банков TX с одинаковыми адресами.
module spi_multi_tb #(parameter int NUM_SLAVES = 4);
    import uvm_pkg::*;
    import tx_reg_model::*;
    import spi_agent_pkg::*;
    `include "uvm_macros.svh"

    bit [NUM_SLAVES-1:0] clk, rst_n, overflow;
    spi_interface #(NUM_SLAVES) bus(clk, rst_n);
    bit test_passed;

    for (genvar i = 0; i < NUM_SLAVES; i++) begin : gen_tx
        tx_regs_pkg::tx_regs__in_t hwif_in;
        initial begin
            #(1 + 3*i);
            forever #10 clk[i] = !clk[i];
        end
        assign hwif_in = '{
            INT_STATUS_REG: '{fifo_overflow: '{hwset: overflow[i]}, default: '0},
            default: '0
        };

        spi_tx_regs_wrapper dut (
            .clk(clk[i]), .rst_n(rst_n[i]),
            .spi_sclk(bus.sclk), .spi_cs_n(bus.cs_n[i]),
            .spi_mosi(bus.mosi), .spi_miso(bus.miso), .spi_irq(bus.spi_irq[i]),
            .spi_addr_err_event(), .soft_req(), .clr_counters_cmd(), .force_req(),
            .hwif_in, .hwif_out()
        );
    end

    class spi_multi_test extends uvm_test;
        `uvm_component_utils(spi_multi_test)

        spi_agent #(NUM_SLAVES) agent;
        tx_regs regs[NUM_SLAVES];
        spi_adapter adapter[NUM_SLAVES];
        uvm_reg_predictor #(spi_transaction) predictor[NUM_SLAVES];
        uvm_tlm_analysis_fifo #(bit) irq[NUM_SLAVES];

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        function void build_phase(uvm_phase phase);
            spi_config cfg = new("cfg");
            super.build_phase(phase);
            cfg.clk_period = 20ns;
            cfg.prer = 8;
            uvm_config_db #(spi_config)::set(this, "agent", "spi_config", cfg);
            uvm_config_db #(virtual spi_interface #(NUM_SLAVES).driver)::set(this, "agent.driver", "vif", bus);
            uvm_config_db #(virtual spi_interface #(NUM_SLAVES).monitor)::set(this, "agent.*_monitor", "vif", bus);
            uvm_config_db #(virtual spi_interface #(NUM_SLAVES).irq_monitor)::set(this, "agent.irq_monitor", "vif", bus);
            agent = spi_agent #(NUM_SLAVES)::type_id::create("agent", this);

            foreach (regs[i]) begin
                regs[i] = new($sformatf("regs_%0d", i));
                regs[i].build();
                regs[i].lock_model();
                regs[i].reset();
                adapter[i] = new($sformatf("adapter_%0d", i));
                adapter[i].slave_id = i;
                predictor[i] = new($sformatf("predictor_%0d", i), this);
                irq[i] = new($sformatf("irq_%0d", i), this);
            end
        endfunction

        function void connect_phase(uvm_phase phase);
            super.connect_phase(phase);
            foreach (regs[i]) begin
                regs[i].default_map.set_sequencer(agent.sequencer, adapter[i]);
                predictor[i].map = regs[i].default_map;
                predictor[i].adapter = adapter[i];
                agent.write_monitor.slave_ap[i].connect(predictor[i].bus_in);
                agent.read_monitor.slave_ap[i].connect(predictor[i].bus_in);
                agent.irq_monitor.slave_ap[i].connect(irq[i].analysis_export);
            end
        endfunction

        task main_phase(uvm_phase phase);
            uvm_status_e status;
            uvm_reg_data_t data;
            phase.raise_objection(this);
            #200 rst_n = '1;
            #100;
            foreach (regs[i]) begin
                regs[i].I2C_POLL_PERIOD_REG.write(status, 8'ha5 ^ i);
                if (status != UVM_IS_OK)
                    `uvm_fatal("SPI", $sformatf("Write failed on TX%0d", i))
            end
            for (int i = NUM_SLAVES - 1; i >= 0; i--) begin
                if (regs[i].I2C_POLL_PERIOD_REG.get_mirrored_value() !== (8'ha5 ^ i))
                    `uvm_fatal("SPI", $sformatf("Wrong RAL mirror for TX%0d", i))
                regs[i].I2C_POLL_PERIOD_REG.read(status, data);
                if (status != UVM_IS_OK || data !== (8'ha5 ^ i))
                    `uvm_fatal("SPI", $sformatf("TX%0d returned %h", i, data))
                regs[i].INT_ENABLE_REG.write(status, 1);
                if (status != UVM_IS_OK)
                    `uvm_fatal("SPI", "IRQ enable failed")
                overflow[i] = 1;
                #100 overflow[i] = 0;
                foreach (irq[j])
                    if (irq[j].used() != (j == i))
                        `uvm_fatal("SPI", $sformatf("IRQ routing error from TX%0d to TX%0d", i, j))
                irq[i].flush();
            end

            // Сброс выбранного TX должен завершить запрос с ошибкой и освободить шину.
            fork
                regs[0].I2C_POLL_PERIOD_REG.read(status, data);
                begin
                    @(negedge bus.cs_n[0]);
                    repeat (10) @(posedge bus.sclk);
                    rst_n[0] = 0;
                end
            join
            if (status != UVM_NOT_OK || bus.cs_n !== '1 || bus.miso !== 1'bz)
                `uvm_fatal("SPI", "Interrupted read did not release SPI")
            if (NUM_SLAVES > 1) begin
                regs[NUM_SLAVES-1].I2C_POLL_PERIOD_REG.read(status, data);
                if (status != UVM_IS_OK || data !== (8'ha5 ^ (NUM_SLAVES-1)))
                    `uvm_fatal("SPI", "Reset of TX0 affected another TX")
            end
            rst_n[0] = 1;
            regs[0].reset();
            #100;
            regs[0].I2C_POLL_PERIOD_REG.read(status, data);
            if (status != UVM_IS_OK || data !== regs[0].I2C_POLL_PERIOD_REG.get_reset())
                `uvm_fatal("SPI", "TX0 did not recover after reset")
            `uvm_info("SPI", $sformatf("Checked %0d SPI slaves, RAL mirrors, IRQs and reset", NUM_SLAVES), UVM_LOW)
            phase.drop_objection(this);
        endtask
    endclass

    initial begin
        uvm_report_server server;
        uvm_top.finish_on_completion = 0;
        run_test();
        server = uvm_report_server::get_server();
        test_passed = server.get_severity_count(UVM_ERROR) == 0 && server.get_severity_count(UVM_FATAL) == 0;
        $finish;
    end
endmodule
