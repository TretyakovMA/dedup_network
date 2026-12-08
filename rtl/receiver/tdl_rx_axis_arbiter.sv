`ifndef TDL_RX_AXIS_ARBITER
`define TDL_RX_AXIS_ARBITER
// Объединяет канальные FWFT FIFO в один поток AXI-Stream.
module tdl_rx_axis_arbiter #(
    parameter int NUM_CHANNELS = 4,
    parameter int DATA_WIDTH   = 32
) (
    input  logic                                    clk,
    input  logic                                    rst_n,

    input  logic [NUM_CHANNELS-1:0]                 channel_en,
    input  logic [NUM_CHANNELS-1:0]                 fifo_valid,
    input  wire  [NUM_CHANNELS-1:0][DATA_WIDTH-1:0] fifo_data,
    input  wire  [NUM_CHANNELS-1:0][7:0]            channel_tid,
    output logic [NUM_CHANNELS-1:0]                 fifo_pop,

    output logic [DATA_WIDTH-1:0]                   m_axis_out_tdata,
    output logic [7:0]                              m_axis_out_tid,
    output logic                                    m_axis_out_tvalid,
    input  logic                                    m_axis_out_tready,
    output logic                                    m_axis_out_tlast
);

    localparam int INDEX_WIDTH = (NUM_CHANNELS > 1) ? $clog2(NUM_CHANNELS) : 1;
    typedef logic [INDEX_WIDTH-1:0] channel_index_t;
    localparam channel_index_t LAST_CHANNEL = channel_index_t'(NUM_CHANNELS - 1);

    channel_index_t priority_q;
    channel_index_t candidate;
    logic           candidate_valid;
    channel_index_t selected;

    logic                  held_valid_q;
    channel_index_t        held_index_q;
    logic [DATA_WIDTH-1:0] held_data_q;
    logic [7:0]            held_tid_q;
    logic                  transfer;

    function automatic channel_index_t next_channel(input channel_index_t index);
        return (index == LAST_CHANNEL) ? '0 : index + 1'b1;
    endfunction

    always_comb begin : choose_channel
        channel_index_t index;

        candidate       = '0;
        candidate_valid = 1'b0;
        index           = priority_q;
        for (int offset = 0; offset < NUM_CHANNELS; offset++) begin
            if (channel_en[index] && fifo_valid[index]) begin
                candidate       = index;
                candidate_valid = 1'b1;
                break;
            end
            index = next_channel(index);
        end
    end

    assign selected          = held_valid_q ? held_index_q : candidate;
    assign m_axis_out_tvalid = rst_n && (held_valid_q || candidate_valid);
    assign m_axis_out_tdata  = held_valid_q ? held_data_q : fifo_data[candidate];
    assign m_axis_out_tid    = held_valid_q ? held_tid_q : channel_tid[candidate];
    assign m_axis_out_tlast  = 1'b0;
    assign transfer          = m_axis_out_tvalid && m_axis_out_tready;

    always_comb begin
        fifo_pop = '0;
        if (transfer) begin
            fifo_pop[selected] = 1'b1;
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            priority_q   <= '0;
            held_valid_q <= 1'b0;
            held_index_q <= '0;
            held_data_q  <= '0;
            held_tid_q   <= '0;
        end
        else if (transfer) begin
            priority_q   <= next_channel(selected);
            held_valid_q <= 1'b0;
        end
        else if (!held_valid_q && candidate_valid) begin
            // Сохраняем выставленное слово и TID на первом такте остановки AXI.
            held_valid_q <= 1'b1;
            held_index_q <= candidate;
            held_data_q  <= fifo_data[candidate];
            held_tid_q   <= channel_tid[candidate];
        end
    end

`ifndef SYNTHESIS
    initial begin
        assert ((NUM_CHANNELS >= 1) && (NUM_CHANNELS <= 4))
            else $error("tdl_rx_axis_arbiter requires 1 <= NUM_CHANNELS <= 4");
        assert (DATA_WIDTH > 0)
            else $error("tdl_rx_axis_arbiter requires DATA_WIDTH > 0");
    end
`endif

endmodule
`endif
