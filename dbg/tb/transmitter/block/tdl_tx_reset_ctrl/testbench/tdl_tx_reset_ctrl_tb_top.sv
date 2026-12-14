module tdl_tx_reset_ctrl_tb_top;
    timeunit 1ns;
    timeprecision 1ps;

    // Порядок битов совпадает с outputs ниже. Проверяем и уровни, и длительность импульсов.
    typedef enum logic [5:0] {
        IDLE     = 6'b000000,
        DRAIN    = 6'b110000,
        FORCE_TX = 6'b101100,
        HOLD_SDR = 6'b100100,
        CLEAR_TX = 6'b100110,
        WAIT_MEM = 6'b100000,
        DONE     = 6'b100001
    } action_t;

    // Два запроса от SPI. Независимая очистка статистики не входит в интерфейс.
    localparam logic [1:0] NONE = 2'b00, SOFT = 2'b01, FORCE = 2'b10, BOTH = 2'b11;
    localparam logic [5:0] SDR_HIGH = 6'b000010, I2C = 6'b000001, SERIAL = 6'b000100;

    bit clk, rst_n, test_passed;
    logic soft_req, force_req;
    logic controller_busy, policy_busy, sdr_desc_valid, serializer_busy, sdr_clk, i2c_busy;
    logic mem_init_done;
    logic block_new, drain_en, force_accept, cancel_tx, datapath_clear, reset_done;
    wire [5:0] outputs = {block_new, drain_en, force_accept, cancel_tx, datapath_clear, reset_done};

    bit use_policy, request;
    logic injected_busy, injected_init;
    logic actual_busy, actual_init, ready, response;
    logic [31:0] cfg;
    assign policy_busy = use_policy ? actual_busy : injected_busy;
    assign mem_init_done = use_policy ? actual_init : injected_init;

    always #10ns clk = !clk;
    tdl_tx_reset_ctrl dut (.*);

    // Связка с реальными BF и CMS. Ответ Clock удерживаем до отмены через FORCE.
    tdl_tx_policy #(.DICT_SIZE(4)) policy (
        .clk(clk), .rst_n(rst_n), .clear(datapath_clear),
        .policy_cfg(cfg), .policy_req_cfg(cfg),
        .policy_req_valid(request), .policy_req_ready(ready),
        .policy_word(32'h0000_10c8), .policy_hit(1'b0), .policy_hit_key(2'd0),
        .valid_bits(4'd0), .dict_full(1'b0), .next_free_key(2'd0),
        .policy_rsp_valid(response), .policy_rsp_ready(1'b0), .policy_commit(1'b0),
        .policy_admit(), .policy_key(), .policy_bf_filtered(), .aging_done(),
        .policy_busy(actual_busy), .mem_init_done(actual_init)
    );

    task automatic drive(input logic [1:0] cmd, input logic [5:0] busy, input logic initialized);
        {force_req, soft_req} = cmd;
        {controller_busy, injected_busy, sdr_desc_valid, serializer_busy, sdr_clk, i2c_busy} = busy;
        injected_init = initialized;
    endtask

    task automatic check_outputs(input action_t expected);
        #1ns;
        if (outputs !== expected)
            $fatal(1, "t=%0t cmd=%b busy=%b init=%b expected %s (%b), got %b",
                   $time, {force_req, soft_req},
                   {controller_busy, policy_busy, sdr_desc_valid, serializer_busy, sdr_clk, i2c_busy},
                   mem_init_done, expected.name(), expected, outputs);
    endtask

    // Выходы проверяются до фронта, на котором их используют остальные модули.
    task automatic step(input logic [1:0] cmd, input logic [5:0] busy,
                        input logic initialized, input action_t expected);
        @(negedge clk);
        drive(cmd, busy, initialized);
        check_outputs(expected);
        @(posedge clk);
        #1ns;
    endtask

    task automatic hard_reset();
        @(negedge clk);
        rst_n = 1'b0;
        drive(BOTH, '1, 1);
        check_outputs(IDLE);
        @(posedge clk);
        #1ns;
        drive(NONE, '0, 0);
        rst_n = 1'b1;
        check_outputs(IDLE);
    endtask

    // При нулевых входах четыре комбинации выходов однозначно различают состояния.
    // Достигаем каждого состояния через порты, без чтения или подмены регистров DUT.
    task automatic enter_phase(input action_t phase);
        hard_reset();
        case (phase)
            IDLE: ;
            DRAIN: step(SOFT, '0, 1, DRAIN);
            CLEAR_TX: step(FORCE, '0, 1, FORCE_TX);
            WAIT_MEM: begin
                step(FORCE, '0, 1, FORCE_TX);
                step(NONE, '0, 1, CLEAR_TX);
            end
            default: $fatal(1, "Invalid phase");
        endcase
        drive(NONE, '0, 0);
        check_outputs(phase);
    endtask

    task automatic check_transitions();
        action_t phases [4] = '{IDLE, DRAIN, CLEAR_TX, WAIT_MEM};
        action_t expected, following;
        logic [1:0] cmd;
        logic [5:0] busy;
        logic initialized;
        foreach (phases[p]) begin
            for (int vector = 0; vector < 512; vector++) begin
                enter_phase(phases[p]);
                {cmd, busy, initialized} = 9'(vector);
                case (phases[p])
                    IDLE: begin
                        case (cmd)
                            NONE:  begin expected = IDLE;     following = IDLE;     end
                            SOFT:  begin expected = DRAIN;    following = DRAIN;    end
                            FORCE, BOTH: begin expected = FORCE_TX; following = CLEAR_TX; end
                        endcase
                    end
                    DRAIN: begin
                        expected = cmd[1] ? FORCE_TX : DRAIN;
                        following = (cmd[1] || busy == 0) ? CLEAR_TX : DRAIN;
                    end
                    CLEAR_TX: begin
                        expected = (busy & SDR_HIGH) != 0 ? HOLD_SDR : CLEAR_TX;
                        following = expected == HOLD_SDR ? CLEAR_TX : WAIT_MEM;
                    end
                    WAIT_MEM: begin
                        expected = (initialized && !(busy & I2C)) ? DONE : WAIT_MEM;
                        following = expected == DONE ? IDLE : WAIT_MEM;
                    end
                    default: $fatal(1, "Invalid phase");
                endcase
                step(cmd, busy, initialized, expected);
                drive(NONE, '0, 0);
                check_outputs(following);
            end
        end
        $display("PASS all 2048 state/input combinations and transitions");
    endtask

    task automatic check_sequences();
        hard_reset();
        step(SOFT, '1, 1, DRAIN);
        // Пауза при занятом сериализаторе не превращает штатный сброс в FORCE.
        repeat (4096) step(NONE, SERIAL, 1, DRAIN);
        step(SOFT, SDR_HIGH | I2C, 1, DRAIN);
        step(NONE, I2C, 1, DRAIN);
        step(NONE, '0, 1, DRAIN);
        step(BOTH, '0, 1, CLEAR_TX);
        repeat (8) step(BOTH, '0, 0, WAIT_MEM);
        step(BOTH, '0, 1, DONE);
        step(NONE, '0, 1, IDLE);

        // FORCE во время высокой фазы, повторные команды вплоть до выхода.
        step(BOTH, '1, 1, FORCE_TX);
        repeat (17) step(FORCE, '1, 1, HOLD_SDR);
        step(FORCE, ~SDR_HIGH, 1, CLEAR_TX);
        step(SOFT, I2C, 0, WAIT_MEM);
        step(NONE, I2C, 1, WAIT_MEM);
        step(FORCE, '0, 1, DONE);
        step(NONE, '0, 1, IDLE);
        $display("PASS long drain, SDR fall, repeated requests and delayed I2C");
    endtask

    task automatic check_policy();
        use_policy = 1'b1;
        cfg = 32'h0000_0002; // Clock
        hard_reset();
        repeat (256) step(NONE, '0, 0, IDLE);
        if ({actual_init, ready} !== 2'b11) $fatal(1, "Initial memory/Clock readiness");

        request = 1'b1;
        step(NONE, '0, 0, IDLE);
        request = 1'b0;
        if ({actual_busy, response} !== 2'b11) $fatal(1, "Missing pending Clock response");
        step(SOFT, '0, 0, DRAIN);
        repeat (4) step(NONE, '0, 0, DRAIN);
        step(FORCE, I2C, 0, FORCE_TX);
        step(NONE, I2C, 0, CLEAR_TX);
        if ({actual_busy, response, actual_init} !== '0)
            $fatal(1, "Clock response or memory readiness survived clear");

        cfg = 32'h0000_0401; // SLRU, N_prob == DICT_SIZE
        for (int cycle = 1; cycle <= 256; cycle++) begin
            step(NONE, I2C, 0, WAIT_MEM);
            if ({actual_init, ready, actual_busy} !== {cycle == 256, 2'b00})
                $fatal(1, "Unexpected policy status on init cycle %0d", cycle);
        end
        repeat (3) step(NONE, I2C, 0, WAIT_MEM);
        step(BOTH, '0, 0, DONE);
        step(NONE, '0, 0, IDLE);

        // При свободном I2C завершение определяется только реальной готовностью памяти.
        step(SOFT, '0, 0, DRAIN);
        step(NONE, '0, 0, DRAIN);
        step(NONE, '0, 0, CLEAR_TX);
        repeat (256) step(NONE, '0, 0, WAIT_MEM);
        step(NONE, '0, 0, DONE);
        step(NONE, '0, 0, IDLE);
        $display("PASS policy cancellation, 256-cycle BF/CMS initialization and invalid SLRU quota");
    endtask

    initial begin
        cfg = '0;
        check_transitions();
        check_sequences();
        check_policy();
        test_passed = 1'b1;
        $display("All TX reset controller tests passed.");
        $finish;
    end

    initial begin
        #1ms;
        $fatal(1, "TX reset controller test timed out");
    end
endmodule
