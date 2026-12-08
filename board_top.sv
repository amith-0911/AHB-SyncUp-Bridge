`timescale 1ns/1ps
module board_top (
    input  logic       clk,
    input  logic [3:0] sw,
    input  logic [1:0] pb,
    output logic [3:0] led,
    output logic [3:0] digit,
    output logic [7:0] Seven_Segment,
    output logic [7:0] data,
    output logic       lcd_e,
    output logic       lcd_rs
);
    logic HCLK_S, HCLK_M, locked;

    clk_wiz_0 u_clk (
        .clk_in1 (clk),
        .clk_out1(HCLK_S),
        .clk_out2(HCLK_M),
        .locked  (locked)
    );

    logic sys_rst, soft_rst, bus_rst, HRESETn;
    assign sys_rst = ~locked;
    assign bus_rst = sys_rst | soft_rst;
    assign HRESETn = ~bus_rst;

    logic        HSEL_S, HWRITE_S, HREADY_S_out, HWRITE_M, HREADY_M;
    logic [31:0] HADDR_S, HWDATA_S, HRDATA_S, HADDR_M, HWDATA_M, HRDATA_M;
    logic [1:0]  HTRANS_S, HRESP_S, HTRANS_M, HRESP_M;
    logic [2:0]  HSIZE_S, HSIZE_M, HBURST_M;
    logic [3:0]  HPROT_M;

    logic [2:0]  count, last_size;
    logic        busy, ok_so_far, err_seen, last_is_write, last_err;
    logic [31:0] last_addr, last_data;

    logic [127:0] line1, line2;

    assign HREADY_M = 1'b1;
    assign HRESP_M  = 2'b00;

    demo_ctrl #(.PB_ACTIVE_HIGH(1), .DEB_BITS(20)) u_demo (
        .clk(HCLK_S), .rst(sys_rst),
        .pb0_raw(pb[0]), .pb1_raw(pb[1]),
        .soft_rst(soft_rst),
        .HSEL_S(HSEL_S), .HADDR_S(HADDR_S), .HTRANS_S(HTRANS_S),
        .HWRITE_S(HWRITE_S), .HSIZE_S(HSIZE_S), .HWDATA_S(HWDATA_S),
        .HREADY_S_out(HREADY_S_out), .HRESP_S(HRESP_S), .HRDATA_S(HRDATA_S),
        .count(count), .busy(busy), .ok_so_far(ok_so_far), .err_seen(err_seen),
        .last_is_write(last_is_write), .last_err(last_err),
        .last_addr(last_addr), .last_data(last_data), .last_size(last_size)
    );

    ila_0 u_ila (
        .clk    (HCLK_S),
        .probe0 (HTRANS_S),
        .probe1 (HADDR_S),
        .probe2 (HWRITE_S),
        .probe3 (HWDATA_S),
        .probe4 (HREADY_S_out),
        .probe5 (HRESP_S)
    );

    ahb_to_ahb_bridge u_bridge (
        .HCLK_S(HCLK_S), .HCLK_M(HCLK_M), .HRESETn(HRESETn),
        .HSEL_S(HSEL_S), .HADDR_S(HADDR_S), .HTRANS_S(HTRANS_S),
        .HWRITE_S(HWRITE_S), .HSIZE_S(HSIZE_S), .HBURST_S(3'b000),
        .HPROT_S(4'b0101), .HWDATA_S(HWDATA_S),
        .HREADY_S_in(HREADY_S_out), .HREADY_S_out(HREADY_S_out),
        .HRESP_S(HRESP_S), .HRDATA_S(HRDATA_S),
        .HADDR_M(HADDR_M), .HTRANS_M(HTRANS_M), .HWRITE_M(HWRITE_M),
        .HSIZE_M(HSIZE_M), .HBURST_M(HBURST_M), .HPROT_M(HPROT_M),
        .HWDATA_M(HWDATA_M), .HREADY_M(HREADY_M),
        .HRESP_M(HRESP_M), .HRDATA_M(HRDATA_M)
    );

    slave_mem u_slave (
        .HCLK_M(HCLK_M), .rst(bus_rst),
        .HADDR_M(HADDR_M), .HTRANS_M(HTRANS_M), .HWRITE_M(HWRITE_M),
        .HWDATA_M(HWDATA_M), .HRDATA_M(HRDATA_M)
    );

    display_fmt u_fmt (
        .active(count != 3'd0),
        .last_is_write(last_is_write),
        .last_err(last_err),
        .last_size(last_size),
        .last_addr(last_addr),
        .last_data(last_data),
        .line1(line1),
        .line2(line2)
    );

    lcd_ctrl u_lcd (
        .clk(HCLK_S), .rst(sys_rst),
        .line1(line1), .line2(line2),
        .data(data), .rs(lcd_rs), .e(lcd_e)
    );

    seg7_one u_seg (
        .count(count), .digit(digit), .seg(Seven_Segment)
    );

    assign led = {err_seen, busy, locked, ok_so_far};
endmodule