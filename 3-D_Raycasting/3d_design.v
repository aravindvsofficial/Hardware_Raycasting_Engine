`timescale 1ns/1ps

module map_rom (
    input  wire [3:0] map_x,
    input  wire [3:0] map_y,
    output reg  [1:0] tile_type
);
    always @(*) begin
        case ({map_y, map_x})
            8'h00, 8'h01, 8'h02, 8'h03, 8'h04, 8'h05, 8'h06, 8'h07,
            8'h08, 8'h09, 8'h0A, 8'h0B, 8'h0C, 8'h0D, 8'h0E, 8'h0F,
            8'hF0, 8'hF1, 8'hF2, 8'hF3, 8'hF4, 8'hF5, 8'hF6, 8'hF7,
            8'hF8, 8'hF9, 8'hFA, 8'hFB, 8'hFC, 8'hFD, 8'hFE, 8'hFF: tile_type = 2'd1;

            8'h10, 8'h20, 8'h30, 8'h40, 8'h50, 8'h60, 8'h70,
            8'h80, 8'h90, 8'hA0, 8'hB0, 8'hC0, 8'hD0, 8'hE0,
            8'h1F, 8'h2F, 8'h3F, 8'h4F, 8'h5F, 8'h6F, 8'h7F,
            8'h8F, 8'h9F, 8'hAF, 8'hBF, 8'hCF, 8'hDF, 8'hEF: tile_type = 2'd1;

            8'h33, 8'h34, 8'h43, 8'h44: tile_type = 2'd2;
            8'h3B, 8'h3C, 8'h4B, 8'h4C: tile_type = 2'd3;
            8'h76, 8'h77, 8'h78, 8'h79: tile_type = 2'd2;
            8'hB3, 8'hC3, 8'hD3:        tile_type = 2'd3;
            8'hAA, 8'hAB, 8'hBA, 8'hBB: tile_type = 2'd1;

            default: tile_type = 2'd0;
        endcase
    end
endmodule

module raycaster_core #(
    parameter WIDTH  = 320,
    parameter HEIGHT = 240
)(
    input  wire               clk,
    input  wire               rst_n,
    input  wire               start_col,
    input  wire [9:0]         col_x,
    input  wire signed [31:0] pos_x,
    input  wire signed [31:0] pos_y,
    input  wire signed [31:0] dir_x,
    input  wire signed [31:0] dir_y,
    input  wire signed [31:0] plane_x,
    input  wire signed [31:0] plane_y,
    output wire [3:0]         map_x,
    output wire [3:0]         map_y,
    input  wire [1:0]         tile_type,
    output reg                col_done,
    output reg  [9:0]         line_height,
    output reg  [1:0]         hit_tile,
    output reg                hit_side
);
    localparam S_IDLE = 2'd0;
    localparam S_STEP = 2'd1;
    localparam S_CALC = 2'd2;

    reg [1:0] state;

    reg [3:0]        cur_map_x, cur_map_y;
    reg signed [4:0] step_x, step_y;

    reg [31:0] delta_dist_x, delta_dist_y;
    reg [31:0] side_dist_x, side_dist_y;
    reg        side;

    assign map_x = cur_map_x;
    assign map_y = cur_map_y;

    // Camera X in Q16.16: 2 * col_x / WIDTH - 1.0
    wire signed [31:0] cam_x_num = {5'd0, col_x, 17'd0};
    wire signed [31:0] cam_x     = (cam_x_num / WIDTH) - 32'sh0001_0000;

    wire signed [63:0] p_cam_x  = plane_x * cam_x;
    wire signed [63:0] p_cam_y  = plane_y * cam_x;
    wire signed [31:0] rdx_next = dir_x + p_cam_x[47:16];
    wire signed [31:0] rdy_next = dir_y + p_cam_y[47:16];

    wire [31:0] abs_rdx  = rdx_next[31] ? -rdx_next : rdx_next;
    wire [31:0] abs_rdy  = rdy_next[31] ? -rdy_next : rdy_next;
    wire [31:0] ddx_calc = (abs_rdx < 32'd16) ? 32'h7FFF_FFFF : ((32'h8000_0000 / abs_rdx) << 1);
    wire [31:0] ddy_calc = (abs_rdy < 32'd16) ? 32'h7FFF_FFFF : ((32'h8000_0000 / abs_rdy) << 1);

    wire [15:0] frac_x = pos_x[15:0];
    wire [15:0] frac_y = pos_y[15:0];

    wire [47:0] init_sdx_neg = frac_x * ddx_calc;
    wire [47:0] init_sdx_pos = (17'd65536 - frac_x) * ddx_calc;
    wire [47:0] init_sdy_neg = frac_y * ddy_calc;
    wire [47:0] init_sdy_pos = (17'd65536 - frac_y) * ddy_calc;

    wire [31:0] perp_dist  = (side == 1'b0) ? (side_dist_x - delta_dist_x) : (side_dist_y - delta_dist_y);
    wire [31:0] safe_dist  = (perp_dist < 32'd2048) ? 32'd2048 : perp_dist;
    wire [31:0] height_q16 = {HEIGHT[15:0], 16'd0};
    wire [31:0] raw_lh     = height_q16 / safe_dist;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state        <= S_IDLE;
            col_done     <= 1'b0;
            line_height  <= 10'd0;
            hit_tile     <= 2'd0;
            hit_side     <= 1'b0;
            cur_map_x    <= 4'd0;
            cur_map_y    <= 4'd0;
            step_x       <= 5'sd0;
            step_y       <= 5'sd0;
            delta_dist_x <= 32'd0;
            delta_dist_y <= 32'd0;
            side_dist_x  <= 32'd0;
            side_dist_y  <= 32'd0;
            side         <= 1'b0;
        end else begin
            col_done <= 1'b0;

            case (state)
                S_IDLE: begin
                    if (start_col) begin
                        cur_map_x    <= pos_x[19:16];
                        cur_map_y    <= pos_y[19:16];
                        delta_dist_x <= ddx_calc;
                        delta_dist_y <= ddy_calc;

                        if (rdx_next < 0) begin
                            step_x      <= -5'sd1;
                            side_dist_x <= init_sdx_neg[47:16];
                        end else begin
                            step_x      <= 5'sd1;
                            side_dist_x <= init_sdx_pos[47:16];
                        end

                        if (rdy_next < 0) begin
                            step_y      <= -5'sd1;
                            side_dist_y <= init_sdy_neg[47:16];
                        end else begin
                            step_y      <= 5'sd1;
                            side_dist_y <= init_sdy_pos[47:16];
                        end

                        state <= S_STEP;
                    end
                end

                S_STEP: begin
                    if (tile_type != 2'd0) begin
                        hit_tile <= tile_type;
                        hit_side <= side;
                        state    <= S_CALC;
                    end else begin
                        if (side_dist_x < side_dist_y) begin
                            side_dist_x <= side_dist_x + delta_dist_x;
                            cur_map_x   <= cur_map_x + step_x[3:0];
                            side        <= 1'b0;
                        end else begin
                            side_dist_y <= side_dist_y + delta_dist_y;
                            cur_map_y   <= cur_map_y + step_y[3:0];
                            side        <= 1'b1;
                        end
                    end
                end

                S_CALC: begin
                    line_height <= (raw_lh > 32'd1023) ? 10'd1023 : raw_lh[9:0];
                    col_done    <= 1'b1;
                    state       <= S_IDLE;
                end
            endcase
        end
    end
endmodule

module column_drawer #(
    parameter HEIGHT = 240
)(
    input  wire       clk,
    input  wire       rst_n,
    input  wire       start_draw,
    input  wire [9:0] line_height,
    input  wire [1:0] hit_tile,
    input  wire       hit_side,
    output reg        drawing,
    output reg        pixel_valid,
    output reg  [8:0] pixel_y,
    output reg  [7:0] r,
    output reg  [7:0] g,
    output reg  [7:0] b
);
    reg [8:0] y_cnt;
    reg [9:0] lh_reg;
    reg [1:0] tile_reg;
    reg       side_reg;

    wire signed [10:0] half_h     = HEIGHT >> 1;
    wire signed [10:0] half_lh    = {1'b0, lh_reg[9:1]};
    wire signed [10:0] draw_start = half_h - half_lh;
    wire signed [10:0] draw_end   = half_h + half_lh;
    wire signed [10:0] sy         = {2'b00, y_cnt};

    reg [7:0] base_r, base_g, base_b;
    always @(*) begin
        case (tile_reg)
            2'd1: begin base_r = 8'd210; base_g = 8'd45;  base_b = 8'd45;  end
            2'd2: begin base_r = 8'd45;  base_g = 8'd195; base_b = 8'd75;  end
            2'd3: begin base_r = 8'd55;  base_g = 8'd115; base_b = 8'd230; end
            default: begin base_r = 8'd200; base_g = 8'd200; base_b = 8'd200; end
        endcase
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            drawing     <= 1'b0;
            pixel_valid <= 1'b0;
            pixel_y     <= 9'd0;
            y_cnt       <= 9'd0;
            lh_reg      <= 10'd0;
            tile_reg    <= 2'd0;
            side_reg    <= 1'b0;
            r <= 8'd0; g <= 8'd0; b <= 8'd0;
        end else begin
            pixel_valid <= 1'b0;

            if (start_draw && !drawing) begin
                drawing  <= 1'b1;
                y_cnt    <= 9'd0;
                lh_reg   <= line_height;
                tile_reg <= hit_tile;
                side_reg <= hit_side;
            end else if (drawing) begin
                pixel_valid <= 1'b1;
                pixel_y     <= y_cnt;

                if (sy < draw_start) begin
                    r <= 8'd28; g <= 8'd32; b <= 8'd44;
                end else if (sy <= draw_end) begin
                    r <= side_reg ? (base_r >> 1) : base_r;
                    g <= side_reg ? (base_g >> 1) : base_g;
                    b <= side_reg ? (base_b >> 1) : base_b;
                end else begin
                    r <= 8'd65 + ((y_cnt - 9'd120) >> 2);
                    g <= 8'd60 + ((y_cnt - 9'd120) >> 2);
                    b <= 8'd55 + ((y_cnt - 9'd120) >> 2);
                end

                if (y_cnt == HEIGHT - 1) begin
                    drawing <= 1'b0;
                end else begin
                    y_cnt <= y_cnt + 9'd1;
                end
            end
        end
    end
endmodule
