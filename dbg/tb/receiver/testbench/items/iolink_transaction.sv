`ifndef IOLINK_TRANSACTION
`define IOLINK_TRANSACTION

// Один пакет. Направление задаёт порт монитора (RX или TX).
class iolink_transaction extends uvm_sequence_item;
    `uvm_object_utils(iolink_transaction)

    function new(string name = "iolink_transaction");
        super.new(name);
    endfunction

    rand iolink_opcode_t opcode     = IOLINK_READ_REQ;
    rand logic [7:0]     request_id = '0;
    rand logic [3:0]     size       = '0;
    rand iolink_status_t status     = IOLINK_OKAY;
    rand logic [3:0]     be         = 4'hF;
    rand logic [7:0]     reserved   = '0;
    rand logic [31:0]    addr       = '0;
    rand logic [31:0]    data       = '0;

    // По умолчанию генерируем запрос ЦПУ. В негативных тестах поля можно переопределить.
    constraint c_request {
        soft opcode inside {IOLINK_READ_REQ, IOLINK_WRITE_REQ, IOLINK_POSTED_WRITE};
        soft size == ((opcode inside {IOLINK_READ_REQ, IOLINK_WRITE_RESP}) ? 0 : 1);
        soft status == IOLINK_OKAY;
        soft reserved == 0;
        soft addr[1:0] == 0;
        if (opcode inside {IOLINK_READ_REQ, IOLINK_READ_RESP})
            soft be == 4'hF;
        if (opcode == IOLINK_WRITE_RESP)
            soft be == 0;
    }

    

    static function bit has_addr(logic [3:0] op);
        return op inside {IOLINK_READ_REQ, IOLINK_WRITE_REQ, IOLINK_POSTED_WRITE};
    endfunction

    static function bit has_data(logic [3:0] op);
        return op inside {IOLINK_WRITE_REQ, IOLINK_POSTED_WRITE, IOLINK_READ_RESP};
    endfunction

    // SIZE может быть ошибочным. При неизвестном OPCODE DUT принимает только заголовок.
    static function int packet_size_words(logic [3:0] op);
        return 1 + has_addr(op) + has_data(op);
    endfunction

    function iolink_words_t to_words();
        iolink_words_t words;
        words.push_back({opcode, request_id, size, status, be, reserved});
        if (has_addr(opcode)) words.push_back(addr);
        if (has_data(opcode)) words.push_back(data);
        return words;
    endfunction

    function bit from_words(input iolink_words_t words);
        if (words.size() == 0 || words.size() != packet_size_words(words[0][31:28]))
            return 0;

        opcode     = iolink_opcode_t'(words[0][31:28]);
        request_id = words[0][27:20];
        size       = words[0][19:16];
        status     = iolink_status_t'(words[0][15:12]);
        be         = words[0][11:8];
        reserved   = words[0][7:0];
        addr       = has_addr(opcode) ? words[1] : '0;
        data       = has_data(opcode) ? words[$] : '0;
        return 1;
    endfunction

    function void do_copy(uvm_object rhs);
        iolink_transaction copied;
        if (rhs == null || !$cast(copied, rhs))
            `uvm_fatal(get_name(), "Failed to cast rhs to iolink_transaction")
        super.do_copy(rhs);
        opcode     = copied.opcode;
        request_id = copied.request_id;
        size       = copied.size;
        status     = copied.status;
        be         = copied.be;
        reserved   = copied.reserved;
        addr       = copied.addr;
        data       = copied.data;
    endfunction

    function iolink_transaction clone_me();
        iolink_transaction copied;
        if (!$cast(copied, this.clone()))
            `uvm_fatal(get_name(), "Failed to clone iolink_transaction")
        return copied;
    endfunction

    function bit do_compare(uvm_object rhs, uvm_comparer comparer);
        iolink_transaction other;
        bit same;
        if (rhs == null || !$cast(other, rhs))
            return 0;

        same = super.do_compare(rhs, comparer);
        if (!comparer.compare_field_int("opcode", opcode, other.opcode, $bits(opcode)))
            return 0;
        same &= comparer.compare_field_int("request_id", request_id, other.request_id, $bits(request_id));
        same &= comparer.compare_field_int("size", size, other.size, $bits(size));
        same &= comparer.compare_field_int("status", status, other.status, $bits(status));
        same &= comparer.compare_field_int("be", be, other.be, $bits(be));
        same &= comparer.compare_field_int("reserved", reserved, other.reserved, $bits(reserved));
        if (has_addr(opcode))
            same &= comparer.compare_field_int("addr", addr, other.addr, $bits(addr));
        if (has_data(opcode))
            same &= comparer.compare_field_int("data", data, other.data, $bits(data));
        return same;
    endfunction

    function string convert2string();
        string msg = $sformatf("opcode = %s(%h), request_id = %02h, size = %0d, status = %s(%h), be = %h, reserved = %02h",
                               opcode.name(), opcode, request_id, size, status.name(), status, be, reserved);
        if (has_addr(opcode)) msg = {msg, $sformatf(", addr = %08h", addr)};
        if (has_data(opcode)) msg = {msg, $sformatf(", data = %08h", data)};
        return msg;
    endfunction
endclass
`endif
