module tdl_clock_policy_test #(
    parameter int DICT_SIZE = 5
) (
    output logic done
);
    timeunit 1ns;
    timeprecision 1ps;

    localparam int INDEX_WIDTH = $clog2(DICT_SIZE);
    localparam time CLK_PERIOD = 20ns;
    localparam int RANDOM_TRANSACTIONS = 400;
    typedef logic [INDEX_WIDTH-1:0] key_t;

    logic clk = 1'b0;
    logic rst_n;
    logic clear;
    logic req_valid, req_ready, req_hit;
    logic rsp_valid, rsp_ready, rsp_admit, commit;
    key_t req_hit_key, next_free_key, rsp_key;
    logic [DICT_SIZE-1:0] valid_bits;
    logic dict_full;

    logic [DICT_SIZE-1:0] model_usage;
    int model_hand;
    int checked_transactions = 0;

    tdl_clock_policy #(
        .DICT_SIZE(DICT_SIZE)
    ) dut (
        .clk          (clk),
        .rst_n        (rst_n),
        .clear        (clear),
        .req_valid    (req_valid),
        .req_ready    (req_ready),
        .req_hit      (req_hit),
        .req_hit_key  (req_hit_key),
        .valid_bits   (valid_bits),
        .dict_full    (dict_full),
        .next_free_key(next_free_key),
        .rsp_valid    (rsp_valid),
        .rsp_ready    (rsp_ready),
        .rsp_admit    (rsp_admit),
        .rsp_key      (rsp_key),
        .commit       (commit)
    );

    always #(CLK_PERIOD / 2) clk = ~clk;

    // The testbench models the storage status seen by the policy.
    assign dict_full = &valid_bits;
    always_comb begin
        next_free_key = '0;
        for (int key = DICT_SIZE - 1; key >= 0; key--)
            if (!valid_bits[key])
                next_free_key = key_t'(key);
    end

    task automatic tick();
        @(posedge clk);
        #1ns;
    endtask

    task automatic check_metadata(input string phase);
        if (dut.usage_bit !== model_usage || dut.clock_hand !== key_t'(model_hand))
            $fatal(1, "DICT_SIZE=%0d %s: usage=%h hand=%0d, expected usage=%h hand=%0d",
                   DICT_SIZE, phase, dut.usage_bit, dut.clock_hand, model_usage, model_hand);
    endtask

    task automatic initialize();
        rst_n       = 1'b0;
        clear       = 1'b0;
        req_valid   = 1'b0;
        req_hit     = 1'b0;
        req_hit_key = '0;
        rsp_ready   = 1'b0;
        commit      = 1'b0;
        valid_bits  = '0;
        model_usage = '0;
        model_hand  = 0;

        #1ns;
        if ({req_ready, rsp_valid, rsp_admit, rsp_key} !== '0)
            $fatal(1, "DICT_SIZE=%0d handshake active during reset", DICT_SIZE);
        check_metadata("asynchronous reset");
        tick();

        rst_n = 1'b1;
        #1ns;
        if ({req_ready, rsp_valid} !== 2'b10)
            $fatal(1, "DICT_SIZE=%0d policy did not return to idle after reset", DICT_SIZE);
    endtask

    task automatic send_request(input bit hit, input key_t hit_key);
        if ({req_ready, rsp_valid} !== 2'b10)
            $fatal(1, "DICT_SIZE=%0d policy unavailable before request", DICT_SIZE);

        req_hit     = hit;
        req_hit_key = hit_key;
        req_valid   = 1'b1;
        tick();
        req_valid   = 1'b0;
        // Payload may change after acceptance, even while the policy is busy.
        req_hit     = !hit;
        req_hit_key = key_t'(DICT_SIZE - 1) ^ hit_key;

        if (req_ready !== 1'b0)
            $fatal(1, "DICT_SIZE=%0d policy ready with a request outstanding", DICT_SIZE);
        if (rsp_valid !== (hit || !dict_full))
            $fatal(1, "DICT_SIZE=%0d unexpected initial response timing", DICT_SIZE);
        if (dut.clear_mask !== '0)
            $fatal(1, "DICT_SIZE=%0d previous scan mask retained", DICT_SIZE);
        check_metadata("request acceptance");
    endtask

    task automatic wait_for_response();
        logic [DICT_SIZE-1:0] expected_mask;
        int candidate;
        if (rsp_valid === 1'b1) return; // Hit or free insertion.
        expected_mask = '0;
        for (int step = 0; step <= DICT_SIZE; step++) begin
            candidate = (model_hand + step) % DICT_SIZE;
            if (dut.candidate_key !== key_t'(candidate))
                $fatal(1, "DICT_SIZE=%0d scan step %0d: candidate=%0d expected=%0d",
                       DICT_SIZE, step, dut.candidate_key, candidate);
            tick();
            check_metadata("scan");
            if (!model_usage[candidate] || step == DICT_SIZE) begin
                if ({req_ready, rsp_valid} !== 2'b01 || dut.clear_mask !== expected_mask)
                    $fatal(1, "DICT_SIZE=%0d wrong scan completion at cycle %0d", DICT_SIZE, step+1);
                return;
            end
            expected_mask[candidate] = 1'b1;
            if ({req_ready, rsp_valid} !== 2'b00 || dut.clear_mask !== expected_mask)
                $fatal(1, "DICT_SIZE=%0d scan step %0d: mask=%h expected=%h or early response",
                       DICT_SIZE, step, dut.clear_mask, expected_mask);
        end
    endtask

    task automatic check_response(input bit admit, input key_t key);
        if ({req_ready, rsp_valid} !== 2'b01 || rsp_admit !== admit || rsp_key !== key)
            $fatal(1, "DICT_SIZE=%0d response ready=%b valid=%b admit=%b key=%0d, expected admit=%b key=%0d",
                   DICT_SIZE, req_ready, rsp_valid, rsp_admit, rsp_key, admit, key);
        check_metadata("response before commit");
    endtask

    task automatic check_wait_for_commit();
        if ({req_ready, rsp_valid} !== 2'b00)
            $fatal(1, "DICT_SIZE=%0d unexpected handshake while waiting for commit", DICT_SIZE);
        check_metadata("waiting for commit");
    endtask

    task automatic accept_response();
        rsp_ready = 1'b1;
        tick();
        rsp_ready = 1'b0;
        check_wait_for_commit();
    endtask

    task automatic transact(
        input bit hit,
        input key_t hit_key,
        input int response_stall = 0,
        input int commit_stall = 0
    );
        logic [DICT_SIZE-1:0] next_usage;
        int next_hand;
        int selected_key;
        key_t expected_key;

        // Compute the complete next state in software order, independent of scan timing.
        next_usage = model_usage;
        next_hand = model_hand;
        if (hit) begin
            selected_key = int'(hit_key);
        end else if (!dict_full) begin
            selected_key = int'(next_free_key);
        end else begin
            selected_key = model_hand;
            while (next_usage[selected_key]) begin
                next_usage[selected_key] = 1'b0;
                selected_key = (selected_key + 1) % DICT_SIZE;
            end
            next_hand = (selected_key + 1) % DICT_SIZE;
        end
        next_usage[selected_key] = 1'b1;
        expected_key = hit ? '0 : key_t'(selected_key);

        send_request(hit, hit_key);
        wait_for_response();
        check_response(!hit, expected_key);
        repeat (response_stall) begin
            tick();
            check_response(!hit, expected_key);
        end
        accept_response();
        repeat (commit_stall) begin
            tick();
            check_wait_for_commit();
        end

        commit = 1'b1;
        tick();
        commit = 1'b0;
        if (!hit)
            valid_bits[selected_key] = 1'b1;
        model_usage = next_usage;
        model_hand = next_hand;
        check_metadata("commit");
        if ({req_ready, rsp_valid} !== 2'b10)
            $fatal(1, "DICT_SIZE=%0d policy did not return to idle after commit", DICT_SIZE);
        checked_transactions++;
        #1ns; // Let dict_full and next_free_key settle before the next request.
    endtask

    task automatic fill_dictionary();
        repeat (DICT_SIZE)
            transact(1'b0, '0);
    endtask

    // Reach hand=1 and usage='1 through real transactions, without forcing the DUT.
    task automatic prepare_full_sweep();
        fill_dictionary();
        transact(0, '0);
        for (int row = 1; row < DICT_SIZE; row++)
            transact(1, key_t'(row));
        if (dut.clock_hand !== key_t'(1) || dut.usage_bit !== '1)
            $fatal(1, "DICT_SIZE=%0d incorrect initial state for full sweep", DICT_SIZE);
    endtask

    task automatic clear_policy(input string phase);
        if (dut.state.name() != phase)
            $fatal(1, "DICT_SIZE=%0d expected %s before clear, got %s", DICT_SIZE, phase, dut.state.name());
        @(negedge clk);
        clear     = 1'b1;
        req_valid = 1'b1;
        req_hit   = 1'b0;
        rsp_ready = 1'b1;
        commit    = 1'b1;
        #1ns;
        if ({req_ready, rsp_valid, rsp_admit, rsp_key} !== '0)
            $fatal(1, "DICT_SIZE=%0d %s: interface active during clear", DICT_SIZE, phase);
        check_metadata("before synchronous clear edge");
        tick();
        valid_bits  = '0; // Dictionary flush coincides with policy clear.
        model_usage = '0;
        model_hand  = 0;
        check_metadata("clear");
        if (dut.state.name() != "ST_IDLE" ||
            {dut.clear_mask, dut.candidate_key, dut.insert_pending, dut.replace_pending,
             req_ready, rsp_valid, rsp_admit, rsp_key} !== '0)
            $fatal(1, "DICT_SIZE=%0d %s: pending decision retained after clear", DICT_SIZE, phase);

        @(negedge clk);
        clear     = 1'b0;
        req_valid = 1'b0;
        rsp_ready = 1'b0;
        commit    = 1'b0;
        #1ns;
        if ({req_ready, rsp_valid} !== 2'b10)
            $fatal(1, "DICT_SIZE=%0d %s: not ready after clear", DICT_SIZE, phase);
        tick();
        if ({req_ready, rsp_valid} !== 2'b10)
            $fatal(1, "DICT_SIZE=%0d %s: stale response after clear", DICT_SIZE, phase);
        check_metadata("after clear");
    endtask

    task automatic test_clear();
        transact(0, '0);
        clear_policy("ST_IDLE");

        // For three rows this is the N+3 cancellation from the specification.
        prepare_full_sweep();
        send_request(0, '0);
        repeat (DICT_SIZE - 1) begin
            tick();
            check_metadata("interrupted sweep");
        end
        if (dut.candidate_key !== '0 || dut.clear_mask !== { {DICT_SIZE-1{1'b1}}, 1'b0 })
            $fatal(1, "DICT_SIZE=%0d incorrect wrap before clear", DICT_SIZE);
        clear_policy("ST_SCAN");

        transact(0, '0);
        send_request(0, '0);
        tick();
        check_response(1, key_t'(1));
        clear_policy("ST_RESPONSE");

        // Cancel a prepared replacement exactly when commit would move the hand.
        prepare_full_sweep();
        send_request(0, '0);
        wait_for_response();
        check_response(1, key_t'(1));
        accept_response();
        clear_policy("ST_WAIT_COMMIT");

        // Repeat the same sweep without cancellation. At N+6 only row 1 is marked.
        prepare_full_sweep();
        transact(0, '0);
        if (dut.usage_bit !== (DICT_SIZE'(1) << 1) || dut.clock_hand !== key_t'(2 % DICT_SIZE))
            $fatal(1, "DICT_SIZE=%0d incorrect full sweep commit", DICT_SIZE);
        send_request(1, '0);
        check_response(0, '0);
        accept_response();
        clear_policy("ST_WAIT_COMMIT");
    endtask

    task automatic test_reset_in_flight();
        fill_dictionary();
        // Start clearing usage bits, then reset while the full scan is underway.
        send_request(1'b0, '0);
        tick();
        if ({req_ready, rsp_valid} !== 2'b00)
            $fatal(1, "DICT_SIZE=%0d scan ended before reset test", DICT_SIZE);
        check_metadata("scan before reset");
        initialize();

        send_request(1'b0, '0);
        tick();
        check_response(1'b1, '0);
        initialize();

        send_request(1'b0, '0);
        check_response(1'b1, '0);
        accept_response();
        initialize();
    endtask

    task automatic test_replacement();
        fill_dictionary();
        // All usage bits are set. The miss must complete a full sweep.
        transact(1'b0, '0, 3, 4);
        // A hit at the next candidate gives that row a second chance.
        transact(1'b1, key_t'(1), 2, 3);
        repeat (DICT_SIZE + 1)
            transact(1'b0, '0);
    endtask

    task automatic test_random_operations();
        repeat (RANDOM_TRANSACTIONS)
            transact(bit'($urandom_range(1, 0)), key_t'($urandom_range(DICT_SIZE - 1, 0)),
                     int'($urandom_range(4, 0)), int'($urandom_range(4, 0)));
    endtask

    initial begin
        done = 1'b0;
        initialize();
        test_reset_in_flight();
        test_clear();
        test_replacement();
        test_random_operations();
        $display("PASS DICT_SIZE=%0d (%0d committed transactions)", DICT_SIZE, checked_transactions);
        done = 1'b1;
    end
endmodule

module tdl_clock_policy_tb_top;
    timeunit 1ns;
    timeprecision 1ps;

    logic [4:0] done;
    bit test_passed = 1'b0;

    tdl_clock_policy_test #(.DICT_SIZE(2))   test_size_2   (.done(done[0]));
    tdl_clock_policy_test #(.DICT_SIZE(5))   test_size_5   (.done(done[1]));
    tdl_clock_policy_test #(.DICT_SIZE(255)) test_size_255 (.done(done[2]));
    tdl_clock_policy_test #(.DICT_SIZE(256)) test_size_256 (.done(done[3]));
    tdl_clock_policy_test #(.DICT_SIZE(3))   test_size_3   (.done(done[4]));

    initial begin
        wait (&done);
        test_passed = 1'b1;
        $display("All Clock policy tests passed.");
        $finish;
    end

    initial begin
        #1ms;
        $fatal(1, "Clock policy test timed out. Done mask=%b", done);
    end
endmodule
