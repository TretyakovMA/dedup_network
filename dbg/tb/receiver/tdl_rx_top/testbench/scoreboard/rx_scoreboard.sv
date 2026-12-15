`ifndef RX_SCOREBOARD
`define RX_SCOREBOARD
class rx_scoreboard extends uvm_scoreboard;
    `uvm_component_utils(rx_scoreboard)

    function new(string name = "rx_scoreboard", uvm_component parent = null);
        super.new(name, parent);
    endfunction

    rx_ref_model ref_model;

    `uvm_analysis_imp_decl(_exp_axis)
    `uvm_analysis_imp_decl(_axis)
    `uvm_analysis_imp_decl(_iolink_rx)
    `uvm_analysis_imp_decl(_iolink_tx)

    uvm_analysis_imp_exp_axis  #(axis_transaction, rx_scoreboard)   exp_axis_ap;
    uvm_analysis_imp_axis      #(axis_transaction, rx_scoreboard)   axis_ap;
    uvm_analysis_imp_iolink_rx #(iolink_transaction, rx_scoreboard) iolink_rx_ap;
    uvm_analysis_imp_iolink_tx #(iolink_transaction, rx_scoreboard) iolink_tx_ap;

    // Арбитр чередует каналы, сохраняя порядок измерений внутри каждого TID.
    local axis_transaction exp_axis_q[bit [7:0]][$];
    int unsigned matched_count;

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        exp_axis_ap  = new("exp_axis_ap", this);
        axis_ap      = new("axis_ap", this);
        iolink_rx_ap = new("iolink_rx_ap", this);
        iolink_tx_ap = new("iolink_tx_ap", this);

        ref_model    = rx_ref_model::type_id::create("ref_model", this);
    endfunction

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        
        ref_model.exp_axis_ap.connect(this.exp_axis_ap);
    endfunction

    function void write_exp_axis(axis_transaction tr);
        exp_axis_q[tr.tid].push_back(tr);
    endfunction

    function void write_axis(axis_transaction tr);
        axis_transaction exp;
        if (!exp_axis_q.exists(tr.tid) || exp_axis_q[tr.tid].size() == 0) begin
            `uvm_error(get_name(), {"Unexpected AXIS transaction: ", tr.convert2string()})
            return;
        end

        exp = exp_axis_q[tr.tid].pop_front();
        if (!exp.compare(tr))
            `uvm_error(get_name(), $sformatf("Expected %s, received %s",
                                            exp.convert2string(), tr.convert2string()))
        else
            matched_count++;
    endfunction

    function void check_phase(uvm_phase phase);
        super.check_phase(phase);
        foreach (exp_axis_q[tid]) begin
            if (exp_axis_q[tid].size() != 0)
                `uvm_error(get_name(), $sformatf("Missing %0d AXIS transaction(s). First expected: %s",
                                                exp_axis_q[tid].size(), exp_axis_q[tid][0].convert2string()))
        end
        `uvm_info(get_name(), $sformatf("Matched %0d AXIS transaction(s)", matched_count), UVM_LOW)
    endfunction

    function void write_iolink_rx(iolink_transaction tr);
        `uvm_info(get_type_name(), {"Received IO-Link RX transaction: ", tr.convert2string()}, UVM_HIGH)
    endfunction

    function void write_iolink_tx(iolink_transaction tr);
        `uvm_info(get_type_name(), {"Received IO-Link TX transaction: ", tr.convert2string()}, UVM_HIGH)
    endfunction
endclass
`endif
