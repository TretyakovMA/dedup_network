`ifndef SYS_SCOREBOARD
`define SYS_SCOREBOARD
class sys_scoreboard extends uvm_scoreboard;
    `uvm_component_utils(sys_scoreboard)

    sys_ref_model ref_model;

    `uvm_analysis_imp_decl(_exp_axis)
    `uvm_analysis_imp_decl(_axis)
    
    uvm_analysis_imp_exp_axis #(axis_transaction, sys_scoreboard) exp_axis_ap;
    uvm_analysis_imp_axis     #(axis_transaction, sys_scoreboard) axis_ap;

    // Порядок AXIS между каналами зависит от арбитра RX.
    local axis_transaction exp_axis_q[bit [7:0]][$];
    int unsigned expected_count, axis_count, matched_count;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        ref_model = sys_ref_model::type_id::create("ref_model", this);
        exp_axis_ap = new("exp_axis_ap", this);
        axis_ap = new("axis_ap", this);
    endfunction

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        ref_model.exp_axis_ap.connect(exp_axis_ap);
    endfunction

    function void write_exp_axis(axis_transaction tr);
        expected_count++;
        exp_axis_q[tr.tid].push_back(tr);
    endfunction

    function void write_axis(axis_transaction tr);
        axis_transaction exp;
        axis_count++;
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
        `uvm_info(get_name(), $sformatf("AXIS expected=%0d received=%0d matched=%0d",
                                       expected_count, axis_count, matched_count), UVM_NONE)
    endfunction
endclass
`endif
