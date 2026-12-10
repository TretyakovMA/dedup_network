`ifndef TX_I2C_RSP_SEQ
`define TX_I2C_RSP_SEQ
// Класс имитирует датчики LM75AD
class tx_i2c_rsp_seq extends tx_base_seq;
    `uvm_object_utils(tx_i2c_rsp_seq)
    `uvm_declare_p_sequencer(i2c_sequencer)

    // LM75AD updates Temp every 100 ms in normal operation.
    time temp_conversion_period = 100ms;

    function new(string name = "tx_i2c_rsp_seq");
        super.new(name);
    endfunction

    task body();
        i2c_transfer_item transfer;
        i2c_transfer_item temp;
        bit [7:0] register_pointer[128];
        bit [10:0] temp_codes[4] = '{11'd200, 11'd201, 11'd202, 11'd201};
        logic [15:0] temp_snapshot;
        bit send_lsb;
        time started_at = $time;
        time conversions_completed;

        forever begin
            p_sequencer.tr_fifo.get(temp);
            transfer = temp.clone_me();
            start_item(transfer);
            case (transfer.action)
                I2C_DRIVE_ACK: begin
                    transfer.ack = ACK;
                    if (transfer.is_reg_addr)
                        register_pointer[transfer.addr_sensor] = transfer.data;
                    send_lsb = 0;
                end
                I2C_DRIVE_DATA: begin
                    if (register_pointer[transfer.addr_sensor] != 8'h00)
                        `uvm_fatal(get_name(), $sformatf("Unsupported register 0x%02h at sensor 0x%02h",
                            register_pointer[transfer.addr_sensor], transfer.addr_sensor))

                    // Снимок Temp остаётся общим для обоих байтов текущего чтения.
                    if (!send_lsb) begin
                        conversions_completed = ($time - started_at) / temp_conversion_period;
                        temp_snapshot = 'x;
                        if (conversions_completed != 0)
                            temp_snapshot = {temp_codes[(conversions_completed - 1) % $size(temp_codes)], 5'b0};
                    end
                    transfer.data = send_lsb ? temp_snapshot[7:0] : temp_snapshot[15:8];
                    send_lsb = 1;
                end
                default: `uvm_fatal(get_name(), "Unknown I2C response action")
            endcase
            finish_item(transfer);
        end
    endtask
endclass
`endif
