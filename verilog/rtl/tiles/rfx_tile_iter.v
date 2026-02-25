// SPDX-License-Identifier: Apache-2.0
// RFX-1 ITER Tile — Multi-cycle division, barrel-shift divide, and reciprocal
`default_nettype none
`include "rfx_pkg.v"

module rfx_tile_iter (
    input  wire        clk,
    input  wire        rst_n,
    // Data
    input  wire [31:0] data_a,
    input  wire [31:0] data_b,
    input  wire        start,
    output reg  [31:0] result,
    output reg  [31:0] remainder,
    output reg         busy,
    output reg         done,
    // Config
    input  wire [2:0]  cfg_mode,
    input  wire [31:0] cfg_const,
    input  wire [4:0]  cfg_shift_amt,
    input  wire        cfg_mod_out,
    input  wire        tile_en
);

    // FSM state
    reg [1:0] state;

    // Division working registers
    reg [31:0] divisor_lat;   // latched absolute divisor
    reg [4:0]  cycle_cnt;
    reg        sign_q;        // sign of quotient
    reg        sign_r;        // sign of remainder
    reg        div_by_zero;
    reg        use_mod;       // latched cfg_mod_out

    // Restoring division: 64-bit working register {partial_remainder[31:0], quotient[31:0]}
    reg [63:0] div_work;

    // Signed helpers for RECIP mode
    wire signed [15:0] a_lo = data_a[15:0];
    wire signed [15:0] c_lo = cfg_const[15:0];
    wire signed [31:0] recip_prod = a_lo * c_lo;

    // ----------------------------------------------------------------
    // Radix-4 restoring division: 2 quotient bits per cycle (16 cycles → 32 bits)
    // ----------------------------------------------------------------

    // Step 1: shift left by 1, trial subtract
    wire [32:0] trial1 = {1'b0, div_work[62:31]} - {1'b0, divisor_lat};
    wire [63:0] step1  = trial1[32]
                       ? {div_work[62:0], 1'b0}                       // fail: shift only, q-bit=0
                       : {trial1[31:0], div_work[30:0], 1'b1};        // pass: use subtracted rem, q-bit=1

    // Step 2: shift left by 1 again, trial subtract on step1 result
    wire [32:0] trial2 = {1'b0, step1[62:31]} - {1'b0, divisor_lat};
    wire [63:0] step2  = trial2[32]
                       ? {step1[62:0], 1'b0}                          // fail
                       : {trial2[31:0], step1[30:0], 1'b1};           // pass

    always @(posedge clk) begin
        if (!rst_n) begin
            state       <= `RFX_ITER_IDLE;
            result      <= 32'd0;
            remainder   <= 32'd0;
            busy        <= 1'b0;
            done        <= 1'b0;
            divisor_lat <= 32'd0;
            cycle_cnt   <= 5'd0;
            sign_q      <= 1'b0;
            sign_r      <= 1'b0;
            div_by_zero <= 1'b0;
            use_mod     <= 1'b0;
            div_work    <= 64'd0;
        end else if (tile_en) begin
            // Default: clear done pulse
            done <= 1'b0;

            case (state)
                `RFX_ITER_IDLE: begin
                    busy <= 1'b0;
                    if (start) begin
                        case (cfg_mode)
                            `RFX_ITER_DIV,
                            `RFX_ITER_MOD: begin
                                divisor_lat <= data_b[31] ? (-data_b) : data_b;
                                sign_q      <= data_a[31] ^ data_b[31];
                                sign_r      <= data_a[31];
                                div_by_zero <= (data_b == 32'd0);
                                use_mod     <= cfg_mod_out;
                                div_work    <= {32'd0, data_a[31] ? (-data_a) : data_a};
                                cycle_cnt   <= 5'd0;
                                state       <= `RFX_ITER_DIVIDING;
                                busy        <= 1'b1;
                            end

                            `RFX_ITER_DIV_CONST: begin
                                divisor_lat <= cfg_const[31] ? (-cfg_const) : cfg_const;
                                sign_q      <= data_a[31] ^ cfg_const[31];
                                sign_r      <= data_a[31];
                                div_by_zero <= (cfg_const == 32'd0);
                                use_mod     <= cfg_mod_out;
                                div_work    <= {32'd0, data_a[31] ? (-data_a) : data_a};
                                cycle_cnt   <= 5'd0;
                                state       <= `RFX_ITER_DIVIDING;
                                busy        <= 1'b1;
                            end

                            `RFX_ITER_DIV_SHIFT: begin
                                result    <= $signed(data_a) >>> cfg_shift_amt;
                                remainder <= data_a & ((32'd1 << cfg_shift_amt) - 32'd1);
                                state     <= `RFX_ITER_DONE;
                                busy      <= 1'b1;
                            end

                            `RFX_ITER_RECIP: begin
                                result    <= recip_prod >>> 16;
                                remainder <= 32'd0;
                                state     <= `RFX_ITER_DONE;
                                busy      <= 1'b1;
                            end

                            default: ;
                        endcase
                    end
                end

                `RFX_ITER_DIVIDING: begin
                    if (div_by_zero) begin
                        result    <= 32'hFFFFFFFF;
                        remainder <= div_work[31:0];
                        state     <= `RFX_ITER_DONE;
                    end else begin
                        // Perform 2 restoring division steps (radix-4)
                        div_work <= step2;

                        if (cycle_cnt == `RFX_DIV_CYCLES) begin
                            // Final cycle: extract signed result from step2
                            if (use_mod) begin
                                result    <= sign_r ? (-step2[63:32]) : step2[63:32];
                                remainder <= sign_r ? (-step2[63:32]) : step2[63:32];
                            end else begin
                                result    <= sign_q ? (-step2[31:0])  : step2[31:0];
                                remainder <= sign_r ? (-step2[63:32]) : step2[63:32];
                            end
                            state <= `RFX_ITER_DONE;
                        end else begin
                            cycle_cnt <= cycle_cnt + 5'd1;
                        end
                    end
                end

                `RFX_ITER_DONE: begin
                    done  <= 1'b1;
                    busy  <= 1'b0;
                    state <= `RFX_ITER_IDLE;
                end

                default: state <= `RFX_ITER_IDLE;
            endcase
        end
    end

endmodule

`default_nettype wire
