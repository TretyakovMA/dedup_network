`ifndef TX_TINYLFU_POLICY
`define TX_TINYLFU_POLICY
// TinyLFU ведёт локальные счётчики словаря и оценивает частоту новых слов при промахах.
class tx_tinylfu_policy extends tx_dedup_policy;
    `uvm_object_utils(tx_tinylfu_policy)

    local counts_t counts;
    // Две строки Count-Min Sketch (CMS) и два поколения фильтра Блума.
    local bit [3:0] cms[2][256];
    local bit [4095:0] bf_active, bf_old;
    local bit [15:0] previous_period;
    local int unsigned words_in_period = 0;

    function new(string name = "tx_tinylfu_policy");
        super.new(name);
    endfunction

    protected virtual function int select_key(input word_t word, input int hit_key);
        int key = hit_key;
        if (hit_key >= 0)
            counts[hit_key] = sat_increment(counts[hit_key]);
        else
            key = select_on_miss(word);

        // В период старения входят попадания и все промахи, включая слова, переданные в RAW.
        update_aging();
        return key;
    endfunction

    local function int select_on_miss(input word_t word);
        tx_hashes_t hashes = calc_hashes(word);
        bit seen;
        bit [3:0] estimate;
        int key;

        // Слово считается уже встречавшимся, если каждый из двух битов установлен хотя бы в одном поколении.
        if (cfg.bf_en) begin
            seen = (bf_active[hashes.bf1] || bf_old[hashes.bf1]) &&
                   (bf_active[hashes.bf2] || bf_old[hashes.bf2]);
            // Регистрируем текущий промах в активном поколении перед проверкой допуска к CMS.
            bf_active[hashes.bf1] = 1'b1;
            bf_active[hashes.bf2] = 1'b1;
            if (!seen)
                return -1;
        end

        estimate = update_cms(hashes);
        key = first_free_key();
        if (key < 0) begin
            key = least_frequent_key(counts);
            // Замена допустима, когда оценка CMS строго выше локального счётчика вытесняемой записи.
            if (estimate <= counts[key])
                return -1;
        end

        counts[key] = 4'd1;
        return key;
    endfunction

    local function bit [3:0] update_cms(input tx_hashes_t hashes);
        bit [3:0] count0 = cms[0][hashes.cms1];
        bit [3:0] count1 = cms[1][hashes.cms2];
        bit [3:0] minimum = (count0 < count1) ? count0 : count1;

        // При консервативном обновлении увеличиваем только счётчики с минимальным значением.
        if (cfg.cu_disable || count0 == minimum)
            count0 = sat_increment(count0);
        if (cfg.cu_disable || count1 == minimum)
            count1 = sat_increment(count1);

        cms[0][hashes.cms1] = count0;
        cms[1][hashes.cms2] = count1;
        return (count0 < count1) ? count0 : count1;
    endfunction

    local function void update_aging();
        // При смене периода отсчёт начинается заново.
        if (cfg.aging_period != previous_period)
            words_in_period = 0;
        previous_period = cfg.aging_period;

        if (cfg.aging_period == 0)
            return;

        words_in_period++;
        if (words_in_period != int'(cfg.aging_period))
            return;

        words_in_period = 0;
        // На границе периода делим счётчики пополам, если старение разрешено.
        if (!cfg.aging_disable) begin
            foreach (counts[key])
                counts[key] >>= 1;
            foreach (cms[row, index])
                cms[row][index] >>= 1;
        end
        // При ротации активное поколение фильтра Блума становится предыдущим, а новое активное очищается.
        if (cfg.bf_en) begin
            bf_old = bf_active;
            bf_active = '0;
        end
    endfunction

    local function tx_hashes_t calc_hashes(input word_t word);
        tx_hashes_t hashes;
        hashes.bf1  = ref_hash(word, 0);
        hashes.bf2  = ref_hash(word, 1);
        hashes.cms1 = 8'(ref_hash(word, 2));
        hashes.cms2 = 8'(ref_hash(word, 3));
        return hashes;
    endfunction
endclass

`endif
