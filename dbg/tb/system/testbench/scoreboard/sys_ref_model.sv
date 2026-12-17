`ifndef SYS_REF_MODEL
`define SYS_REF_MODEL
class sys_ref_model extends uvm_component;
    `uvm_component_utils(sys_ref_model)

    sys_ch_ref_model ch_model[`NUM_CHANNELS];
    uvm_analysis_port #(axis_transaction) exp_axis_ap;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        exp_axis_ap = new("exp_axis_ap", this);
        foreach (ch_model[i]) begin
            ch_model[i] = sys_ch_ref_model::type_id::create($sformatf("ch_model[%0d]", i), this);
            ch_model[i].num_channel = i;
        end
    endfunction

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        foreach (ch_model[i])
            ch_model[i].exp_axis_ap.connect(exp_axis_ap);
    endfunction
endclass
`endif
