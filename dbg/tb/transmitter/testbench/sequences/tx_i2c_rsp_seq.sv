`ifndef TX_I2C_RSP_SEQ
`define TX_I2C_RSP_SEQ
// Класс имитирует датчики LM75AD
class tx_i2c_rsp_seq extends tx_base_seq;
    `uvm_object_utils(tx_i2c_rsp_seq)
    `uvm_declare_p_sequencer(i2c_sequencer)

    // LM75AD updates Temp every 100 ms in normal operation.
    time temp_conversion_period = 100ms;
    int unsigned temp_hold_probability_pct = 90;
    int unsigned nack_probability_pct = 10;

    // Один код LM75AD соответствует 0,125 °C.
    localparam int TEMP_INIT_MIN_CODE = 20 * 8;
    localparam int TEMP_INIT_MAX_CODE = 35 * 8;
    localparam int TEMP_MIN_CODE = -1024;
    localparam int TEMP_MAX_CODE = 1023;
    localparam int TEMP_MAX_STEP = 4;

    typedef struct {
        int        seed;
        bit [10:0] code;
        time       conversions_generated;
    } sensor_temp_state_t;

    function new(string name = "tx_i2c_rsp_seq");
        super.new(name);
    endfunction

    function logic [15:0] sample_temp(ref sensor_temp_state_t sensor, input time conversions_completed);
        if (conversions_completed == 0)
            return 'h0;

        if (sensor.conversions_generated == 0) begin
            sensor.code = 11'($dist_uniform(sensor.seed, TEMP_INIT_MIN_CODE, TEMP_INIT_MAX_CODE));
            sensor.conversions_generated = 1;
        end

        // Учитываем преобразования, прошедшие между чтениями этого датчика.
        while (sensor.conversions_generated < conversions_completed) begin
            if ($dist_uniform(sensor.seed, 0, 99) >= temp_hold_probability_pct) begin
                int current_code = int'($signed(sensor.code));
                int min_step = -TEMP_MAX_STEP;
                int max_step = TEMP_MAX_STEP;
                int step;

                // Проверяем границы до записи результата в 11-битное поле
                // чтобы температура не скакнула с 127,875 на -128,0 или наоборот.
                if (current_code + min_step < TEMP_MIN_CODE)
                    min_step = TEMP_MIN_CODE - current_code;
                if (current_code + max_step > TEMP_MAX_CODE)
                    max_step = TEMP_MAX_CODE - current_code;

                // Равномерный выбор знакового шага с пропуском нуля.
                step = $dist_uniform(sensor.seed, min_step, max_step - 1);
                if (step >= 0)
                    step++;
                sensor.code = 11'(current_code + step);
            end
            sensor.conversions_generated++;
        end

        return {sensor.code, 5'b0};
    endfunction

    task body();
        i2c_transfer_item   transfer;
        i2c_transfer_item   temp;
        bit [7:0]           register_pointer[128];
        sensor_temp_state_t sensor_states[128];
        logic [15:0]        temp_snapshot;
        bit                 send_lsb;
        time                started_at = $time;
        time                conversions_completed;

        if (temp_hold_probability_pct > 100)
            `uvm_fatal(get_name(), "Temperature hold probability must be between 0 and 100 percent")
        if (nack_probability_pct > 100)
            `uvm_fatal(get_name(), "NACK probability must be between 0 and 100 percent")

        // Инициализируем ГСЧ в порядке адресов до первого запроса I2C.
        foreach (sensor_states[addr]) begin
            sensor_states[addr].seed = int'($urandom());
            sensor_states[addr].conversions_generated = 0;
        end

        forever begin
            p_sequencer.tr_fifo.get(temp);
            transfer = temp.clone_me();
            start_item(transfer);
            case (transfer.action)
                I2C_DRIVE_ACK: begin
                    transfer.ack = ACK;
                    if (cfg.enable_drive_nack && $urandom_range(99, 0) < nack_probability_pct)
                        transfer.ack = NACK;
                    if (transfer.ack == ACK && transfer.is_reg_addr)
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
                        temp_snapshot = sample_temp(sensor_states[transfer.addr_sensor], conversions_completed);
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
