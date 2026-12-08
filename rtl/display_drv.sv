`timescale 1ns/1ps

module display_fmt (
    input  logic         active,
    input  logic         last_is_write,
    input  logic         last_err,
    input  logic [2:0]   last_size,
    input  logic [31:0]  last_addr,
    input  logic [31:0]  last_data,
    output logic [127:0] line1,
    output logic [127:0] line2
);
    logic [7:0] c1 [0:15];
    logic [7:0] c2 [0:15];

    function automatic [7:0] hexc(input logic [3:0] n);
        hexc = (n < 4'd10) ? (8'h30 + {4'h0, n}) : (8'h41 + {4'h0, n} - 8'd10);
    endfunction

    always_comb begin
        for (int k = 0; k < 16; k++) begin
            c1[k] = 8'h20;
            c2[k] = 8'h20;
        end

        if (active) begin
            c1[0] = last_is_write ? 8'h57 : 8'h52;
            for (int i = 0; i < 8; i++)
                c1[2+i] = hexc(last_addr[31-4*i -: 4]);
            if (last_size == 3'b001) begin
                c1[11] = 8'h48; c1[12] = 8'h41; c1[13] = 8'h4C; c1[14] = 8'h46;
            end else begin
                c1[11] = 8'h57; c1[12] = 8'h4F; c1[13] = 8'h52; c1[14] = 8'h44;
            end

            for (int i = 0; i < 8; i++)
                c2[i] = (!last_is_write && last_err) ? 8'h2D : hexc(last_data[31-4*i -: 4]);
            if (last_err) begin
                c2[9] = 8'h45; c2[10] = 8'h52; c2[11] = 8'h52; c2[12] = 8'h4F; c2[13] = 8'h52;
            end else begin
                c2[9] = 8'h4F; c2[10] = 8'h4B;
            end
        end

        for (int k = 0; k < 16; k++) begin
            line1[8*k +: 8] = c1[k];
            line2[8*k +: 8] = c2[k];
        end
    end
endmodule


module lcd_ctrl (
    input  logic         clk,
    input  logic         rst,
    input  logic [127:0] line1,
    input  logic [127:0] line2,
    output logic [7:0]   data,
    output logic         rs,
    output logic         e
);
    localparam logic [1:0] S_PWR = 2'd0, S_SETUP = 2'd1, S_EN = 2'd2, S_WAIT = 2'd3;

    logic [1:0]  st;
    logic [31:0] cnt;
    logic [5:0]  idx;

    wire [5:0] d1 = idx - 6'd5;
    wire [5:0] d2 = idx - 6'd22;

    logic [7:0]  cur;
    logic        cur_rs;
    logic [31:0] cur_dly;

    always_comb begin
        cur     = 8'h80;
        cur_rs  = 1'b0;
        cur_dly = 32'd5000;
        case (idx)
            6'd0: cur = 8'h38;
            6'd1: cur = 8'h0C;
            6'd2: begin cur = 8'h01; cur_dly = 32'd200000; end
            6'd3: cur = 8'h06;
            6'd4: cur = 8'h80;
            6'd21: cur = 8'hC0;
            default: begin
                if (idx >= 6'd5 && idx <= 6'd20) begin
                    cur = line1[{d1[3:0], 3'b000} +: 8];
                    cur_rs = 1'b1;
                end else if (idx >= 6'd22 && idx <= 6'd37) begin
                    cur = line2[{d2[3:0], 3'b000} +: 8];
                    cur_rs = 1'b1;
                end
            end
        endcase
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            st <= S_PWR; cnt <= '0; idx <= '0;
            data <= '0; rs <= 1'b0; e <= 1'b0;
        end else begin
            case (st)
                S_PWR: begin
                    if (cnt == 32'd5_000_000) begin
                        cnt <= '0; st <= S_SETUP;
                    end else
                        cnt <= cnt + 1'b1;
                end

                S_SETUP: begin
                    data <= cur;
                    rs   <= cur_rs;
                    e    <= 1'b0;
                    if (cnt == 32'd19) begin
                        cnt <= '0; st <= S_EN;
                    end else
                        cnt <= cnt + 1'b1;
                end

                S_EN: begin
                    e <= 1'b1;
                    if (cnt == 32'd99) begin
                        e <= 1'b0; cnt <= '0; st <= S_WAIT;
                    end else
                        cnt <= cnt + 1'b1;
                end

                S_WAIT: begin
                    if (cnt == cur_dly - 1) begin
                        cnt <= '0;
                        idx <= (idx == 6'd37) ? 6'd4 : idx + 1'b1;
                        st  <= S_SETUP;
                    end else
                        cnt <= cnt + 1'b1;
                end

                default: st <= S_PWR;
            endcase
        end
    end
endmodule


module seg7_drv #(parameter SEG_ACTIVE_LOW = 1, parameter DIG_ACTIVE_LOW = 1) (
    input  logic        clk,
    input  logic        rst,
    input  logic [15:0] bcd,
    output logic [3:0]  digit,
    output logic [7:0]  seg
);
    logic [16:0] div;
    logic [1:0]  sel;

    always_ff @(posedge clk) begin
        if (rst) begin
            div <= '0; sel <= '0;
        end else begin
            div <= div + 1'b1;
            if (&div) sel <= sel + 1'b1;
        end
    end

    wire [3:0] nib = bcd[{sel, 2'b00} +: 4];

    logic [6:0] p;
    always_comb begin
        case (nib)
            4'd0: p = 7'h3F;
            4'd1: p = 7'h06;
            4'd2: p = 7'h5B;
            4'd3: p = 7'h4F;
            4'd4: p = 7'h66;
            4'd5: p = 7'h6D;
            4'd6: p = 7'h7D;
            4'd7: p = 7'h07;
            4'd8: p = 7'h7F;
            4'd9: p = 7'h6F;
            default: p = 7'h00;
        endcase
    end

    wire [7:0] seg_hi = {p[0], p[1], p[2], p[3], p[4], p[5], p[6], 1'b0};
    assign seg = SEG_ACTIVE_LOW ? ~seg_hi : seg_hi;

    wire [3:0] onehot = 4'b0001 << sel;
    assign digit = DIG_ACTIVE_LOW ? ~onehot : onehot;
endmodule