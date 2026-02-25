// SPDX-License-Identifier: Apache-2.0
// RFX-1 Configuration Controller
// Context switch FSM: save STATE regs -> load tile configs -> restore STATE regs
`default_nettype none
`include "rfx_pkg.v"

module rfx_config_ctrl (
    input  wire        clk,
    input  wire        rst_n,

    // Control interface (from WB slave)
    input  wire        ctx_load,       // pulse: load config only (no save/restore)
    input  wire        ctx_switch,     // pulse: full context switch
    input  wire [1:0]  ctx_sel,        // which context slot (0-3)
    output reg         busy,
    output reg         done,           // 1-cycle pulse when operation completes

    // Context SRAM read port (port B)
    output reg  [9:0]  sram_rd_addr,
    input  wire [31:0] sram_rd_data,

    // Context SRAM write port (for state save)
    output reg         sram_wr_en,
    output reg  [9:0]  sram_wr_addr,
    output reg  [31:0] sram_wr_data,

    // Tile config output bus
    output reg  [75:0] cfg_data,       // 76-bit tile config
    output reg  [7:0]  cfg_tile_addr,  // which tile (0-39)
    output reg         cfg_wr_en,      // write strobe to tiles

    // State tile save/restore interface
    output reg         state_save,
    output reg         state_restore,
    output reg  [7:0]  state_tile_addr,
    input  wire [31:0] state_save_data,
    output reg  [31:0] state_restore_data
);

    // FSM state register
    reg [2:0] fsm_state;

    // Counters
    reg [7:0]  tile_cnt;         // tile index within phase
    reg [7:0]  step_cnt;         // step within save/restore (0-19)
    reg [1:0]  sub_phase;        // sub-phase for multi-cycle ops
    reg        do_save_restore;  // full switch vs load-only

    // SRAM base address for current context slot
    reg [9:0]  sram_base;

    // Captured SRAM words for config assembly
    reg [31:0] cfg_word0;
    reg [31:0] cfg_word1;

    // SRAM layout per context slot (256 words):
    //   Offset 0-119:   tile configs (40 tiles x 3 words = 120 words)
    //   Offset 120-139: state data  (5 tiles x 4 regs  =  20 words)
    localparam [9:0] STATE_DATA_OFFSET = 10'd120;
    localparam [7:0] NUM_STATE_TILES   = 8'd5;

    // State tile address calculation
    // STATE tiles are in column 5: tiles 25-29 (row 0-4)
    reg [7:0] state_tile_idx;  // 0-4: which state tile
    reg [1:0] state_reg_idx;   // 0-3: which register in tile

    wire [7:0] state_tile_linear = 8'd25 + state_tile_idx;

    // SRAM base = ctx_sel * 256 = {ctx_sel, 8'd0}
    wire [9:0] ctx_base = {ctx_sel, 8'd0};

    always @(posedge clk) begin
        if (!rst_n) begin
            fsm_state          <= `RFX_CFG_IDLE;
            busy               <= 1'b0;
            done               <= 1'b0;
            cfg_data           <= 76'd0;
            cfg_tile_addr      <= 8'd0;
            cfg_wr_en          <= 1'b0;
            state_save         <= 1'b0;
            state_restore      <= 1'b0;
            state_tile_addr    <= 8'd0;
            state_restore_data <= 32'd0;
            sram_rd_addr       <= 10'd0;
            sram_wr_en         <= 1'b0;
            sram_wr_addr       <= 10'd0;
            sram_wr_data       <= 32'd0;
            tile_cnt           <= 8'd0;
            step_cnt           <= 8'd0;
            sub_phase          <= 2'd0;
            sram_base          <= 10'd0;
            do_save_restore    <= 1'b0;
            cfg_word0          <= 32'd0;
            cfg_word1          <= 32'd0;
            state_tile_idx     <= 8'd0;
            state_reg_idx      <= 2'd0;
        end else begin
            // Default: clear pulse outputs
            done          <= 1'b0;
            cfg_wr_en     <= 1'b0;
            state_save    <= 1'b0;
            state_restore <= 1'b0;
            sram_wr_en    <= 1'b0;

            case (fsm_state)
                // =============================================
                // IDLE: wait for trigger
                // =============================================
                `RFX_CFG_IDLE: begin
                    busy <= 1'b0;
                    if (ctx_switch || ctx_load) begin
                        busy            <= 1'b1;
                        sram_base       <= ctx_base;
                        do_save_restore <= ctx_switch;
                        tile_cnt        <= 8'd0;
                        step_cnt        <= 8'd0;
                        sub_phase       <= 2'd0;
                        state_tile_idx  <= 8'd0;
                        state_reg_idx   <= 2'd0;
                        if (ctx_switch)
                            fsm_state <= `RFX_CFG_SAVE_STATE;
                        else
                            fsm_state <= `RFX_CFG_LOAD_CFG;
                    end
                end

                // =============================================
                // SAVE STATE: 5 tiles x 4 regs = 20 cycles
                // Each cycle: assert state_save, read one reg,
                // write previous result to SRAM
                // =============================================
                `RFX_CFG_SAVE_STATE: begin
                    state_save      <= 1'b1;
                    state_tile_addr <= state_tile_linear;

                    // Write previous cycle's captured data to SRAM
                    if (step_cnt > 8'd0) begin
                        sram_wr_en   <= 1'b1;
                        sram_wr_addr <= sram_base + STATE_DATA_OFFSET + {2'd0, step_cnt - 8'd1};
                        sram_wr_data <= state_save_data;
                    end

                    if (step_cnt == 8'd19) begin
                        // Last cycle: transition (write last data on next transition)
                        fsm_state <= `RFX_CFG_LOAD_CFG;
                        tile_cnt  <= 8'd0;
                        sub_phase <= 2'd0;
                        // Issue first SRAM read for LOAD_CFG
                        sram_rd_addr <= sram_base;
                    end else begin
                        step_cnt <= step_cnt + 8'd1;
                    end

                    // Advance state tile/reg indices
                    if (state_reg_idx == 2'd3) begin
                        state_reg_idx  <= 2'd0;
                        state_tile_idx <= state_tile_idx + 8'd1;
                    end else begin
                        state_reg_idx <= state_reg_idx + 2'd1;
                    end
                end

                // =============================================
                // LOAD CFG: 40 tiles, 3 SRAM words each
                // 4 sub-phases per tile:
                //   0: issue read word 0
                //   1: capture word 0, issue read word 1
                //   2: capture word 1, issue read word 2
                //   3: capture word 2, assemble & write config
                // =============================================
                `RFX_CFG_LOAD_CFG: begin
                    case (sub_phase)
                        2'd0: begin
                            // Issue SRAM read for word 0 of current tile
                            sram_rd_addr <= sram_base + {2'd0, tile_cnt} * 10'd3;
                            sub_phase    <= 2'd1;
                        end

                        2'd1: begin
                            // Word 0 arriving from SRAM; issue read for word 1
                            cfg_word0    <= sram_rd_data;
                            sram_rd_addr <= sram_base + {2'd0, tile_cnt} * 10'd3 + 10'd1;
                            sub_phase    <= 2'd2;
                        end

                        2'd2: begin
                            // Word 1 arriving; issue read for word 2
                            cfg_word1    <= sram_rd_data;
                            sram_rd_addr <= sram_base + {2'd0, tile_cnt} * 10'd3 + 10'd2;
                            sub_phase    <= 2'd3;
                        end

                        2'd3: begin
                            // Word 2 arriving; assemble 76-bit config and write to tile
                            cfg_data      <= {sram_rd_data[11:0], cfg_word1, cfg_word0};
                            cfg_tile_addr <= tile_cnt;
                            cfg_wr_en     <= 1'b1;
                            sub_phase     <= 2'd0;

                            if (tile_cnt == 8'd39) begin
                                // All tiles loaded
                                if (do_save_restore) begin
                                    fsm_state      <= `RFX_CFG_RESTORE_STATE;
                                    step_cnt       <= 8'd0;
                                    state_tile_idx <= 8'd0;
                                    state_reg_idx  <= 2'd0;
                                    // Pre-read first state word
                                    sram_rd_addr <= sram_base + STATE_DATA_OFFSET;
                                end else begin
                                    fsm_state <= `RFX_CFG_DONE;
                                end
                            end else begin
                                tile_cnt <= tile_cnt + 8'd1;
                            end
                        end
                    endcase
                end

                // =============================================
                // RESTORE STATE: 5 tiles x 4 regs = 20 cycles
                // Read state data from SRAM, write to state tiles
                // Pipeline: issue SRAM read, present data next cycle
                // =============================================
                `RFX_CFG_RESTORE_STATE: begin
                    // Present data read from SRAM to state tile
                    state_restore      <= 1'b1;
                    state_tile_addr    <= state_tile_linear;
                    state_restore_data <= sram_rd_data;

                    // Issue next SRAM read
                    if (step_cnt < 8'd19) begin
                        sram_rd_addr <= sram_base + STATE_DATA_OFFSET + {2'd0, step_cnt + 8'd1};
                    end

                    if (step_cnt == 8'd19) begin
                        fsm_state <= `RFX_CFG_DONE;
                    end else begin
                        step_cnt <= step_cnt + 8'd1;
                    end

                    // Advance state tile/reg indices
                    if (state_reg_idx == 2'd3) begin
                        state_reg_idx  <= 2'd0;
                        state_tile_idx <= state_tile_idx + 8'd1;
                    end else begin
                        state_reg_idx <= state_reg_idx + 2'd1;
                    end
                end

                // =============================================
                // DONE: pulse done, return to IDLE
                // =============================================
                `RFX_CFG_DONE: begin
                    done      <= 1'b1;
                    fsm_state <= `RFX_CFG_IDLE;
                end

                default: fsm_state <= `RFX_CFG_IDLE;
            endcase
        end
    end

endmodule
`default_nettype wire
