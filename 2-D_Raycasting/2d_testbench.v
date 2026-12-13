`timescale 1ns/1ps

module tb_minimap;
    localparam SIZE = 256; 

    reg  [3:0] map_x;
    reg  [3:0] map_y;
    wire [1:0] tile_type;

    map_rom u_map (
        .map_x(map_x),
        .map_y(map_y),
        .tile_type(tile_type)
    );

    integer file, px, py;
    reg [7:0] r, g, b;

    initial begin
        file = $fopen("output.ppm", "wb");
        $fwrite(file, "P6\n%0d %0d\n255\n", SIZE, SIZE);

        for (py = 0; py < SIZE; py = py + 1) begin
            for (px = 0; px < SIZE; px = px + 1) begin
                
                map_x = px[7:4];
                map_y = py[7:4];
                #1; 

                case (tile_type)
                    2'd0: begin r = 8'd30;  g = 8'd30;  b = 8'd35;  end // Dark Floo
                    2'd1: begin r = 8'd200; g = 8'd50;  b = 8'd50;  end // Red Wall
                    2'd2: begin r = 8'd50;  g = 8'd190; b = 8'd80;  end // Green Wall
                    2'd3: begin r = 8'd60;  g = 8'd110; b = 8'd220; end // Blue Wall
                endcase

                if (px[3:0] == 0 || py[3:0] == 0) begin
                    r = r >> 1; g = g >> 1; b = b >> 1;
                end

                $fputc(r, file);
                $fputc(g, file);
                $fputc(b, file);
            end
        end

        $display("Success! Minimap written to output.ppm");
        $fclose(file);
        $finish;
    end
endmodule
