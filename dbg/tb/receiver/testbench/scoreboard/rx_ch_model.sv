`ifndef RX_CH_MODEL
`define RX_CH_MODEL
class rx_ch_model extends uvm_component;
    `uvm_component_utils(rx_ch_model)
    
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    int num_channel;

    uvm_analysis_imp #(sdr_transaction, rx_ch_model) sdr_ap;
    uvm_analysis_port #(axis_transaction) exp_axis_ap;
    
    rx_ch_config cfg;

    // Наличие ключа в массиве соответствует установленному valid_bits[key].
    local bit [SAMPLE_WIDTH-1:0] dictionary[bit [KEY_WIDTH-1:0]];
    local bit frame_lost;

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);

        sdr_ap      = new("sdr_ap", this);
        exp_axis_ap = new("exp_axis_ap", this);
    endfunction

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        if(!uvm_config_db #(rx_ch_config)::get(this, "*", $sformatf("rx_ch_config_%0d", num_channel), cfg) || cfg == null)
            `uvm_fatal(get_name(), $sformatf("Failed to get rx_ch_config_%0d from uvm_config_db", num_channel))
    endfunction


    function void write(sdr_transaction tr);
        bit [SAMPLE_WIDTH-1:0] sample;
        axis_transaction exp;

        if (frame_lost)
            return;

        if (tr.frame_type == FRAME_RAW && tr.raw_reserved != 0) begin
            frame_lost = 1;
            dictionary.delete();
            return;
        end

        if (tr.crc != tr.calculate_crc()) begin
            // Повреждённый KEY с префиксом 11_000000000 может быть началом RAW.
            frame_lost = tr.frame_type == FRAME_KEY && tr.key == 0 && !tr.crc[5];
            if (tr.frame_type != FRAME_KEY || frame_lost)
                dictionary.delete();
            return;
        end

        if (tr.frame_type != FRAME_RAW && tr.key >= RX_DICT_SIZE)
            return;

        sample = {tr.slot, tr.temperature};
        case (tr.frame_type)
            FRAME_RAW: ;
            FRAME_SYNC, FRAME_REFRESH_SYNC: dictionary[tr.key] = sample;
            FRAME_KEY: begin
                if (!dictionary.exists(tr.key))
                    return;
                sample = dictionary[tr.key];
            end
            default: begin
                `uvm_error(get_full_name(), "Invalid SDR frame type")
                return;
            end
        endcase

        exp      = axis_transaction::type_id::create("expected_axis");
        exp.data = 32'(sample);
        exp.tid  = cfg.tid_val;
        exp_axis_ap.write(exp);
    endfunction
endclass
`endif
