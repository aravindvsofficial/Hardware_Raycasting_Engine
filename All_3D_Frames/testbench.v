`timescale 1ns/1ps

module tb_walkthrough;
    localparam WIDTH      = 320;
    localparam HEIGHT     = 240;
    localparam NUM_FRAMES = 12;

    reg clk = 0;
    reg rst_n = 0;

    // Mutable Player State Registers (Q16.16)
    reg signed [31:0] pos_x   = 32'sh0008_8000;  // 8.5
    reg signed [31:0] pos_y   = 32'sh000D_8000;  // 13.5
    reg signed [31:0] dir_x   = 32'sh0000_0000;  // 0.0
    reg signed [31:0] dir_y   = -32'sh0001_0000; // -1.0 (Facing North)
    reg signed [31:0] plane_x = 32'sh0000_A8F5;  // +0.66
    reg signed [31:0] plane_y = 32'sh0000_0000;  // 0.0

    // Rotation constants for +/- 15 degrees in Q16.16
    localparam signed [31:0] COS_15 = 32'sh0000_F746; //  0.9659
    localparam signed [31:0] SIN_15 = 32'sh0000_4241; //  0.2588
    localparam signed [31:0] MOVE_SPEED = 32'sh0000_8000; // 0.5 tiles per step

    reg        start_col;
    reg  [9:0] col_x;

    // Separate map lookup wires for collision detection
    reg  [3:0] chk_map_x, chk_map_y;
    wire [1:0] chk_tile;

    wire [3:0] ray_map_x, ray_map_y;
    wire [1:0] ray_tile;

    wire       col_done;
    wire [9:0] line_height;
    wire [1:0] hit_tile;
    wire       hit_side;

    wire       drawing;
    wire       pixel_valid;
    wire [8:0] pixel_y;
    wire [7:0] r, g, b;

    always #5 clk = ~clk;

    // Port 1: Raycaster map lookup
    map_rom u_map_ray (
        .map_x(ray_map_x),
        .map_y(ray_map_y),
        .tile_type(ray_tile)
    );

    // Port 2: Collision detection map lookup
    map_rom u_map_chk (
        .map_x(chk_map_x),
        .map_y(chk_map_y),
        .tile_type(chk_tile)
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
        .map_x(ray_map_x),
        .map_y(ray_map_y),
        .tile_type(ray_tile),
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

    reg [23:0] fb [0:(WIDTH*HEIGHT)-1];

    always @(posedge clk) begin
        if (pixel_valid) begin
            fb[pixel_y * WIDTH + col_x] <= {r, g, b};
        end
    end

    task step_forward;
        reg signed [63:0] dx_step, dy_step;
        reg signed [31:0] next_x, next_y;
        begin
            dx_step = dir_x * MOVE_SPEED;
            dy_step = dir_y * MOVE_SPEED;
            next_x  = pos_x + dx_step[47:16];
            next_y  = pos_y + dy_step[47:16];

            chk_map_x = next_x[19:16];
            chk_map_y = pos_y[19:16];
            #1;
            if (chk_tile == 2'd0) pos_x = next_x;

            chk_map_x = pos_x[19:16];
            chk_map_y = next_y[19:16];
            #1;
            if (chk_tile == 2'd0) pos_y = next_y;
        end
    endtask

    task rotate_camera(input reg turn_left);
        reg signed [31:0] sin_val;
        reg signed [63:0] ndx, ndy, npx, npy;
        begin
            sin_val = turn_left ? -SIN_15 : SIN_15;

            ndx = (dir_x * COS_15) - (dir_y * sin_val);
            ndy = (dir_x * sin_val) + (dir_y * COS_15);
            npx = (plane_x * COS_15) - (plane_y * sin_val);
            npy = (plane_x * sin_val) + (plane_y * COS_15);

            dir_x   = ndx[47:16];
            dir_y   = ndy[47:16];
            plane_x = npx[47:16];
            plane_y = npy[47:16];
        end
    endtask

    integer file, f_idx, x, y;
    reg [23:0] px_color;
    reg [8*16-1:0] filename;

    initial begin
        start_col = 0;
        col_x = 0;
        #20 rst_n = 1;
        #10;

        for (f_idx = 0; f_idx < NUM_FRAMES; f_idx = f_idx + 1) begin
            for (x = 0; x < WIDTH; x = x + 1) begin
                @(posedge clk);
                col_x     <= x[9:0];
                start_col <= 1'b1;
                @(posedge clk);
                start_col <= 1'b0;

                wait(col_done);
                wait(!drawing);
                @(posedge clk);
            end

            $sformat(filename, "frame_%02d.ppm", f_idx);
            file = $fopen(filename, "wb");
            $fwrite(file, "P6\n%0d %0d\n255\n", WIDTH, HEIGHT);
            for (y = 0; y < HEIGHT; y = y + 1) begin
                for (x = 0; x < WIDTH; x = x + 1) begin
                    px_color = fb[y * WIDTH + x];
                    $fputc(px_color[23:16], file);
                    $fputc(px_color[15:8],  file);
                    $fputc(px_color[7:0],   file);
                end
            end
            $fclose(file);
            $display("Rendered %s at pos=(%0d.%0d, %0d.%0d)",
                     filename, pos_x[19:16], pos_x[15:12], pos_y[19:16], pos_y[15:12]);

            if (f_idx < 4) begin
                step_forward();         // Walk straight North toward green wall
            end else if (f_idx < 7) begin
                rotate_camera(1'b1);    // Turn Left 45 degrees (3 x 15 deg)
            end else begin
                step_forward();         // Walk past the green wall into the left corridor
            end
        end

        $display("Walkthrough complete! All 12 frames saved.");
        $finish;
    end
endmodule
