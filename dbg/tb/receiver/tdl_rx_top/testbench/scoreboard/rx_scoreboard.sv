`ifndef RX_SCOREBOARD
`define RX_SCOREBOARD
class rx_scoreboard extends uvm_scoreboard;
    `uvm_component_utils(rx_scoreboard)

    function new(string name = "rx_scoreboard", uvm_component parent = null);
        super.new(name, parent);
    endfunction

    `uvm_analysis_imp_decl(_sdr)
    `uvm_analysis_imp_decl(_axis)
    `uvm_analysis_imp_decl(_iolink_rx)
    `uvm_analysis_imp_decl(_iolink_tx)

    uvm_analysis_imp_sdr       #(sdr_transaction, rx_scoreboard)    sdr_ap;
    uvm_analysis_imp_axis      #(axis_transaction, rx_scoreboard)   axis_ap;
    uvm_analysis_imp_iolink_rx #(iolink_transaction, rx_scoreboard) iolink_rx_ap;
    uvm_analysis_imp_iolink_tx #(iolink_transaction, rx_scoreboard) iolink_tx_ap;

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        sdr_ap       = new("sdr_ap", this);
        axis_ap      = new("axis_ap", this);
        iolink_rx_ap = new("iolink_rx_ap", this);
        iolink_tx_ap = new("iolink_tx_ap", this);
    endfunction

    function void write_sdr(sdr_transaction tr);
        `uvm_info(get_type_name(), {"Received SDR transaction: ", tr.convert2string()}, UVM_LOW)
    endfunction

    function void write_axis(axis_transaction tr);
        `uvm_info(get_type_name(), {"Received AXIS transaction: ", tr.convert2string()}, UVM_LOW)
    endfunction

    function void write_iolink_rx(iolink_transaction tr);
        `uvm_info(get_type_name(), {"Received IO-Link RX transaction: ", tr.convert2string()}, UVM_LOW)
    endfunction

    function void write_iolink_tx(iolink_transaction tr);
        `uvm_info(get_type_name(), {"Received IO-Link TX transaction: ", tr.convert2string()}, UVM_LOW)
    endfunction
endclass
`endif
