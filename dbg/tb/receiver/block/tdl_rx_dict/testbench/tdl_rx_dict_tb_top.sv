`timescale 1ns/1ns

module tdl_rx_dict_test #(
    parameter int DICT_SIZE    = 256,
    parameter int SAMPLE_WIDTH = 13
) (
    output logic done
);

    typedef logic [SAMPLE_WIDTH-1:0] sample_t;
    localparam logic [7:0] LAST_KEY = 8'(DICT_SIZE - 1);

    logic clk = 1'b0;
    logic rst_n = 1'b1;
    logic clear = 1'b0;
    logic wr_en = 1'b0;
    logic [7:0] wr_key = '0;
    sample_t wr_data = '0;
    logic rd_en = 1'b0;
    logic [7:0] rd_key = '0;
    logic rd_valid;
    logic rd_entry_valid;
    sample_t rd_data;
    logic [8:0] valid_entries;

    logic [DICT_SIZE-1:0] expected_entries;
    sample_t expected_words [DICT_SIZE];
    logic expected_rd_valid;
    logic expected_rd_entry_valid;
    sample_t expected_rd_data;

    always #10 clk = ~clk;

    tdl_rx_dict #(.DICT_SIZE(DICT_SIZE), .SAMPLE_WIDTH(SAMPLE_WIDTH)) dut (
        .clk             (clk),
        .rst_n           (rst_n),
        .clear           (clear),
        .wr_en           (wr_en),
        .wr_key          (wr_key),
        .wr_data         (wr_data),
        .rd_en           (rd_en),
        .rd_key          (rd_key),
        .rd_valid        (rd_valid),
        .rd_entry_valid  (rd_entry_valid),
        .rd_data         (rd_data),
        .valid_entries   (valid_entries)
    );

    task automatic check_outputs(input string phase);
        int expected_count;

        expected_count = $countones(expected_entries);
        if (valid_entries !== 9'(expected_count))
            $fatal(1, "DICT_SIZE=%0d %s: valid_entries=%0d, expected %0d",
                   DICT_SIZE, phase, valid_entries, expected_count);
        if ({rd_valid, rd_entry_valid} !== {expected_rd_valid, expected_rd_entry_valid})
            $fatal(1, "DICT_SIZE=%0d %s: rd_valid/rd_entry_valid=%b/%b, expected %b/%b",
                   DICT_SIZE, phase, rd_valid, rd_entry_valid, expected_rd_valid, expected_rd_entry_valid);
        if (expected_rd_entry_valid && (rd_data !== expected_rd_data))
            $fatal(1, "DICT_SIZE=%0d %s: rd_data=%h, expected %h",
                   DICT_SIZE, phase, rd_data, expected_rd_data);
    endtask

    task automatic drive_cycle(
        input logic       do_write,
        input logic [7:0] write_key,
        input sample_t    write_data,
        input logic       do_read,
        input logic [7:0] read_key,
        input logic       do_clear = 1'b0
    );
        @(negedge clk);
        wr_en   = do_write;
        wr_key  = write_key;
        wr_data = write_data;
        rd_en   = do_read;
        rd_key  = read_key;
        clear   = do_clear;
        #1;
        check_outputs("before clk");

        @(posedge clk);
        expected_rd_valid = !do_clear && do_read && (int'(read_key) < DICT_SIZE);
        expected_rd_entry_valid = 1'b0;
        if (expected_rd_valid) begin
            expected_rd_entry_valid = expected_entries[read_key];
            expected_rd_data = expected_words[read_key];
        end
        if (do_clear) begin
            expected_entries = '0;
        end
        else if (do_write && (int'(write_key) < DICT_SIZE)) begin
            expected_entries[write_key] = 1'b1;
            expected_words[write_key]   = write_data;
        end
        #1;
        check_outputs($sformatf("after clk (clear=%b, wr=%b key=%02h, rd=%b key=%02h)",
                                do_clear, do_write, write_key, do_read, read_key));
    endtask

    task automatic reset_dict;
        @(negedge clk);
        rst_n = 1'b0;
        expected_entries        = '0;
        expected_rd_valid       = 1'b0;
        expected_rd_entry_valid = 1'b0;
        #1;
        check_outputs("asynchronous reset");
        @(posedge clk);
        #1;
        check_outputs("clk during reset");
        @(negedge clk);
        wr_en = 1'b0;
        rd_en = 1'b0;
        clear = 1'b0;
        rst_n = 1'b1;
    endtask

    initial begin
        done = 1'b0;
        reset_dict();

        // Пустая строка даёт ответ без валидного слова, включая чтение в такт первой записи.
        drive_cycle(1'b0, '0, '0, 1'b1, 8'h00);
        drive_cycle(1'b1, 8'h00, sample_t'(32'hA1_B2_D0_C8), 1'b1, 8'h00);
        drive_cycle(1'b1, LAST_KEY, sample_t'(32'hFF_00_80_01), 1'b1, 8'h00);
        drive_cycle(1'b0, '0, '0, 1'b1, LAST_KEY);
        drive_cycle(1'b1, 8'h00, sample_t'(32'hFE_DC_BA_98), 1'b1, 8'h00);
        drive_cycle(1'b0, '0, '0, 1'b1, 8'h00);
        drive_cycle(1'b0, '0, '0, 1'b0, '0);

        // Заполняем словарь, затем перезаписываем все строки с неизменным счётчиком.
        for (int pass = 0; pass < 2; pass++) begin
            for (int i = 0; i < DICT_SIZE; i++) begin
                drive_cycle(1'b1, 8'(i), sample_t'(32'hA500_0A00 ^ (i << 16) ^ (pass << 12) ^ i),
                            1'b0, '0);
            end
        end

        // Ключ 08 при размере 5 совпадает со строкой 0 после сужения индекса.
        // Перебираем все недопустимые ключи, затем сверяем все строки словаря.
        for (int i = DICT_SIZE; i < 256; i++) begin
            drive_cycle(1'b1, 8'(i), sample_t'(32'hDE_AD_BE_EF), 1'b1, 8'(i));
        end
        for (int i = DICT_SIZE - 1; i >= 0; i--) begin
            drive_cycle(1'b0, '0, '0, 1'b1, 8'(i));
        end

        // Очистка отменяет активный ответ, запрос нового чтения и запись.
        drive_cycle(1'b1, LAST_KEY, sample_t'(32'h12_34_56_78), 1'b1, 8'h00, 1'b1);
        for (int i = 0; i < DICT_SIZE; i++) begin
            drive_cycle(1'b0, '0, '0, 1'b1, 8'(i));
        end

        // Восстановление строки после инвалидации и проверка аппаратного сброса.
        drive_cycle(1'b1, LAST_KEY, sample_t'(32'h89_AB_D0_C8), 1'b0, '0);
        drive_cycle(1'b0, '0, '0, 1'b1, LAST_KEY);
        reset_dict();
        drive_cycle(1'b0, '0, '0, 1'b1, LAST_KEY);
        drive_cycle(1'b0, '0, '0, 1'b0, '0);

        done = 1'b1;
    end
endmodule

module tdl_rx_dict_tb_top;
    logic [256:2] done;
    logic legacy_done;

    for (genvar size = 2; size <= 256; size++) begin : gen_size
        tdl_rx_dict_test #(.DICT_SIZE(size)) test_size (.done(done[size]));
    end
    tdl_rx_dict_test #(.DICT_SIZE(5), .SAMPLE_WIDTH(32)) test_legacy (.done(legacy_done));

    initial begin
        wait ((&done) && legacy_done);
        $display("All RX dictionary tests passed (DICT_SIZE=2..256, plus legacy 32-bit words).");
        $finish;
    end

    initial begin
        #100000;
        $fatal(1, "RX dictionary test timed out");
    end
endmodule
