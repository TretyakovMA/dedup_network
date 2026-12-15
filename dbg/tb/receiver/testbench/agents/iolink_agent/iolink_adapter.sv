`ifndef IOLINK_ADAPTER
`define IOLINK_ADAPTER
class iolink_adapter extends uvm_reg_adapter;
    `uvm_object_utils(iolink_adapter)

    local bit [7:0] next_id;

    function new(string name = "iolink_adapter");
        super.new(name);
        supports_byte_enable = 1;
        provides_responses   = 1;
    endfunction

    function uvm_sequence_item reg2bus(const ref uvm_reg_bus_op rw);
        iolink_transaction tr = iolink_transaction::type_id::create("tr");
        tr.request_id = next_id++;
        tr.addr       = rw.addr[31:0];
        tr.opcode     = (rw.kind == UVM_WRITE) ? IOLINK_WRITE_REQ : IOLINK_READ_REQ;
        tr.size       = (rw.kind == UVM_WRITE) ? 1 : 0;
        tr.be         = (rw.kind == UVM_WRITE) ? rw.byte_en[3:0] : 4'hF;
        tr.data       = (rw.kind == UVM_WRITE) ? rw.data[31:0] : '0;
        return tr;
    endfunction

    function void bus2reg(uvm_sequence_item bus_item, ref uvm_reg_bus_op rw);
        iolink_transaction tr;
        if (!$cast(tr, bus_item))
            `uvm_fatal(get_type_name(), "Expected an IO-Link transaction")

        rw.addr = tr.addr;
        rw.data = tr.data;
        case (tr.opcode)
            IOLINK_READ_RESP:  rw.kind = UVM_READ;
            IOLINK_WRITE_RESP: rw.kind = UVM_WRITE;
            default: begin
                `uvm_error(get_type_name(), {"Expected a CSR response: ", tr.convert2string()})
                rw.status = UVM_NOT_OK;
                return;
            end
        endcase
        rw.status = (tr.status === IOLINK_OKAY) ? UVM_IS_OK : UVM_NOT_OK;
    endfunction
endclass
`endif
