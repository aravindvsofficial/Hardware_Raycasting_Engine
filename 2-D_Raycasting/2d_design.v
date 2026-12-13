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
