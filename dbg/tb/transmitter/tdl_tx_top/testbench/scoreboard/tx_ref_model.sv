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
    uvm_analysis_port #(sdr_transaction)                      exp_sdr_ap;

    tx_config cfg;
    tx_dedup_policy policy;

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        i2c_fifo    = new("i2c_fifo", this);
        spi_ap      = new("spi_ap", this);
        exp_spi_ap  = new("exp_spi_ap", this);
        exp_sdr_ap  = new("exp_sdr_ap", this);
    endfunction: build_phase

    function void connect_phase(uvm_phase phase);
        if(!uvm_config_db #(tx_config)::get(this, "", "tx_config", cfg))
            `uvm_fatal(get_name(), "Failed to get tx_config from uvm_config_db")
    endfunction: connect_phase

    // Записи и запросы чтения SPI пока только журналируются.
    function void write_spi(spi_transaction tr);
        `uvm_info(get_name(), {"Get tr: ", tr.convert2string()}, UVM_FULL)
    endfunction

    task post_configure_phase(uvm_phase phase);
        policy = get_policy();
    endtask

    task run_phase(uvm_phase phase);
        i2c_transaction  i2c_item;
        sdr_transaction  sdr_item;
        bit [31:0]       word_data;
        int              slot;

        forever begin
            i2c_fifo.get(i2c_item);
            if (i2c_item.op != I2C_RD || i2c_item.ack != NACK || i2c_item.data.size() != 2)
                continue;

            for (slot = 0; slot < cfg.i2c_sensor_addrs.size(); slot++) begin
                if (cfg.i2c_sensor_addrs[slot] == i2c_item.addr_sensor)
                    break;
            end
            if (slot == cfg.i2c_sensor_addrs.size()) begin
                `uvm_error(get_name(), $sformatf("Unexpected sensor address 0x%02h", i2c_item.addr_sensor))
                continue;
            end
            word_data = {19'b0, 2'(slot), i2c_item.data[0], i2c_item.data[1][7:5]};
            
            if (cfg.bypass_en) begin
                sdr_item            = sdr_transaction::type_id::create("sdr_item");
                sdr_item.data       = word_data;
                sdr_item.key        = '0;
                sdr_item.frame_type = FRAME_RAW;
            end 
            else begin
                sdr_item = policy.encode(word_data, cfg);
            end
            exp_sdr_ap.write(sdr_item);
        end
    endtask

    function tx_dedup_policy get_policy();
        case (cfg.algo_sel)
            POLICY_LFU:     return tx_lfu_policy::type_id::create("lfu");
            POLICY_CLOCK:   return tx_clock_policy::type_id::create("clock");
            POLICY_SLRU:    return tx_slru_policy::type_id::create("slru");
            POLICY_TINYLFU: return tx_tinylfu_policy::type_id::create("tinylfu");
            default: `uvm_fatal(get_name(), $sformatf("Invalid deduplication policy %b", cfg.algo_sel))
        endcase
    endfunction

endclass
`endif
