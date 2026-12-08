`timescale 1ns/1ps

module btn_pulse #(parameter ACTIVE_HIGH = 1, parameter DEB_BITS = 20) (
    input  logic clk,
    input  logic rst,
    input  logic raw,
    output logic pulse
);
    logic s1, s2, stable, prev;
    logic [DEB_BITS-1:0] cnt;
    wire pressed = ACTIVE_HIGH ? s2 : ~s2;

    always_ff @(posedge clk) begin
        if (rst) begin
            s1 <= 1'b0; s2 <= 1'b0; stable <= 1'b0;
            cnt <= '0; prev <= 1'b0; pulse <= 1'b0;
        end else begin
            s1 <= raw;
            s2 <= s1;
            if (pressed == stable)
                cnt <= '0;
            else begin
                cnt <= cnt + 1'b1;
                if (&cnt) stable <= pressed;
            end
            prev  <= stable;
            pulse <= stable & ~prev;
        end
    end
endmodule


module demo_ctrl #(parameter PB_ACTIVE_HIGH = 1, parameter DEB_BITS = 20) (
    input  logic        clk,
    input  logic        rst,
    input  logic        pb0_raw,
    input  logic        pb1_raw,
    output logic        soft_rst,
    output logic        HSEL_S,
    output logic [31:0] HADDR_S,
    output logic [1:0]  HTRANS_S,
    output logic        HWRITE_S,
    output logic [2:0]  HSIZE_S,
    output logic [31:0] HWDATA_S,
    input  logic        HREADY_S_out,
    input  logic [1:0]  HRESP_S,
    input  logic [31:0] HRDATA_S,
    output logic [2:0]  count,
    output logic        busy,
    output logic        ok_so_far,
    output logic        err_seen,
    output logic        last_is_write,
    output logic        last_err,
    output logic [31:0] last_addr,
    output logic [2:0]  last_size,
    output logic [31:0] last_data
);

    logic pb0_p, pb1_p;
    btn_pulse #(.ACTIVE_HIGH(PB_ACTIVE_HIGH), .DEB_BITS(DEB_BITS)) u_pb0 (
        .clk(clk), .rst(rst), .raw(pb0_raw), .pulse(pb0_p));
    btn_pulse #(.ACTIVE_HIGH(PB_ACTIVE_HIGH), .DEB_BITS(DEB_BITS)) u_pb1 (
        .clk(clk), .rst(rst), .raw(pb1_raw), .pulse(pb1_p));

    typedef enum logic [2:0] {IDLE, ADDR, DATA, WAIT, DONE} st_t;
    st_t st;
    logic [2:0] cnt_r;
    logic       seen_low;

    wire [1:0]  s           = cnt_r[1:0];
    wire        wr_stage    = ~s[0];
    wire [31:0] stage_addr  = s[1] ? 32'h33333333 : 32'h12121210;
    wire [2:0]  stage_size  = s[1] ? 3'b001 : 3'b010;
    wire [31:0] stage_wdata = s[1] ? 32'h78787878 : 32'h45454545;

    wire clr = rst | pb0_p;

    assign count     = cnt_r;
    assign busy      = (st != IDLE);
    assign ok_so_far = (cnt_r != 3'd0) & ~err_seen;

    always_ff @(posedge clk) begin
        if (clr) begin
            st <= IDLE; cnt_r <= '0;
            HSEL_S <= 1'b0; HTRANS_S <= 2'b00; HWRITE_S <= 1'b0;
            HSIZE_S <= 3'b010; HADDR_S <= '0; HWDATA_S <= '0;
            seen_low <= 1'b0; err_seen <= 1'b0;
            last_is_write <= 1'b0; last_err <= 1'b0;
            last_addr <= '0; last_data <= '0;
            last_size <= 3'b010;
        end else begin
            case (st)
                IDLE: begin
                    HSEL_S <= 1'b0;
                    HTRANS_S <= 2'b00;
                    if (pb1_p && cnt_r < 3'd4) begin
                        HSEL_S   <= 1'b1;
                        HADDR_S  <= stage_addr;
                        HTRANS_S <= 2'b10;
                        HWRITE_S <= wr_stage;
                        HSIZE_S  <= stage_size;
                        last_addr <= stage_addr;
                        last_size <= stage_size;
                        last_is_write <= wr_stage;
                        st <= ADDR;
                    end
                end

                ADDR: begin
                    HSEL_S   <= 1'b0;
                    HTRANS_S <= 2'b00;
                    HWDATA_S <= stage_wdata;
                    st <= DATA;
                end

                DATA: begin
                    seen_low <= ~HREADY_S_out;
                    st <= WAIT;
                end

                WAIT: begin
                    if (!HREADY_S_out)
                        seen_low <= 1'b1;
                    else if (seen_low) begin
                        last_err <= (HRESP_S == 2'b01);
                        if (HRESP_S == 2'b01) err_seen <= 1'b1;
                        last_data <= last_is_write ? stage_wdata : HRDATA_S;
                        st <= DONE;
                    end
                end

                DONE: begin
                    cnt_r <= cnt_r + 1'b1;
                    st <= IDLE;
                end

                default: st <= IDLE;
            endcase
        end
    end

    logic [3:0] soft_cnt;
    always_ff @(posedge clk) begin
        if (rst)                soft_cnt <= '0;
        else if (pb0_p)         soft_cnt <= 4'd8;
        else if (soft_cnt != 0) soft_cnt <= soft_cnt - 1'b1;
    end
    assign soft_rst = (soft_cnt != 0);

endmodule


module slave_mem (
    input  logic        HCLK_M,
    input  logic        rst,
    input  logic [31:0] HADDR_M,
    input  logic [1:0]  HTRANS_M,
    input  logic        HWRITE_M,
    input  logic [31:0] HWDATA_M,
    output logic [31:0] HRDATA_M
);
    localparam logic [31:0] MEM_ADDR = 32'h12121210;

    logic        pend_v, pend_w;
    logic [31:0] pend_a, word;

    always_ff @(posedge HCLK_M) begin
        if (rst) begin
            pend_v <= 1'b0; pend_w <= 1'b0; pend_a <= '0; word <= '0;
        end else begin
            if (pend_v && pend_w && pend_a == MEM_ADDR)
                word <= HWDATA_M;
            pend_v <= HTRANS_M[1];
            pend_w <= HWRITE_M;
            pend_a <= HADDR_M;
        end
    end

    assign HRDATA_M = (pend_v && !pend_w && pend_a == MEM_ADDR) ? word : 32'h0;
endmodule

module seg7_one (
    input  logic [2:0] count,
    output logic [3:0] digit,
    output logic [7:0] seg
);
    logic [6:0] p;
    always_comb begin
        case (count)
            3'd0: p = 7'h3F;
            3'd1: p = 7'h06;
            3'd2: p = 7'h5B;
            3'd3: p = 7'h4F;
            3'd4: p = 7'h66;
            default: p = 7'h00;
        endcase
    end
    assign seg   = ~{p[0], p[1], p[2], p[3], p[4], p[5], p[6], 1'b0};
    assign digit = 4'b0001;
endmodule