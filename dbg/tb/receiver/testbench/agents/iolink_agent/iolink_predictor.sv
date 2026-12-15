`ifndef IOLINK_PREDICTOR
`define IOLINK_PREDICTOR
class iolink_predictor extends uvm_reg_predictor #(iolink_transaction);
    `uvm_component_utils(iolink_predictor)
    `uvm_analysis_imp_decl(_req)

    uvm_analysis_imp_req #(iolink_transaction, iolink_predictor) req_ap;
    local iolink_transaction pending;

    function new(string name, uvm_component parent);
        super.new(name, parent);
        req_ap = new("req_ap", this);
    endfunction

    function void reset();
        pending = null;
    endfunction

    // В IO-Link одновременно ожидается не более одного ответа CSR.
    function void write_req(iolink_transaction tr);
        uvm_reg rg;
        if (!iolink_transaction::has_addr(tr.opcode))
            return;

        rg = map.get_reg_by_offset(tr.addr, tr.opcode == IOLINK_READ_REQ);
        if (rg == null)
            return;

        if (tr.opcode == IOLINK_POSTED_WRITE) begin
            // Ответа нет. RX принимает такие записи только в регистры RW.
            if (tr.size != 1 || tr.status != IOLINK_OKAY || tr.reserved != 0)
                return;
            predict_write(tr.clone_me());
        end
        else
            pending = tr.clone_me();
    endfunction

    // bus_in получает пакеты TX. Адрес и данные записи есть только в запросе.
    virtual function void write(iolink_transaction tr);
        iolink_transaction req;
        if (pending == null || tr.opcode == IOLINK_POSTED_WRITE)
            return;
        if (tr.request_id !== pending.request_id ||
            tr.opcode !== ((pending.opcode == IOLINK_READ_REQ) ? IOLINK_READ_RESP : IOLINK_WRITE_RESP))
            return;

        req = pending;
        pending = null;
        if (tr.status !== IOLINK_OKAY)
            return;

        if (tr.opcode == IOLINK_READ_RESP) begin
            req.opcode = IOLINK_READ_RESP;
            req.data = tr.data;
            super.write(req);
        end
        else
            predict_write(req);
    endfunction

    local function void predict_write(iolink_transaction req);
        uvm_reg rg = map.get_reg_by_offset(req.addr, 0);
        uvm_reg_field fields[$];
        uvm_reg_data_t old_value = rg.get_mirrored_value();
        if (req.be == 0)
            return;
        rg.get_fields(fields);
        foreach (fields[i]) begin
            if (fields[i].get_access(map) == "RW")
                continue;
            // Команды WO и флаги W1C расположены в младшем байте.
            if (req.opcode == IOLINK_POSTED_WRITE || !req.be[0])
                return;
        end

        // UVM применяет BE к полю целиком. Для 32-битных полей RW
        // восстанавливаем закрытые байты из зеркала до вызова предиктора.
        foreach (req.be[i])
            if (!req.be[i])
                req.data[8*i +: 8] = old_value[8*i +: 8];
        req.opcode = IOLINK_WRITE_RESP;
        super.write(req);
    endfunction
endclass
`endif
