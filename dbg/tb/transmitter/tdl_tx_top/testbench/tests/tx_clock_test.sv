`ifndef TX_CLOCK_TEST
`define TX_CLOCK_TEST
class tx_clock_test extends tx_dedup_base_test;
    `uvm_component_utils(tx_clock_test)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction: new

    virtual function policy_algo_t get_policy();
        return POLICY_CLOCK;
    endfunction: get_policy
endclass
`endif
