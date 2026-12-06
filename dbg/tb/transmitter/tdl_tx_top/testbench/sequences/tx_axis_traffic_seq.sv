`ifndef TX_AXIS_TRAFFIC_SEQ
`define TX_AXIS_TRAFFIC_SEQ
class tx_axis_traffic_seq extends tx_base_seq;
    `uvm_object_utils(tx_axis_traffic_seq)

    int unsigned words_per_burst            = 10;
    int unsigned num_bursts                 = 10;
    int unsigned inter_word_gap_clk_cycles  = 4;
    int unsigned inter_burst_gap_sdr_cycles = 200;
    bit          wait_idle_between_bursts   = 1;
    int unsigned payloads_size              = 16;
    int unsigned payload_pick_pct           = 0; // 0..100 per word
    bit [31:0]   payloads[];

    function new(string name = "tx_axis_traffic_seq");
        super.new(name);
    endfunction: new

    virtual task pre_body();
        super.pre_body();

        if (payloads_size == 0 || payload_pick_pct > 100)
            `uvm_fatal(get_name(), $sformatf(
                "Invalid payload configuration: payloads_size=%0d (must be > 0), payload_pick_pct=%0d (must be 0..100)",
                payloads_size, payload_pick_pct))

        payloads = new[payloads_size];
        foreach (payloads[i]) begin
            payloads[i] = $urandom();
        end
    endtask: pre_body

    function bit [31:0] get_next_word();
        if ($urandom_range(99) < payload_pick_pct)
            return payloads[$urandom_range(payloads.size() - 1, 0)];
        else
            return $urandom();
    endfunction: get_next_word

    task send_burst();
        axis_transaction axis_item;

        for (int unsigned word_index = 0; word_index < words_per_burst; word_index++) begin
            if (word_index > 0 && inter_word_gap_clk_cycles != 0) begin
                #(inter_word_gap_clk_cycles * cfg.get_clk_period());
            end

            axis_item = axis_transaction::type_id::create("axis_item");
            start_item(axis_item);
            axis_item.data = get_next_word();
            finish_item(axis_item);
        end
    endtask: send_burst

    task body();
        if (num_bursts == 0 || words_per_burst == 0)
            `uvm_fatal(get_name(), "AXIS traffic requires at least one burst and one word")

        for (int unsigned burst = 0; burst < num_bursts; burst++) begin
            send_burst();

            if (wait_idle_between_bursts) begin
                wait_for_idle();
            end

            // Ожидание между пакетами в SDR
            #(inter_burst_gap_sdr_cycles * cfg.get_sdr_period());
        end
        // В конце последовательности дожидаемся idle в любом случае
        if(!wait_idle_between_bursts) begin
            wait_for_idle();
        end
    endtask: body
endclass
`endif
