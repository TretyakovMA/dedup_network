`ifndef TX_LFU_POLICY
`define TX_LFU_POLICY
// Если при промахе словарь полон, LFU вытесняет наименее часто используемую запись.
class tx_lfu_policy extends tx_dedup_policy;
    `uvm_object_utils(tx_lfu_policy)

    // Счётчик каждого ключа начинается с единицы при вставке и растёт при попаданиях.
    local counts_t counts;

    function new(string name = "tx_lfu_policy");
        super.new(name);
    endfunction

    protected virtual function int select_key(input bit [31:0] word, input int hit_key, input tx_config cfg);
        int key;
        if (hit_key >= 0) begin
            counts[hit_key] = sat_increment(counts[hit_key]);
            return hit_key;
        end

        key = first_free_key();
        if (key < 0)
            key = least_frequent_key(counts);
        counts[key] = 4'd1;
        return key;
    endfunction
endclass

`endif
