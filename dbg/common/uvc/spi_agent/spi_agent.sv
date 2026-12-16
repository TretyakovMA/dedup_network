`ifndef SPI_AGENT
`define SPI_AGENT
class spi_agent #(int NUM_SLAVES = 1) extends uvm_agent;
    `uvm_component_param_utils(spi_agent #(NUM_SLAVES))

    typedef uvm_sequencer #(spi_transaction) spi_sequencer;

    spi_driver        #(NUM_SLAVES) driver;
    spi_sequencer                   sequencer;
    spi_write_monitor #(NUM_SLAVES) write_monitor;
    spi_read_monitor  #(NUM_SLAVES) read_monitor;
    spi_irq_monitor   #(NUM_SLAVES) irq_monitor;
    spi_config                      cfg;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (NUM_SLAVES < 1)
            `uvm_fatal(get_name(), "NUM_SLAVES must be positive")
        if (!uvm_config_db #(spi_config)::get(this, "", "spi_config", cfg) || cfg == null)
            `uvm_fatal(get_name(), "Missing SPI configuration")

        is_active = cfg.is_active;
        if (get_is_active() == UVM_ACTIVE) begin
            driver     = spi_driver #(NUM_SLAVES)::type_id::create("driver", this);
            sequencer  = spi_sequencer::type_id::create("sequencer", this);
            driver.cfg = cfg;
        end

        write_monitor     = spi_write_monitor #(NUM_SLAVES)::type_id::create("write_monitor", this);
        read_monitor      = spi_read_monitor #(NUM_SLAVES)::type_id::create("read_monitor", this);
        irq_monitor       = spi_irq_monitor #(NUM_SLAVES)::type_id::create("irq_monitor", this);
        write_monitor.cfg = cfg;
        read_monitor.cfg  = cfg;
    endfunction

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        if (get_is_active() == UVM_ACTIVE) begin
            driver.seq_item_port.connect(sequencer.seq_item_export);
            read_monitor.ap.connect(driver.rsp_ap);
        end
    endfunction
endclass
`endif
