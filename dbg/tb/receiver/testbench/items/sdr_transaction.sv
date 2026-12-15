`ifndef SDR_TRANSACTION
`define SDR_TRANSACTION
class sdr_transaction extends uvm_sequence_item;
    `uvm_object_utils(sdr_transaction)

    function new(string name = "sdr_transaction");
        super.new(name);
    endfunction

    // data[0] — первый байт на линии, старший бит передаётся первым.
    rand bit [7:0]    data[$];
    rand frame_t      frame_type;
    rand bit [7:0]    key;
    rand bit [1:0]    slot;
    rand bit [10:0]   temperature; // Код LM75AD
    bit [7:0]         crc;         // Для KEY используются только [5:0]
    bit [8:0]         raw_reserved = '0;

    static function int frame_size_bytes(bit [1:0] prefix);
        case (prefix)
            2'b11:        return FRAME_SHORT_W / 8;
            2'b00, 2'b01: return FRAME_LONG_W / 8;
            default:      return 0;
        endcase
    endfunction

    function void data_to_fields();
        bit [31:0] bits;
        frame_type = frame_t'('x);
        key = '0;
        slot = '0;
        temperature = '0;
        crc = '0;
        raw_reserved = '0;

        if (data.size() == 0 || data.size() != frame_size_bytes(data[0][7:6])) begin
            `uvm_error(get_name(), $sformatf("Invalid SDR prefix or length: %p", data))
            return;
        end

        foreach (data[i]) bits = {bits[23:0], data[i]};
        case (data[0][7:6])
            2'b11: begin
                frame_type      = FRAME_KEY;
                {key, crc[5:0]} = bits[13:0];
            end
            2'b01: begin
                frame_type      = FRAME_RAW;
                {raw_reserved, slot, temperature, crc} = bits[29:0];
                if (raw_reserved !== '0)
                    `uvm_error(get_name(), "Nonzero RAW reserved bits")
            end
            2'b00: begin
                frame_type = frame_t'(bits[31:29]);
                {key, slot, temperature, crc} = bits[28:0];
            end
        endcase
    endfunction

    function void fields_to_data();
        bit [31:0] bits;
        data.delete();
        case (frame_type)
            FRAME_KEY:          bits = {16'b0, 2'b11, key, crc[5:0]};
            FRAME_RAW:          bits = {2'b01, raw_reserved, slot, temperature, crc};
            FRAME_SYNC,
            FRAME_REFRESH_SYNC: bits = {frame_type, key, slot, temperature, crc};
            default: begin
                `uvm_error(get_name(), $sformatf("Invalid SDR frame type %b", frame_type))
                return;
            end
        endcase

        if (frame_type == FRAME_KEY)
            data = '{bits[15:8], bits[7:0]};
        else
            data = '{bits[31:24], bits[23:16], bits[15:8], bits[7:0]};
    endfunction

    // CRC-6 по первым 10 битам KEY, CRC-8 по первым 24 битам длинного кадра.
    function bit [7:0] calculate_crc();
        bit is_key = (frame_type == FRAME_KEY);
        bit [7:0] remainder = is_key ? 8'h3f : 8'h00;

        for (int i = 0; i < (is_key ? 10 : 24); i++) begin
            bit feedback = remainder[is_key ? 5 : 7] ^ data[i / 8][7 - i % 8];
            remainder = is_key ? {2'b0, remainder[4:0], 1'b0} : {remainder[6:0], 1'b0};
            if (feedback)
                remainder ^= 8'h07;
        end
        return is_key ? remainder : (remainder ^ 8'h55);
    endfunction

    function void pack_with_crc();
        crc = '0;
        fields_to_data();
        crc = calculate_crc();
        data[$] |= crc;
    endfunction

    static function sdr_transaction make_frame(frame_t kind, bit [31:0] word, bit [7:0] key = '0, bit [7:0] crc = '0);
        sdr_transaction frame = sdr_transaction::type_id::create("expected_sdr");
        frame.frame_type = kind;
        frame.key = (kind == FRAME_RAW) ? '0 : key;
        frame.crc = crc;
        {frame.slot, frame.temperature} = (kind == FRAME_KEY) ? '0 : word[12:0];
        frame.fields_to_data();
        return frame;
    endfunction

    function void do_copy(uvm_object rhs);
        sdr_transaction copied;
        if(!$cast(copied, rhs))
            `uvm_fatal(get_name(), "Failed to cast rhs to sdr_transaction")
        super.do_copy(rhs);

        this.data         = copied.data;
        this.frame_type   = copied.frame_type;
        this.key          = copied.key;
        this.slot         = copied.slot;
        this.temperature  = copied.temperature;
        this.crc          = copied.crc;
        this.raw_reserved = copied.raw_reserved;
    endfunction

    function sdr_transaction clone_me();
        sdr_transaction clone;
        uvm_object      tmp;
        
        tmp = this.clone();
        $cast(clone, tmp);
        return clone;
    endfunction

    function bit do_compare(uvm_object rhs, uvm_comparer comparer);
        sdr_transaction compared_tr;
        bit same;

        if (rhs == null || !$cast(compared_tr, rhs))
            return 0;

        same = super.do_compare(rhs, comparer);
        if (!comparer.compare_field_int("frame_type", frame_type, compared_tr.frame_type, $bits(frame_type)))
            return 0;

        if (frame_type !== FRAME_RAW  && frame_type !== FRAME_KEY &&
            frame_type !== FRAME_SYNC && frame_type !== FRAME_REFRESH_SYNC)
            return 0;

        if (frame_type != FRAME_RAW)
            same &= comparer.compare_field_int("key", key, compared_tr.key, $bits(key));
        if (frame_type != FRAME_KEY) begin
            same &= comparer.compare_field_int("slot", slot, compared_tr.slot, $bits(slot));
            same &= comparer.compare_field_int("temperature", temperature, compared_tr.temperature, $bits(temperature));
        end
        if (frame_type == FRAME_RAW)
            same &= comparer.compare_field_int("raw_reserved", raw_reserved, compared_tr.raw_reserved, $bits(raw_reserved));
        
        same &= comparer.compare_field_int("crc", crc, compared_tr.crc, frame_type == FRAME_KEY ? 6 : 8);
        return same;
    endfunction: do_compare

    function string convert2string();
        string msg = $sformatf("frame_type = %s", frame_type.name());
        if (frame_type != FRAME_RAW)
            msg = {msg, $sformatf(", key = %02h", key)};
        if (frame_type != FRAME_KEY)
            msg = {msg, $sformatf(", slot = %0d, temperature = %0.3f C", slot, temperature / 8.0)};
        
        msg = {msg, $sformatf(", crc = %02h", frame_type == FRAME_KEY ? crc[5:0] : crc)};
        return {msg, $sformatf(", data = %p", data)};
    endfunction: convert2string

endclass
`endif
