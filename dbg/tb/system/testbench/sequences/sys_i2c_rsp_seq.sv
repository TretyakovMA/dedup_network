`ifndef SYS_I2C_RSP_SEQ
`define SYS_I2C_RSP_SEQ
class sys_i2c_rsp_seq extends sys_base_seq;
    `uvm_object_utils(sys_i2c_rsp_seq)
    `uvm_declare_p_sequencer(i2c_sequencer)

    sys_traffic_mode_t mode = RANDOM_WALK;

    // Один шаг кода LM75AD равен 0,125 °C. Каждый слот имеет свой поток значений.
    typedef struct {
        int seed;
        int code;
        int unsigned index;
        int unsigned spike_left;
    } sensor_state_t;

    sensor_state_t sensors[4];
    int hot_order[4][32];
    int unsigned fill_index[4];
    real zipf_cdf[];

    function new(string name = "sys_i2c_rsp_seq");
        super.new(name);
    endfunction

    function void init_sensors();
        int seed = cfg.sensor_seed;
        // На всех TX инициализация идёт в одном порядке и не зависит от момента START.
        foreach (sensors[i]) begin
            fill_index[i] = 0;
            sensors[i].seed = $dist_uniform(seed, 1, 32'h7fff_fffe);
            sensors[i].code = cfg.temp_code;
            sensors[i].index = 0;
            sensors[i].spike_left = 0;
        end
        if (mode == ZIPF) begin
            real sum = 0.0;
            zipf_cdf = new[cfg.workset_size];
            foreach (zipf_cdf[i]) begin
                sum += 1.0 / ((i + 1.0) ** cfg.zipf_alpha);
                zipf_cdf[i] = sum;
            end
            foreach (zipf_cdf[i])
                zipf_cdf[i] /= sum;
        end
    endfunction

    function int random_walk(ref sensor_state_t s);
        if (s.index == 0 || $dist_uniform(s.seed, 0, 99) < cfg.temp_hold_probability_pct)
            return s.code;
        if (s.code == -1024) return -1023;
        if (s.code ==  1023) return  1022;
        return s.code + ($dist_uniform(s.seed, 0, 1) ? 1 : -1);
    endfunction

    function int zipf_sample(ref sensor_state_t s);
        real p = $dist_uniform(s.seed, 0, 999999999) / 1.0e9;
        int lo = 0;
        int hi = zipf_cdf.size() - 1;
        while (lo < hi) begin
            int mid = (lo + hi) / 2;
            if (p < zipf_cdf[mid]) hi = mid;
            else                  lo = mid + 1;
        end
        return lo;
    endfunction

    function int hot_cold_sample(ref sensor_state_t s);
        if ($dist_uniform(s.seed, 0, 99) < cfg.hot_probability_pct)
            return $dist_uniform(s.seed, 0, 31);
        return $dist_uniform(s.seed, 32, 1055);
    endfunction

    function int scan_sample(ref sensor_state_t s);
        // 2000 обращений к 128 словам, 512 новых значений, возврат к исходному набору.
        if (s.index >= 2000 && s.index < 2512)
            return 128 + (s.index - 2000);
        return $dist_uniform(s.seed, 0, 127);
    endfunction

    // Номер чтения одного слота после заполнения словаря. Каждый обход даёт
    // четыре разных слова на TX за счёт номера слота в старших битах.
    function int scan_resistance_sample(ref sensor_state_t s, input int slot);
        int unsigned pos, offset;
        int unsigned cycle_len = 64 + cfg.hot_rounds();
        if (s.index < 128) return 128 + s.index;
        if (s.index < cfg.training_end())
            pos = (s.index - 128) % cfg.hot_rounds();
        else begin
            // Сначала 64 новых кода на слот, затем один проход по горячему набору.
            offset = s.index - cfg.training_end();
            if (offset % cycle_len < 64)
                return 256 + 64 * (offset / cycle_len) + offset % cycle_len;
            pos = offset % cycle_len - 64;
        end
        if (mode != DELAYED_REUSE_RANDOM)
            return 64 + pos;

        // Новая перестановка Фишера — Йетса для каждого прохода и слота.
        if (pos == 0) begin
            for (int i = 0; i < cfg.hot_rounds(); i++)
                hot_order[slot][i] = 64 + i;
            for (int i = cfg.hot_rounds() - 1; i > 0; i--) begin
                int j = $dist_uniform(s.seed, 0, i);
                int tmp = hot_order[slot][i];
                hot_order[slot][i] = hot_order[slot][j];
                hot_order[slot][j] = tmp;
            end
        end
        return hot_order[slot][pos];
    endfunction

    function int spike_sample(ref sensor_state_t s);
        if (s.spike_left != 0) begin
            s.spike_left--;
            return s.code;
        end
        if ($dist_uniform(s.seed, 0, 99) < cfg.spike_probability_pct) begin
            s.spike_left = cfg.spike_length - 1;
            return $dist_uniform(s.seed, 0, 1) ? $dist_uniform(s.seed, 400, 800)
                                               : $dist_uniform(s.seed, -320, -80);
        end
        return $dist_uniform(s.seed, 192, 208);
    endfunction

    function int multisensor_sample(ref sensor_state_t s, input int slot);
        case (slot)
            0: return cfg.temp_code;
            1: return random_walk(s);
            2: return 192 + (s.index % 32 < 16 ? s.index % 32 : 31 - s.index % 32);
            3: return spike_sample(s);
        endcase
    endfunction

    function bit [15:0] sample_temp(int slot);
        sensor_state_t s = sensors[slot];
        // Один и тот же код разных слотов формирует разные 13-битные слова.
        // Заполнение не сдвигает генератор и индекс основного сценария.
        if (cfg.fill_dict && fill_index[slot] < cfg.fill_rounds()) begin
            bit [10:0] code = fill_index[slot] / 2;
            fill_index[slot]++;
            return {code, 5'b0};
        end
        case (mode)
            CONSTANT:     s.code = cfg.temp_code;
            RANDOM_WALK:  s.code = random_walk(s);
            UNIFORM:      s.code = $dist_uniform(s.seed, 0, cfg.workset_size - 1);
            ZIPF:         s.code = zipf_sample(s);
            HOT_COLD:     s.code = hot_cold_sample(s);
            SCAN:         s.code = scan_sample(s);
            SCAN_RESISTANCE, DELAYED_REUSE, DELAYED_REUSE_RANDOM:
                s.code = scan_resistance_sample(s, slot);
            PHASE_CHANGE: s.code = 256 * ((s.index / cfg.phase_length) % 3) + $dist_uniform(s.seed, 0, 255);
            CYCLIC:       s.code = s.index % cfg.workset_size;
            SPIKE:        s.code = spike_sample(s);
            MULTISENSOR:  s.code = multisensor_sample(s, slot);
        endcase
        s.index++;
        sensors[slot] = s;
        return {s.code[10:0], 5'b0};
    endfunction

    task body();
        i2c_transfer_item request, response;
        int slot_by_addr[bit [6:0]];
        bit [15:0] snapshot;
        bit send_lsb;
        init_sensors();
        foreach (cfg.i2c_agent_cfg.i2c_sensor_addrs[i])
            slot_by_addr[cfg.i2c_agent_cfg.i2c_sensor_addrs[i]] = i;

        forever begin
            p_sequencer.tr_fifo.get(request);
            response = request.clone_me();
            start_item(response);
            case (response.action)
                I2C_DRIVE_ACK: begin
                    response.ack = ACK;
                    send_lsb = 0;
                end
                I2C_DRIVE_DATA: begin
                    // Оба байта Temp относятся к одному измерению.
                    if (!send_lsb)
                        snapshot = sample_temp(slot_by_addr[response.addr_sensor]);
                    response.data = send_lsb ? snapshot[7:0] : snapshot[15:8];
                    send_lsb = 1;
                end
                default: `uvm_fatal(get_name(), "Unknown I2C action")
            endcase
            finish_item(response);
        end
    endtask
endclass
`endif
