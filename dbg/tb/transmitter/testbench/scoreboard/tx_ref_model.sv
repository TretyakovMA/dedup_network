`ifndef TX_REF_MODEL
`define TX_REF_MODEL
class tx_ref_model extends uvm_component;
    `uvm_component_utils(tx_ref_model)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction: new

    `uvm_analysis_imp_decl(_spi)

    uvm_tlm_analysis_fifo #(i2c_transaction)                  i2c_fifo;
    uvm_analysis_imp_spi #(spi_transaction, tx_ref_model)     spi_ap;
    uvm_analysis_port #(spi_transaction)                      exp_spi_ap;
    uvm_analysis_port #(bit)                                  exp_spi_irq_ap;
    uvm_analysis_port #(sdr_transaction)                      exp_sdr_ap;

    tx_config       cfg;
    tx_regs         reg_block;
    uvm_reg_addr_t  int_enable_reg_addr;
    uvm_reg_addr_t  i2c_sensor_err_reg_addr;
    tx_dedup_policy policy;
    bit [3:0]       i2c_nack_mask;
    bit             i2c_nack_irq_en;
    bit             i2c_nack_irq;

    typedef struct {
        frame_t      kind;
        int unsigned byte_idx;
    } counter_byte_t;

    counter_byte_t counter_bytes[uvm_reg_addr_t];
    bit [31:0]     frame_count[frame_t];
    bit [31:0]     frame_snapshot[frame_t];

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        i2c_fifo    = new("i2c_fifo", this);
        spi_ap      = new("spi_ap", this);
        exp_spi_ap  = new("exp_spi_ap", this);
        exp_spi_irq_ap = new("exp_spi_irq_ap", this);
        exp_sdr_ap  = new("exp_sdr_ap", this);
    endfunction: build_phase

    function void connect_phase(uvm_phase phase);
        if(!uvm_config_db #(tx_config)::get(this, "", "tx_config", cfg))
            `uvm_fatal(get_name(), "Failed to get tx_config from uvm_config_db")
        if (!uvm_config_db #(tx_regs)::get(this, "", "reg_block", reg_block) || reg_block == null)
            `uvm_fatal(get_name(), "Failed to get TX register block")
    endfunction: connect_phase

    function void map_frame_counter(frame_t kind, uvm_reg rg);
        uvm_reg_addr_t addresses[];
        void'(rg.get_addresses(reg_block.default_map, addresses));
        foreach (addresses[i])
            counter_bytes[addresses[i]] = '{kind, i};
        frame_count[kind] = '0;
        frame_snapshot[kind] = '0;
    endfunction

    function void count_frame(frame_t kind);
        if (!(&frame_count[kind]))
            frame_count[kind]++;
    endfunction

    function bit is_frame_counter_read(spi_transaction tr);
        return tr.op == spi_transaction::READ && counter_bytes.exists(tr.addr);
    endfunction

    function void write_spi(spi_transaction tr);
        `uvm_info(get_name(), {"Get tr: ", tr.convert2string()}, UVM_FULL)
        if (is_frame_counter_read(tr)) begin
            counter_byte_t sel = counter_bytes[tr.addr];
            spi_transaction exp = tr.clone_me();

            // Чтение младшего байта фиксирует все 32 бита до следующего чтения этого байта.
            if (sel.byte_idx == 0)
                frame_snapshot[sel.kind] = frame_count[sel.kind];
            exp.data = frame_snapshot[sel.kind][8 * sel.byte_idx +: 8];
            exp_spi_ap.write(exp);
        end
        else if (tr.op == spi_transaction::WRITE) begin
            if (tr.addr == 7'(reg_block.CMD_REG.get_address()) &&
                tr.data[reg_block.CMD_REG.clr_counters_cmd.get_lsb_pos()]) begin
                foreach (frame_count[kind])
                    frame_count[kind] = '0;
            end
            else if (tr.addr == 7'(int_enable_reg_addr)) begin
                i2c_nack_irq_en = tr.data[3];
            end 
            // W1C
            else if (tr.addr == 7'(i2c_sensor_err_reg_addr)) begin
                i2c_nack_mask &= ~tr.data[3:0];
                update_i2c_nack_irq();
            end 
        end
    endfunction

    function void update_i2c_nack_irq();
        bit irq_level = i2c_nack_irq_en && (|i2c_nack_mask);
        if (irq_level && !i2c_nack_irq)
            exp_spi_irq_ap.write(1'b1);
        i2c_nack_irq = irq_level;
    endfunction


    function void start_of_simulation_phase(uvm_phase phase);
        super.start_of_simulation_phase(phase);

        int_enable_reg_addr     = reg_block.INT_ENABLE_REG.get_address();
        i2c_sensor_err_reg_addr = reg_block.I2C_SENSOR_ERR_REG.get_address();
        map_frame_counter(FRAME_SYNC,         reg_block.CNT_SYNC_FRAMES);
        map_frame_counter(FRAME_RAW,          reg_block.CNT_RAW_FRAMES);
        map_frame_counter(FRAME_KEY,          reg_block.CNT_KEY_FRAMES);
        map_frame_counter(FRAME_REFRESH_SYNC, reg_block.CNT_REFRESH_FRAMES);
    endfunction: start_of_simulation_phase

    function tx_dedup_policy get_policy();
        case (cfg.algo_sel)
            POLICY_LFU:     return tx_lfu_policy::type_id::create("lfu");
            POLICY_CLOCK:   return tx_clock_policy::type_id::create("clock");
            POLICY_SLRU:    return tx_slru_policy::type_id::create("slru");
            POLICY_TINYLFU: return tx_tinylfu_policy::type_id::create("tinylfu");
            default: `uvm_fatal(get_name(), $sformatf("Invalid deduplication policy %b", cfg.algo_sel))
        endcase
    endfunction

    task post_configure_phase(uvm_phase phase);
        if (!cfg.bypass_en) begin
            policy = get_policy();
            policy.cfg = cfg;
        end
    endtask

    // KEY: CRC-6/CDMA2000-B по 10 битам. Длинные кадры: CRC-8/I-432-1 по 24 битам.
    function bit [7:0] calculate_crc(sdr_transaction item);
        bit [23:0] payload;
        bit is_key = (item.frame_type == FRAME_KEY);
        bit [7:0] crc = is_key ? 8'h3f : 8'h00;

        case (item.frame_type)
            FRAME_KEY:          payload = {14'b0, 2'b11, item.key};
            FRAME_RAW:          payload = {2'b01, item.raw_reserved, item.slot, item.temperature};
            FRAME_SYNC,
            FRAME_REFRESH_SYNC: payload = {item.frame_type, item.key, item.slot, item.temperature};
            default: `uvm_fatal(get_name(), $sformatf("Invalid SDR frame type %b", item.frame_type))
        endcase

        for (int i = is_key ? 9 : 23; i >= 0; i--) begin
            bit feedback = crc[is_key ? 5 : 7] ^ payload[i];
            crc = is_key ? {2'b0, crc[4:0], 1'b0} : {crc[6:0], 1'b0};
            if (feedback)
                crc ^= 8'h07;
        end
        return is_key ? crc : (crc ^ 8'h55);
    endfunction

    task run_phase(uvm_phase phase);
        i2c_transaction  i2c_item;
        sdr_transaction  sdr_item;
        int              slot;

        forever begin
            i2c_fifo.get(i2c_item);
                
            // Определение номера датчика
            for (slot = 0; slot < cfg.i2c_sensor_addrs.size(); slot++) begin
                if (cfg.i2c_sensor_addrs[slot] == i2c_item.addr_sensor)
                    break;
            end
            if (slot == cfg.i2c_sensor_addrs.size()) begin
                `uvm_error(get_name(), $sformatf("Unexpected sensor address 0x%02h", i2c_item.addr_sensor))
                continue;
            end
            
            if(i2c_item.ack == NACK) begin
                i2c_nack_mask[slot] = 1'b1;
                update_i2c_nack_irq();
                continue;
            end

            if (i2c_item.op != I2C_RD)
                continue;
            if (i2c_item.data.size() != 2) begin
                `uvm_error(get_name(), $sformatf("Expected 2 LM75AD bytes, got %0d", i2c_item.data.size()))
                continue;
            end

            // Упаковываем данные из i2c в sdr
            sdr_item = sdr_transaction::type_id::create("expected_sdr");
            sdr_item.slot = slot[1:0];
            sdr_item.temperature = {i2c_item.data[0], i2c_item.data[1][7:5]};
            if (cfg.bypass_en)
                sdr_item.frame_type = FRAME_RAW;
            else
                policy.encode(sdr_item);

            sdr_item.crc = calculate_crc(sdr_item);
            sdr_item.fields_to_data();
            exp_sdr_ap.write(sdr_item);
        end
    endtask
endclass
`endif
