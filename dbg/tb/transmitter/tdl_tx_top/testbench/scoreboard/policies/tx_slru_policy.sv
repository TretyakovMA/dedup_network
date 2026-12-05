`ifndef TX_SLRU_POLICY
`define TX_SLRU_POLICY
// SLRU хранит новые записи в Probationary, а повторно использованные переводит в Protected.
class tx_slru_policy extends tx_dedup_policy;
    `uvm_object_utils(tx_slru_policy)

    // В начале каждой очереди находится запись, к которой обращались последней (MRU),
    // в конце — запись, к которой дольше всего не обращались (LRU).
    local int probationary_keys[$];
    local int protected_keys[$];

    function new(string name = "tx_slru_policy");
        super.new(name);
    endfunction

    protected virtual function int select_key(input bit [31:0] word, input int hit_key, input tx_config cfg);
        int probationary_limit = int'(cfg.slru_thresh);
        int key;

        if (probationary_limit == 0 || probationary_limit >= TX_DICT_SIZE)
            `uvm_fatal(get_name(), $sformatf("Invalid SLRU quota %0d", probationary_limit))

        if (hit_key >= 0) begin
            touch_key(hit_key, TX_DICT_SIZE - probationary_limit);
            return hit_key;
        end

        // При заполнении Probationary вытесняем его LRU-запись даже при наличии свободных ключей.
        if (probationary_keys.size() < probationary_limit)
            key = first_free_key();
        else
            key = probationary_keys.pop_back();
        probationary_keys.push_front(key);
        return key;
    endfunction

    local function void touch_key(input int key, input int protected_limit);
        int demoted_key;

        // Попадание в Protected перемещает запись в начало той же очереди.
        foreach (protected_keys[index]) begin
            if (protected_keys[index] == key) begin
                protected_keys.delete(index);
                protected_keys.push_front(key);
                return;
            end
        end

        // При переводе записи в полный Protected возвращаем его LRU-запись в начало Probationary.
        foreach (probationary_keys[index]) begin
            if (probationary_keys[index] == key) begin
                probationary_keys.delete(index);
                if (protected_keys.size() == protected_limit) begin
                    demoted_key = protected_keys.pop_back();
                    probationary_keys.push_front(demoted_key);
                end
                protected_keys.push_front(key);
                return;
            end
        end

        `uvm_fatal(get_name(), $sformatf("Hit key %0d is missing from both SLRU segments", key))
    endfunction
endclass

`endif
