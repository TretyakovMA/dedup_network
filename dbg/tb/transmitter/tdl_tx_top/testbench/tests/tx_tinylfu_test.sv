`ifndef TX_TINYLFU_TEST
`define TX_TINYLFU_TEST
class tx_tinylfu_test extends tx_dedup_base_test;
    `uvm_component_utils(tx_tinylfu_test)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction: new

    virtual function policy_algo_t get_policy();
        return POLICY_TINYLFU;
    endfunction: get_policy
endclass
`endif
