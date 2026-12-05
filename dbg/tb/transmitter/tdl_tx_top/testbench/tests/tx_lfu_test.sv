`ifndef TX_LFU_TEST
`define TX_LFU_TEST
class tx_lfu_test extends tx_dedup_base_test;
    `uvm_component_utils(tx_lfu_test)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction: new

    virtual function policy_algo_t get_policy();
        return POLICY_LFU;
    endfunction: get_policy
endclass
`endif
