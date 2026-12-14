`ifndef TX_DEDUP_POLICY
`define TX_DEDUP_POLICY
// Общая модель словаря для всех политик. Преобразует результат поиска и выбора ключа в кадр SDR.
virtual class tx_dedup_policy extends uvm_object;
    typedef bit [31:0] word_t;
    typedef bit [TX_DICT_SIZE-1:0][3:0] counts_t;

    tx_config cfg;

    // По ключу находим вытесняемое слово, а по слову — ключ при точном поиске.
    local word_t words_by_key[TX_DICT_SIZE];
    local int keys_by_word[word_t];
    local int next_unused_key = 0;
    local int unsigned refresh_count[TX_DICT_SIZE];

    function new(string name = "tx_dedup_policy");
        super.new(name);
    endfunction

    function void encode(sdr_transaction sdr_item);
        word_t word = {19'b0, sdr_item.slot, sdr_item.temperature};
        int hit_key = keys_by_word.exists(word) ? keys_by_word[word] : -1;
        int key = select_key(word, hit_key);

        // Повторение зависит от числа попаданий в физическую строку для любой политики.
        if (hit_key >= 0) begin
            sdr_item.key = hit_key[7:0];
            sdr_item.frame_type = FRAME_KEY;
            if (cfg.refresh_en) begin
                int period;
                case (cfg.refresh_period)
                    0: period = 16;
                    1: period = 8;
                    2: period = 32;
                    3: period = 64;
                endcase
                refresh_count[hit_key]++;
                if (refresh_count[hit_key] >= period) begin
                    refresh_count[hit_key] = 0;
                    sdr_item.frame_type = FRAME_REFRESH_SYNC;
                end
            end
            return;
        end
        if (key < 0) begin
            sdr_item.frame_type = FRAME_RAW;
            sdr_item.key = '0;
            return;
        end

        // Свободные ключи выдаются по возрастанию. При замене удаляем из индекса старое слово.
        if (key == next_unused_key)
            next_unused_key++;
        else
            keys_by_word.delete(words_by_key[key]);

        words_by_key[key] = word;
        refresh_count[key] = 0;
        keys_by_word[word] = key;
        // Кадр SYNC передаёт новое слово вместе с назначенным ему ключом.
        sdr_item.frame_type = FRAME_SYNC;
        sdr_item.key = key[7:0];
    endfunction

    // Обновляет служебные данные политики. При промахе возвращает ключ вставки или -1 для кадра RAW.
    pure virtual protected function int select_key(input word_t word, input int hit_key);

    protected function int first_free_key();
        return (next_unused_key < TX_DICT_SIZE) ? next_unused_key : -1;
    endfunction

    // Вызывается при полном словаре. При равной частоте выбирается наименьший ключ.
    protected function int least_frequent_key(input counts_t counts);
        int victim = 0;
        for (int key = 1; key < TX_DICT_SIZE; key++) begin
            if (counts[key] < counts[victim])
                victim = key;
        end
        return victim;
    endfunction

    // Четырёхбитный счётчик насыщается на 15.
    protected function bit [3:0] sat_increment(input bit [3:0] count);
        return (&count) ? count : count + 4'd1;
    endfunction
endclass
`endif
