`timescale 1ns/1ps

module tb_raycaster;
    localparam WIDTH  = 320;
    localparam HEIGHT = 240;

    reg clk = 0;
    reg rst_n = 0;

    wire signed [31:0] pos_x   = 32'sh0008_8000;
    wire signed [31:0] pos_y   = 32'sh000D_8000;
    wire signed [31:0] dir_x   = 32'sh0000_0000;
    wire signed [31:0] dir_y   = -32'sh0001_0000;
    wire signed [31:0] plane_x = 32'sh0000_A8F5;
    wire signed [31:0] plane_y = 32'sh0000_0000;

    reg        start_col;
    reg  [9:0] col_x;

    wire [3:0] map_x, map_y;
    wire [1:0] tile_type;

    wire       col_done;
    wire [9:0] line_height;
    wire [1:0] hit_tile;
    wire       hit_side;

    wire       drawing;
    wire       pixel_valid;
    wire [8:0] pixel_y;
    wire [7:0] r, g, b;

    always #5 clk = ~clk;

    map_rom u_map (
        .map_x(map_x),
        .map_y(map_y),
        .tile_type(tile_type)
    );

    raycaster_core #(
        .WIDTH(WIDTH),
        .HEIGHT(HEIGHT)
    ) u_ray (
        .clk(clk),
        .rst_n(rst_n),
        .start_col(start_col),
        .col_x(col_x),
        .pos_x(pos_x),
        .pos_y(pos_y),
        .dir_x(dir_x),
        .dir_y(dir_y),
        .plane_x(plane_x),
        .plane_y(plane_y),
        .map_x(map_x),
        .map_y(map_y),
        .tile_type(tile_type),
        .col_done(col_done),
        .line_height(line_height),
        .hit_tile(hit_tile),
        .hit_side(hit_side)
    );

    column_drawer #(
        .HEIGHT(HEIGHT)
    ) u_draw (
        .clk(clk),
        .rst_n(rst_n),
        .start_draw(col_done),
        .line_height(line_height),
        .hit_tile(hit_tile),
        .hit_side(hit_side),
        .drawing(drawing),
        .pixel_valid(pixel_valid),
        .pixel_y(pixel_y),
        .r(r),
        .g(g),
        .b(b)
    );

    // Framebuffer to transpose column-by-column output into row-by-row PPM
    reg [23:0] fb [0:(WIDTH*HEIGHT)-1];

    always @(posedge clk) begin
        if (pixel_valid) begin
            fb[pixel_y * WIDTH + col_x] <= {r, g, b};
        end
    end

    integer file, x, y;
    reg [23:0] px_color;

    initial begin
        start_col = 0;
        col_x = 0;
        #20 rst_n = 1;
        #10;

        // Sweep all 320 screen columns
        for (x = 0; x < WIDTH; x = x + 1) begin
            col_x = x[9:0];
            @(posedge clk);
            start_col = 1;
            @(posedge clk);
            start_col = 0;

            wait(col_done);
            @(posedge clk);
            wait(!drawing);
            @(posedge clk);
        end

        // Write framebuffer out to PPM
        file = $fopen("output.ppm", "wb");
        $fwrite(file, "P6\n%0d %0d\n255\n", WIDTH, HEIGHT);
        for (y = 0; y < HEIGHT; y = y + 1) begin
            for (x = 0; x < WIDTH; x = x + 1) begin
                px_color = fb[y * WIDTH + x];
                $fputc(px_color[23:16], file);
                $fputc(px_color[15:8],  file);
                $fputc(px_color[7:0],   file);
            end
        end

        $display("Success! 3D Wolfenstein frame rendered at %0t ns", $time);
        $fclose(file);
        $finish;
    end
endmodule
