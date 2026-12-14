`ifndef TDL_RX_SDR_INPUT
`define TDL_RX_SDR_INPUT
// Синхронизация SDR и очередь битов перед десериализатором.
module tdl_rx_sdr_input (
    input  logic       clk,
    input  logic       rst_n,
    input  logic       ch_soft_reset,
    input  logic       sdr_clk,
    input  logic       sdr_data,
    output logic       sdr_ready,

    input  logic       channel_en_next,
    input  logic       fifo_full_next,
    input  logic       sample_pending_next,
    input  logic       frame_lost_next,

    output logic       bit_valid,
    output logic       bit_data,
    input  logic       bit_ready,
    output logic [4:0] bit_level,
    output logic       bit_arrival
);
    localparam int DEPTH = 16;
    localparam int STOP_LEVEL = 8;

    (* ASYNC_REG = "TRUE" *) logic clk_meta, clk_sync, data_meta, data_sync;
    logic clk_prev, armed_q;
    logic [3:0] waddr_q, raddr_q;
    logic mem [DEPTH];
    logic push, pop, discard;
    logic [4:0] level_next;

    assign bit_arrival = rst_n && armed_q && clk_sync && !clk_prev;
    assign bit_valid   = rst_n && !ch_soft_reset && (bit_level != '0);
    assign bit_data    = mem[raddr_q];
    assign pop         = bit_valid && bit_ready;
    // Потеря границы может зависеть от текущей головы, поэтому discard не блокирует pop.
    assign discard     = ch_soft_reset || frame_lost_next;
    assign push        = bit_arrival && !discard && ((bit_level < 5'(DEPTH)) || pop);
    assign level_next  = discard ? '0 : (bit_level + 5'(push) - 5'(pop));

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            clk_meta  <= 1'b0;
            clk_sync  <= 1'b0;
            clk_prev  <= 1'b0;
            data_meta <= 1'b0;
            data_sync <= 1'b0;
            armed_q   <= 1'b0;
        end
        else begin
            clk_meta  <= sdr_clk;
            clk_sync  <= clk_meta;
            clk_prev  <= clk_sync;
            data_meta <= sdr_data;
            data_sync <= data_meta;
            armed_q   <= armed_q || channel_en_next;
        end
    end

    always_ff @(posedge clk) begin
        if (push) mem[waddr_q] <= data_sync;
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            waddr_q   <= '0;
            raddr_q   <= '0;
            bit_level <= '0;
            sdr_ready <= 1'b0;
        end
        else begin
            bit_level <= level_next;
            sdr_ready <= channel_en_next && !frame_lost_next && !fifo_full_next &&
                         !sample_pending_next && (level_next < 5'(STOP_LEVEL));
            if (discard) begin
                waddr_q <= '0;
                raddr_q <= '0;
            end
            else begin
                if (push) waddr_q <= waddr_q + 1'b1;
                if (pop)  raddr_q <= raddr_q + 1'b1;
            end
        end
    end
endmodule
`endif
