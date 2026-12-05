`ifndef TX_SLRU_TEST
`define TX_SLRU_TEST
class tx_slru_test extends tx_dedup_base_test;
    `uvm_component_utils(tx_slru_test)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction: new

    virtual function policy_algo_t get_policy();
        return POLICY_SLRU;
    endfunction: get_policy
endclass
`endif
