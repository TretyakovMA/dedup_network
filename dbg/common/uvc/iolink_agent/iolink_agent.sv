`ifndef IOLINK_AGENT
`define IOLINK_AGENT
class iolink_agent extends uvm_agent;
    `uvm_component_utils(iolink_agent)

    typedef uvm_sequencer #(iolink_transaction) iolink_sequencer;

    iolink_monitor   monitor;
    iolink_driver    driver;
    iolink_sequencer sequencer;

    iolink_config    cfg;

    function new(string name = "iolink_agent", uvm_component parent = null);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db #(iolink_config)::get(this, "", "cfg", cfg) || cfg == null)
            `uvm_fatal(get_type_name(), "Failed to get IO-Link agent configuration")

        is_active = cfg.is_active;
        monitor = iolink_monitor::type_id::create("monitor", this);
        if (get_is_active() == UVM_ACTIVE) begin
            sequencer = iolink_sequencer::type_id::create("sequencer", this);
            driver = iolink_driver::type_id::create("driver", this);
        end
    endfunction

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        if (get_is_active() == UVM_ACTIVE) begin
            driver.seq_item_port.connect(sequencer.seq_item_export);
            monitor.tx_ap.connect(driver.rsp_ap);
        end
    endfunction
endclass
`endif
