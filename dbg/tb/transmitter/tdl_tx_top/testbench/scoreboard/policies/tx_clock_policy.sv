`ifndef TX_CLOCK_POLICY
`define TX_CLOCK_POLICY
// Clock выбирает запись для вытеснения кольцевым обходом с учётом битов второго шанса.
class tx_clock_policy extends tx_dedup_policy;
    `uvm_object_utils(tx_clock_policy)

    // Попадание и вставка устанавливают бит второго шанса для выбранного ключа.
    local bit [TX_DICT_SIZE-1:0] used;
    local int unsigned hand = 0;

    function new(string name = "tx_clock_policy");
        super.new(name);
    endfunction

    protected virtual function int select_key(input bit [31:0] word, input int hit_key, input tx_config cfg);
        int key;
        if (hit_key >= 0) begin
            used[hit_key] = 1'b1;
            return hit_key;
        end

        key = first_free_key();
        if (key < 0) begin
            // Пропускаем отмеченные записи, сбрасывая биты второго шанса. Вытесняем первую запись с нулевым битом.
            while (used[hand]) begin
                used[hand] = 1'b0;
                hand = (hand + 1) % TX_DICT_SIZE;
            end
            // Следующий обход начнётся со строки после вытесненной.
            key = hand;
            hand = (hand + 1) % TX_DICT_SIZE;
        end

        used[key] = 1'b1;
        return key;
    endfunction
endclass

`endif
