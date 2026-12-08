// Code your testbench here
// or browse Examples
`timescale 1ns/1ps

module ahb_bridge_tb;

//============================================================
// 1. CLOCK AND RESET
// Generates the 100 MHz and 200 MHz clocks and controls the DUT reset.
//============================================================

    logic HCLK_S;
    logic HCLK_M;
    logic HRESETn;

    // Upstream: 100 MHz, 10 ns period
    initial begin
        HCLK_S = 1'b0;
        forever #5 HCLK_S = ~HCLK_S;
    end

    // Downstream: 200 MHz, 5 ns period
    // Starts HIGH so both clocks have aligned rising edges.
    initial begin
        HCLK_M = 1'b1;
        forever #2.5 HCLK_M = ~HCLK_M;
    end

    //============================================================
    // 2. UPSTREAM AHB INTERFACE
    // Declares the AHB signals connecting the testbench master to the bridge.
    //============================================================

    logic HSEL_S;
    logic [31:0] HADDR_S;
    logic [1:0] HTRANS_S;
    logic HWRITE_S;
    logic [2:0] HSIZE_S;
    logic [2:0] HBURST_S;
    logic [3:0] HPROT_S;
    logic [31:0] HWDATA_S;

    wire HREADY_S_in;
    wire HREADY_S_out;
    wire [1:0] HRESP_S;
    wire [31:0] HRDATA_S;

    assign HREADY_S_in = HREADY_S_out;

    //============================================================
    // 3. DOWNSTREAM AHB INTERFACE
    // Declares the AHB signals connecting the bridge to the downstream slave.
    //============================================================

    wire [31:0] HADDR_M;
    wire [1:0] HTRANS_M;
    wire HWRITE_M;
    wire [2:0] HSIZE_M;
    wire [2:0] HBURST_M;
    wire [3:0] HPROT_M;
    wire [31:0] HWDATA_M;

    logic HREADY_M;
    logic [1:0] HRESP_M;
    logic [31:0] HRDATA_M;

    //============================================================
    // 4. TESTBENCH VARIABLES
    // Declares counters, flags and variables required for verification.
    //============================================================

    integer address_count;
    integer data_count;
    integer error_count;
    integer error_response_count;

    integer address_wait_count;
    integer data_wait_count;

    integer test_pass_count;
    integer test_fail_count;

    integer before_address_count;
    integer before_data_count;
    integer before_error_count;
	integer stage_before_address_count;
	integer stage_before_error_count;
  
    logic data_phase_pending;
  
	logic address_wait_active;
  
    logic [31:0] last_address;
    logic [31:0] last_write_data;
    logic [31:0] last_read_data;
    logic last_write_direction;
    logic [2:0] last_transfer_size;

    logic [31:0] saved_address;
    logic [31:0] saved_write_data;

    logic [1:0] saved_trans;

    logic first_error_ready;
    logic second_error_ready;
	logic error_first_cycle_seen;
    //============================================================
    // 5. DUT INSTANTIATION
    // Instantiates the AHB-to-AHB bridge and connects all its signals.
    //============================================================

    ahb_to_ahb_bridge DUT (
        .HCLK_S(HCLK_S),
        .HCLK_M(HCLK_M),
        .HRESETn(HRESETn),

        .HSEL_S(HSEL_S),
        .HADDR_S(HADDR_S),
        .HTRANS_S(HTRANS_S),
        .HWRITE_S(HWRITE_S),
        .HSIZE_S(HSIZE_S),
        .HBURST_S(HBURST_S),
        .HPROT_S(HPROT_S),
        .HWDATA_S(HWDATA_S),
        .HREADY_S_in(HREADY_S_in),

        .HREADY_S_out(HREADY_S_out),
        .HRESP_S(HRESP_S),
        .HRDATA_S(HRDATA_S),

        .HADDR_M(HADDR_M),
        .HTRANS_M(HTRANS_M),
        .HWRITE_M(HWRITE_M),
        .HSIZE_M(HSIZE_M),
        .HBURST_M(HBURST_M),
        .HPROT_M(HPROT_M),
        .HWDATA_M(HWDATA_M),

        .HREADY_M(HREADY_M),
        .HRESP_M(HRESP_M),
        .HRDATA_M(HRDATA_M)
    );

    //============================================================
    // 6. DOWNSTREAM AHB MONITOR
    // Monitors downstream address, data, wait states and transfer activity.
    //============================================================

    always @(posedge HCLK_M) begin

        if (!HRESETn) begin
    		data_phase_pending = 1'b0;
    		address_wait_active = 1'b0;
	end
        else begin

            // Previous address phase: corresponding data phase
            if (data_phase_pending && HREADY_M) begin

                data_count = data_count + 1;
                last_write_data = HWDATA_M;
                last_read_data  = HRDATA_M;

                if (HWRITE_M) begin
                    $display("[%0t ns] WRITE DATA ACCEPTED: %h",
                             $time, HWDATA_M);
                end
                else begin
                    $display("[%0t ns] READ DATA PHASE: %h",
                             $time, HRDATA_M);
                end

                data_phase_pending = 1'b0;

            end

            // New address phase
            if (HTRANS_M[1] && HREADY_M) begin

                address_count = address_count + 1;

                last_address = HADDR_M;
                last_write_direction = HWRITE_M;
                last_transfer_size = HSIZE_M;

                data_phase_pending = 1'b1;

                $display("[%0t ns] ADDRESS ACCEPTED: %h WRITE=%b SIZE=%b",
                         $time, HADDR_M, HWRITE_M, HSIZE_M);

            end

            // Address wait-state monitoring
			if (HTRANS_M[1] && !HREADY_M) begin

    			address_wait_count = address_wait_count + 1;

    		if (!address_wait_active) begin
        		saved_address = HADDR_M;
        		saved_trans = HTRANS_M;
        		address_wait_active = 1'b1;
    	end
    		else begin
        	if (HADDR_M !== saved_address ||
            	HTRANS_M !== saved_trans) begin

            	$display("ERROR: Address/control changed during wait");
            error_count = error_count + 1;
        end
    end
end
else begin
    address_wait_active = 1'b0;
end
            // Write-data wait-state monitoring
            if (data_phase_pending &&
                !HTRANS_M[1] &&
                !HREADY_M) begin

                data_wait_count = data_wait_count + 1;

                if (data_wait_count == 1)
                    saved_write_data = HWDATA_M;
                else if (HWDATA_M !== saved_write_data) begin

                    $display("ERROR: Write data changed during wait");
                    error_count = error_count + 1;
                end
            end

        end
    end

    //============================================================
    // 7. UPSTREAM ERROR RESPONSE MONITOR
    // Checks and counts the ERROR response cycles returned to the upstream master.
    //============================================================

    always @(posedge HCLK_S) begin
    if (!HRESETn) begin
        error_first_cycle_seen = 1'b0;
    end
    else begin
        #1;

        if (HRESP_S == 2'b01) begin

            error_response_count = error_response_count + 1;

            $display("[%0t ns] UPSTREAM ERROR: HREADY=%b",
                     $time, HREADY_S_out);

            if (!error_first_cycle_seen) begin

                first_error_ready = HREADY_S_out;

                if (HREADY_S_out !== 1'b0) begin
                    $display("ERROR: First ERROR cycle must have HREADY=0");
                    error_count = error_count + 1;
                end

                error_first_cycle_seen = 1'b1;
            end
            else begin

                second_error_ready = HREADY_S_out;

                if (HREADY_S_out !== 1'b1) begin
                    $display("ERROR: Second ERROR cycle must have HREADY=1");
                    error_count = error_count + 1;
                end

                error_first_cycle_seen = 1'b0;
            end
        end
    end
end

    //============================================================
    // 8. COMMON RESET TASK
    // Provides a reusable task to reset the DUT before individual tests.
    //============================================================

    task automatic reset_dut;

        begin

            @(negedge HCLK_S);

            HRESETn = 1'b0;

            HSEL_S   = 1'b0;
            HADDR_S  = 32'b0;
            HTRANS_S = 2'b00;
            HWRITE_S = 1'b0;
            HSIZE_S  = 3'b010;
            HBURST_S = 3'b000;
            HPROT_S  = 4'b0101;
            HWDATA_S = 32'b0;

            HREADY_M = 1'b1;
            HRESP_M  = 2'b00;
            HRDATA_M = 32'h5A5AA5A5;

            repeat (4) @(negedge HCLK_S);

            HRESETn = 1'b1;

            repeat (3) @(negedge HCLK_S);

        end

    endtask

    //============================================================
    // 9. START A SINGLE UPSTREAM TRANSACTION
    // Initiates an AHB transaction by applying its address and control signals.
    //============================================================

    task automatic start_transfer(
        input logic [31:0] address,
        input logic write,
        input logic [2:0] size,
        input logic [2:0] burst,
        input logic [1:0] trans,
        input logic [31:0] write_data
    );

        begin

            @(negedge HCLK_S);

            HSEL_S   = 1'b1;
            HADDR_S  = address;
            HTRANS_S = trans;
            HWRITE_S = write;
            HSIZE_S  = size;
            HBURST_S = burst;
            HPROT_S  = 4'b0101;

            @(negedge HCLK_S);

            HSEL_S   = 1'b0;
            HTRANS_S = 2'b00;
            HWDATA_S = write_data;

        end

    endtask

    //============================================================
    // 10. WAIT FOR UPSTREAM COMPLETION
    // Waits until the bridge completes the transaction and responds to the upstream master.
    //============================================================

    task automatic wait_for_completion;

        integer timeout;

        begin

            timeout = 0;

            // Wait until bridge inserts a wait state
            while (HREADY_S_out !== 1'b0 && timeout < 150) begin
                @(negedge HCLK_S);
                timeout = timeout + 1;
            end

            if (timeout >= 150) begin
                $display("FAIL: Upstream wait state not observed");
                error_count = error_count + 1;
            end

            timeout = 0;

            // Wait for response completion
            while (HREADY_S_out !== 1'b1 && timeout < 150) begin
                @(negedge HCLK_S);
                timeout = timeout + 1;
            end

            if (timeout >= 150) begin
                $display("FAIL: Upstream response timeout");
                error_count = error_count + 1;
            end

            #1;

        end

    endtask

    //============================================================
    // 11. CHECK RESULT
    // Compares the expected and actual transaction results and reports PASS or FAIL.
    //============================================================

    task automatic report_test(
        input [8*50-1:0] test_name,
        input logic passed
    );

        begin

            if (passed) begin
                test_pass_count = test_pass_count + 1;
                $display("***** %0s : PASSED *****", test_name);
            end
            else begin
                test_fail_count = test_fail_count + 1;
                $display("***** %0s : FAILED *****", test_name);
            end

        end

    endtask

    //============================================================
    // 12. COMMON WRITE TEST
    // Provides a reusable task to perform write transactions with different addresses and data.
    //============================================================

    task automatic run_write(
    input logic [31:0] address,
    input logic [2:0] size,
    input logic [31:0] write_data
);

    integer local_before_address_count;
    integer local_before_data_count;

    begin

        local_before_address_count = address_count;
        local_before_data_count = data_count;

        start_transfer(
            address,
            1'b1,
            size,
            3'b000,
            2'b10,
            write_data
        );

        wait_for_completion();

        repeat (3) @(negedge HCLK_S);

        if (address_count == local_before_address_count + 1 &&
            data_count == local_before_data_count + 1 &&
            last_address == address &&
            last_write_data == write_data &&
            HRESP_S == 2'b00) begin

            $display("WRITE PASSED: ADDR=%h DATA=%h SIZE=%b",
                     address, write_data, size);
        end
        else begin

            $display("WRITE FAILED: ADDR=%h", address);
            error_count = error_count + 1;

        end

    end

endtask

    //============================================================
    // 13. COMMON LOCAL ERROR TEST
    // Tests invalid or unsupported transactions that must be rejected locally with an ERROR response.
    //============================================================

    task automatic run_local_error(
        input logic [31:0] address,
        input logic [1:0] trans,
        input logic [2:0] size,
        input logic [2:0] burst
    );

        begin

            before_address_count = address_count;
            before_error_count = error_response_count;

            start_transfer(
                address,
                1'b1,
                size,
                burst,
                trans,
                32'h1BADB002
            );

            wait_for_completion();

            repeat (2) @(negedge HCLK_S);

            if (address_count == before_address_count &&
                error_response_count == before_error_count + 2 &&
                first_error_ready == 1'b0 &&
                second_error_ready == 1'b1 &&
                HRESP_S == 2'b00) begin

                $display("LOCAL ERROR TEST PASSED");

            end
            else begin

                $display("LOCAL ERROR TEST FAILED");
                error_count = error_count + 1;

            end

        end

    endtask


    //============================================================
    // 14. AHB PIPELINED PAIR TEST
    // Checks whether a second upstream address can be accepted while the first transaction is completing.
    // The second address is presented during the first transfer's
    // data/response wait. It must remain stable until the first
    // response completes and HREADY permits its acceptance.
    //============================================================

    task automatic run_pipelined_pair(
        input logic [31:0] address_a,
        input logic write_a,
        input logic [2:0] size_a,
        input logic [31:0] write_data_a,
        input logic [31:0] read_data_a,

        input logic [31:0] address_b,
        input logic write_b,
        input logic [2:0] size_b,
        input logic [31:0] write_data_b,
        input logic [31:0] read_data_b,

        input logic stall_first_address
    );

        integer timeout;
        integer base_address_count;
        integer base_data_count;
        integer base_error_count;
        logic next_address_accepted;
        logic [31:0] held_downstream_address;
        logic [31:0] held_upstream_address;
        logic [1:0] held_upstream_trans;

        begin
            reset_dut();

            base_address_count = address_count;
            base_data_count = data_count;
            base_error_count = error_count;

            HRESP_M = 2'b00;
            HRDATA_M = read_data_a;
            HREADY_M = stall_first_address ? 1'b0 : 1'b1;

            // Address phase A. start_transfer returns after A's
            // address has been accepted and presents data phase A.
            start_transfer(
                address_a,
                write_a,
                size_a,
                3'b000,
                2'b10,
                write_data_a
            );

            // Present address phase B while A is being processed.
            // Keep it asserted until HREADY_S_out goes high for
            // A's response-completion cycle.
            HSEL_S   = 1'b1;
            HADDR_S  = address_b;
            HTRANS_S = 2'b10;
            HWRITE_S = write_b;
            HSIZE_S  = size_b;
            HBURST_S = 3'b000;
            HPROT_S  = 4'b0101;

            if (stall_first_address) begin
                // Wait for downstream address A to be visible and
                // verify that the bridge holds it during wait states.
                timeout = 0;
                while (HTRANS_M[1] !== 1'b1 && timeout < 100) begin
                    @(negedge HCLK_M);
                    timeout = timeout + 1;
                end

                if (timeout >= 100) begin
                    $display("STAGE 10D ERROR: Downstream address A timeout");
                    error_count = error_count + 1;
                end
                else begin
                    held_downstream_address = HADDR_M;
                    held_upstream_address = HADDR_S;
                    held_upstream_trans = HTRANS_S;

                    // Four falling edges guarantee at least three
                    // monitored rising-edge wait samples after HTRANS appears.
                    repeat (4) begin
                        @(negedge HCLK_M);

                        if (HADDR_M !== held_downstream_address ||
                            HTRANS_M !== 2'b10) begin
                            $display("STAGE 10D ERROR: Downstream address changed during wait");
                            error_count = error_count + 1;
                        end
                    end

                    repeat (2) begin
                        @(negedge HCLK_S);

                        if (HADDR_S !== held_upstream_address ||
                            HTRANS_S !== held_upstream_trans ||
                            HREADY_S_out !== 1'b0) begin
                            $display("STAGE 10D ERROR: Pending upstream address not held during wait");
                            error_count = error_count + 1;
                        end
                    end
                end

                @(negedge HCLK_M);
                HREADY_M = 1'b1;
            end

            // Wait for the edge on which response A completes and
            // address B is accepted by the bridge.
            timeout = 0;
            next_address_accepted = 1'b0;

            while (!next_address_accepted && timeout < 200) begin
                @(posedge HCLK_S);

                if (HREADY_S_out === 1'b1 &&
                    DUT.u_sync_up_controller.state == 4'd5) begin
                    #1;

                    if (DUT.addr_reg === address_b &&
                        DUT.trans_reg === 2'b10 &&
                        DUT.write_reg === write_b &&
                        DUT.size_reg === size_b) begin
                        next_address_accepted = 1'b1;
                    end
                end

                timeout = timeout + 1;
            end

            if (!next_address_accepted) begin
                $display("PIPELINE ERROR: Address B was not accepted");
                error_count = error_count + 1;
            end
            else begin
                // At this point transfer A must have reached the
                // downstream interface exactly once.
                if (address_count != base_address_count + 1 ||
                    data_count != base_data_count + 1 ||
                    last_address !== address_a ||
                    last_write_direction !== write_a ||
                    last_transfer_size !== size_a) begin
                    $display("PIPELINE ERROR: Transfer A address/control mismatch");
                    error_count = error_count + 1;
                end

                if (write_a && last_write_data !== write_data_a) begin
                    $display("PIPELINE ERROR: Transfer A write-data mismatch");
                    error_count = error_count + 1;
                end

                if (!write_a && last_read_data !== read_data_a) begin
                    $display("PIPELINE ERROR: Transfer A read-data mismatch");
                    error_count = error_count + 1;
                end

                // Address B has been accepted. Its data phase now
                // follows; present B's write data on the next cycle.
                @(negedge HCLK_S);
                HSEL_S   = 1'b0;
                HTRANS_S = 2'b00;
                HWDATA_S = write_data_b;
                HRDATA_M = read_data_b;
            end

            if (next_address_accepted) begin
                wait_for_completion();
                repeat (3) @(negedge HCLK_S);

                if (address_count != base_address_count + 2 ||
                    data_count != base_data_count + 2 ||
                    last_address !== address_b ||
                    last_write_direction !== write_b ||
                    last_transfer_size !== size_b) begin
                    $display("PIPELINE ERROR: Transfer B address/control mismatch");
                    error_count = error_count + 1;
                end

                if (write_b && last_write_data !== write_data_b) begin
                    $display("PIPELINE ERROR: Transfer B write-data mismatch");
                    error_count = error_count + 1;
                end

                if (!write_b && last_read_data !== read_data_b) begin
                    $display("PIPELINE ERROR: Transfer B read-data mismatch");
                    error_count = error_count + 1;
                end
            end
            else begin
                // Return the bus to idle if the expected handoff failed.
                @(negedge HCLK_S);
                HSEL_S = 1'b0;
                HTRANS_S = 2'b00;
                HREADY_M = 1'b1;
            end

            if (error_count == base_error_count &&
                next_address_accepted &&
                address_count == base_address_count + 2 &&
                data_count == base_data_count + 2 &&
                HRESP_S == 2'b00) begin
                $display("PIPELINED PAIR PASSED: A=%h B=%h", address_a, address_b);
            end
            else begin
                $display("PIPELINED PAIR FAILED: A=%h B=%h", address_a, address_b);
            end
        end
    endtask

    //============================================================
    // 15. MAIN VERIFICATION SEQUENCE
    // Initializes the testbench signals and counters, executes all verification stages (Stage 1 onwards), and displays the final PASS/FAIL results.
    //============================================================

    initial begin

        // Initialize counters
        address_count = 0;
        data_count = 0;
        error_count = 0;
        error_response_count = 0;

        address_wait_count = 0;
        error_first_cycle_seen = 1'b0;
        data_wait_count = 0;

        test_pass_count = 0;
        test_fail_count = 0;

        data_phase_pending = 0;

        last_address = 0;
        last_write_data = 0;
        last_read_data = 0;
        last_write_direction = 1'b0;
        last_transfer_size = 3'b010;

        first_error_ready = 0;
        second_error_ready = 0;

        // Initialize upstream interface
        HSEL_S   = 0;
        HADDR_S  = 0;
        HTRANS_S = 0;
        HWRITE_S = 0;
        HSIZE_S  = 3'b010;
        HBURST_S = 3'b000;
        HPROT_S  = 4'b0101;
        HWDATA_S = 0;

        HREADY_M = 1;
        HRESP_M  = 2'b00;
        HRDATA_M = 32'h5A5AA5A5;

        HRESETn = 0;

        $display("");
        $display("==============================================");
        $display(" AHB-TO-AHB BRIDGE VERIFICATION STARTED");
        $display(" SOURCE CLOCK      : 100 MHz");
        $display(" DESTINATION CLOCK : 200 MHz");
        $display(" CLOCK RELATION    : SYNCHRONOUS 1:2");
        $display("==============================================");

        reset_dut();

        //========================================================
        // STAGE 1: RESET AND IDLE
        //========================================================

        $display("\nSTAGE 1: RESET AND IDLE");

        if (HREADY_S_out === 1'b1 &&
            HRESP_S === 2'b00 &&
            HTRANS_M === 2'b00 &&
            HRDATA_S === 32'b0) begin

            report_test("STAGE 1 RESET/IDLE", 1'b1);

        end
        else begin
            report_test("STAGE 1 RESET/IDLE", 1'b0);
        end

        //========================================================
        // STAGE 2: SINGLE WRITE
        //========================================================

        $display("\nSTAGE 2: SINGLE WRITE");

        before_address_count = address_count;
        before_data_count = data_count;

        run_write(
            32'h00000200,
            3'b010,
            32'h76543210
        );

        report_test(
            "STAGE 2 SINGLE WRITE",
            address_count == before_address_count + 1 &&
            data_count == before_data_count + 1 &&
            HRESP_S == 2'b00
        );
      
        //========================================================
        // STAGE 2A: MULTIPLE WRITE TRANSFERS
        //========================================================

        $display("\nSTAGE 2A: MULTIPLE WRITE TRANSFERS");

        before_address_count = address_count;
        before_data_count = data_count;

        run_write(32'h00000200, 3'b000, 32'h10293847);
        run_write(32'h00000208, 3'b001, 32'h56473829);
		run_write(32'h0000020C, 3'b010, 32'hA1B2C3D4);

        report_test(
            "STAGE 2A MULTIPLE WRITES",
            address_count == before_address_count + 3 &&
            data_count == before_data_count + 3 &&
            HRESP_S == 2'b00
        );

        //========================================================
        // STAGE 3: BYTE / HALFWORD / WORD
        //========================================================

        $display("\nSTAGE 3: TRANSFER SIZES");

        before_address_count = address_count;
        before_data_count = data_count;

      run_write(32'h00000200, 3'b000, 32'h13579BDF);
      run_write(32'h00000206, 3'b001, 32'h2468ACE0);
      run_write(32'h00000208, 3'b010, 32'h0BADF00D);

        report_test(
            "STAGE 3 TRANSFER SIZES",
            address_count == before_address_count + 3 &&
            data_count == before_data_count + 3
        );

        //========================================================
        // STAGE 4: DOWNSTREAM WAIT STATES
        //========================================================

        $display("\nSTAGE 4: DOWNSTREAM WAIT STATES");

        before_address_count = address_count;
        before_data_count = data_count;

        address_wait_count = 0;
        data_wait_count = 0;

        // Stall address phase
        HREADY_M = 1'b0;

        start_transfer(
            32'h00000210,
            1'b1,
            3'b010,
            3'b000,
            2'b10,
            32'h24681357
        );

        wait (HTRANS_M[1] === 1'b1);

        saved_address = HADDR_M;
        saved_trans = HTRANS_M;

        repeat (4) begin
            @(negedge HCLK_M);

            if (HADDR_M !== saved_address ||
                HTRANS_M !== saved_trans) begin

                error_count = error_count + 1;
                $display("ERROR: Address/control changed during wait");

            end
        end

        // Accept address
        @(negedge HCLK_M);
        HREADY_M = 1'b1;

        // Stall write data phase
        @(negedge HCLK_M);
        HREADY_M = 1'b0;

        saved_write_data = HWDATA_M;

        repeat (4) begin
            @(negedge HCLK_M);

            if (HWDATA_M !== saved_write_data) begin
                error_count = error_count + 1;
                $display("ERROR: Write data changed during wait");
            end
        end

        // Complete data phase
        @(negedge HCLK_M);
        HREADY_M = 1'b1;

        wait_for_completion();

        repeat (3) @(negedge HCLK_S);

        report_test(
            "STAGE 4 WAIT STATES",
            address_count == before_address_count + 1 &&
            data_count == before_data_count + 1 &&
            address_wait_count >= 2 &&
            data_wait_count >= 2 &&
            HRESP_S == 2'b00
        );

        //========================================================
        // STAGE 5: DOWNSTREAM ERROR RESPONSE
        //========================================================

        $display("\nSTAGE 5: DOWNSTREAM ERROR RESPONSE");

        reset_dut();

        before_address_count = address_count;
        before_data_count = data_count;
        before_error_count = error_response_count;

        HRESP_M = 2'b01;

        start_transfer(
            32'h00000214,
            1'b1,
            3'b010,
            3'b000,
            2'b10,
            32'h76543210
        );

        wait_for_completion();

        repeat (3) @(negedge HCLK_S);

        HRESP_M = 2'b00;

        report_test(
            "STAGE 5 ERROR RESPONSE",
            address_count == before_address_count + 1 &&
            data_count == before_data_count + 1 &&
            error_response_count == before_error_count + 2 &&
            first_error_ready == 1'b0 &&
            second_error_ready == 1'b1
        );

        //========================================================
        // STAGE 6: BACK-TO-BACK TRANSACTIONS
        //========================================================

        $display("\nSTAGE 6: BACK-TO-BACK TRANSACTIONS");

        reset_dut();

        before_address_count = address_count;
        before_data_count = data_count;

        run_write(32'h00000220, 3'b010, 32'h0F1E2D3C);
        run_write(32'h00000224, 3'b010, 32'h4B5A6978);
        run_write(32'h00000228, 3'b010, 32'h89ABC012);

        report_test(
            "STAGE 6 BACK-TO-BACK",
            address_count == before_address_count + 3 &&
            data_count == before_data_count + 3
        );

        //========================================================
        // STAGE 7A: IDLE AND BUSY
        //========================================================

        $display("\nSTAGE 7A: IDLE AND BUSY");

        reset_dut();

        before_address_count = address_count;

        // IDLE
        @(negedge HCLK_S);
        HSEL_S = 1'b1;
        HADDR_S = 32'h00000230;
        HTRANS_S = 2'b00;

        repeat (3) @(negedge HCLK_S);

        // BUSY
        HTRANS_S = 2'b01;

        repeat (3) @(negedge HCLK_S);

        HSEL_S = 1'b0;
        HTRANS_S = 2'b00;

        repeat (5) @(negedge HCLK_S);

        report_test(
            "STAGE 7A IDLE/BUSY",
            address_count == before_address_count
        );

        //========================================================
        // STAGE 7B: SEQ TRANSFER REJECTION
        //========================================================

        $display("\nSTAGE 7B: SEQ TRANSFER");

        reset_dut();

        before_address_count = address_count;
        before_error_count = error_response_count;

        run_local_error(
            32'h00000220,
            2'b11,
            3'b010,
            3'b000
        );

        report_test(
            "STAGE 7B SEQ REJECTION",
            address_count == before_address_count &&
            error_response_count == before_error_count + 2
        );

        //========================================================
        // STAGE 7C: UNSUPPORTED BURSTS
        //========================================================

		$display("\nSTAGE 7C: UNSUPPORTED BURSTS");

		reset_dut();

		stage_before_address_count = address_count;
		stage_before_error_count   = error_response_count;

		// INCR
		run_local_error(32'h00000240, 2'b10, 3'b010, 3'b001);

		// WRAP4
		run_local_error(32'h00000244, 2'b10, 3'b010, 3'b010);

		// INCR4
		run_local_error(32'h00000248, 2'b10, 3'b010, 3'b011);

		// WRAP8
		run_local_error(32'h0000024C, 2'b10, 3'b010, 3'b100);

		// INCR8
		run_local_error(32'h00000250, 2'b10, 3'b010, 3'b101);

		// WRAP16
		run_local_error(32'h00000254, 2'b10, 3'b010, 3'b110);

		// INCR16
		run_local_error(32'h00000258, 2'b10, 3'b010, 3'b111);

		report_test(
    	"STAGE 7C BURST REJECTION",
    	address_count == stage_before_address_count &&
    	error_response_count == stage_before_error_count + 14
);
        //========================================================
        // STAGE 7D: UNSUPPORTED TRANSFER SIZES
        //========================================================

        $display("\nSTAGE 7D: UNSUPPORTED SIZES");

        reset_dut();

        stage_before_address_count = address_count;
		stage_before_error_count = error_response_count;

        run_local_error(32'h00000260, 2'b10, 3'b011, 3'b000);
        run_local_error(32'h00000264, 2'b10, 3'b100, 3'b000);
        run_local_error(32'h00000268, 2'b10, 3'b101, 3'b000);
        run_local_error(32'h0000026C, 2'b10, 3'b110, 3'b000);
        run_local_error(32'h00000270, 2'b10, 3'b111, 3'b000);

        report_test(
    	"STAGE 7D SIZE REJECTION",
    	address_count == stage_before_address_count &&
    	error_response_count == stage_before_error_count + 10
);

        //========================================================
        // STAGE 7E: ADDRESS ALIGNMENT
        //========================================================

        $display("\nSTAGE 7E: ADDRESS ALIGNMENT");

        reset_dut();

        stage_before_address_count = address_count;
		stage_before_error_count = error_response_count;

        // Valid byte transfer
        run_write(32'h00000205, 3'b000, 32'h0000005C);

        // Invalid halfword alignment
        run_local_error(32'h00000205, 2'b10, 3'b001, 3'b000);

        // Valid halfword alignment
      run_write(32'h00000206, 3'b001, 32'h0000D00D);

        // Invalid word alignment
        run_local_error(32'h00000222, 2'b10, 3'b010, 3'b000);

        // Valid word alignment
        run_write(32'h00000228, 3'b010, 32'h76543210);

        report_test(
    	"STAGE 7E ALIGNMENT",
    	address_count == stage_before_address_count + 3 &&
    	error_response_count == stage_before_error_count + 4
);

        //========================================================
        // STAGE 8A: RESET DURING IDLE
        //========================================================

        $display("\nSTAGE 8A: RESET DURING IDLE");

        reset_dut();

        report_test(
            "STAGE 8A RESET IDLE",
            HREADY_S_out == 1'b1 &&
            HRESP_S == 2'b00 &&
            HTRANS_M == 2'b00
        );

        //========================================================
        // STAGE 8B: RESET DURING ACTIVE ADDRESS WAIT
        //========================================================

        $display("\nSTAGE 8B: RESET DURING ACTIVE TRANSACTION");

        reset_dut();

        before_address_count = address_count;

        HREADY_M = 1'b0;

        start_transfer(
            32'h00000224,
            1'b1,
            3'b010,
            3'b000,
            2'b10,
            32'h0C0D0E0F
        );

        wait (HTRANS_M[1] === 1'b1);

        reset_dut();

        HREADY_M = 1'b1;

        report_test(
            "STAGE 8B ACTIVE RESET",
            HREADY_S_out == 1'b1 &&
            HRESP_S == 2'b00 &&
            HTRANS_M == 2'b00 &&
            address_count == before_address_count
        );

        //========================================================
        // STAGE 8C: RESET DURING DOWNSTREAM WAIT
        //========================================================

        $display("\nSTAGE 8C: RESET DURING DOWNSTREAM WAIT");

        reset_dut();

        HREADY_M = 1'b0;

        start_transfer(
            32'h00000228,
            1'b1,
            3'b010,
            3'b000,
            2'b10,
            32'h10203040
        );

        wait (HTRANS_M[1] === 1'b1);

        repeat (2) @(negedge HCLK_M);

        reset_dut();

        HREADY_M = 1'b1;

        report_test(
            "STAGE 8C WAIT RESET",
            HREADY_S_out == 1'b1 &&
            HRESP_S == 2'b00 &&
            HTRANS_M == 2'b00
        );

        //========================================================
        // STAGE 8D: RESET DURING UPSTREAM ERROR
        //========================================================

        $display("\nSTAGE 8D: RESET DURING ERROR RESPONSE");

        reset_dut();

        start_transfer(
            32'h00000230,
            1'b1,
            3'b010,
            3'b000,
            2'b11,
            32'h5A6B7C8D
        );

        wait (HRESP_S === 2'b01 &&
              HREADY_S_out === 1'b0);

        reset_dut();

        report_test(
            "STAGE 8D ERROR RESET",
            HREADY_S_out == 1'b1 &&
            HRESP_S == 2'b00
        );

        //========================================================
        // STAGE 8E: RECOVERY AFTER RESET
        //========================================================

        $display("\nSTAGE 8E: RECOVERY AFTER RESET");

        reset_dut();

        before_address_count = address_count;
        before_data_count = data_count;

        run_write(
            32'h00000240,
            3'b010,
            32'h9876ABCD
        );

        report_test(
            "STAGE 8E RESET RECOVERY",
            address_count == before_address_count + 1 &&
            data_count == before_data_count + 1 &&
            HRESP_S == 2'b00
        );

        //========================================================
        // STAGE 9A: ADDRESS BACKPRESSURE
        //========================================================

        $display("\nSTAGE 9A: ADDRESS BACKPRESSURE");

        reset_dut();

        before_address_count = address_count;

        HREADY_M = 1'b0;

        start_transfer(
            32'h00000300,
            1'b1,
            3'b010,
            3'b000,
            2'b10,
            32'h10293847
        );

        wait (HTRANS_M[1] === 1'b1);

        saved_address = HADDR_M;
        saved_trans = HTRANS_M;

        repeat (3) begin
            @(negedge HCLK_M);

            if (HADDR_M !== saved_address ||
                HTRANS_M !== saved_trans) begin

                error_count = error_count + 1;
                $display("ERROR 9A: Address/control changed");
            end
        end

        @(negedge HCLK_M);
        HREADY_M = 1'b1;

        wait_for_completion();

        report_test(
            "STAGE 9A ADDRESS STABILITY",
            address_count == before_address_count + 1
        );

        //========================================================
        // STAGE 9B: WRITE DATA BACKPRESSURE
        //========================================================

        $display("\nSTAGE 9B: WRITE DATA BACKPRESSURE");

	reset_dut();

	before_address_count = address_count;
	before_data_count = data_count;

	start_transfer(
    	32'h00000304,
    	1'b1,
    	3'b010,
    	3'b000,
    	2'b10,
    	32'h9876ABCD
		);

	wait (HTRANS_M[1] === 1'b1);

	// Accept address phase
	@(negedge HCLK_M);
	HREADY_M = 1'b1;

	// Stall data phase
	@(negedge HCLK_M);
	HREADY_M = 1'b0;

	saved_write_data = HWDATA_M;

	repeat (3) begin
    	@(negedge HCLK_M);

    		if (HWDATA_M !== saved_write_data) begin
        	error_count = error_count + 1;
        	$display("ERROR 9B: Write data changed");
    	end
	end

		@(negedge HCLK_M);
		HREADY_M = 1'b1;

	wait_for_completion();

	report_test(
    	"STAGE 9B DATA STABILITY",
    	address_count == before_address_count + 1 &&
    	data_count == before_data_count + 1 &&
    	last_write_data == 32'h9876ABCD
);
        //========================================================
        // STAGE 9C: REQUEST HANDSHAKE
        //========================================================

        $display("\nSTAGE 9C: REQUEST HANDSHAKE");

        reset_dut();

        start_transfer(
            32'h00000308,
            1'b1,
            3'b010,
            3'b000,
            2'b10,
            32'h76543210
        );

        begin : REQUEST_CHECK

            integer timeout;
            logic [76:0] saved_payload;

            timeout = 0;

            while (DUT.req_valid !== 1'b1 &&
                   timeout < 50) begin

                @(negedge HCLK_S);
                timeout = timeout + 1;

            end

            if (timeout >= 50) begin
                error_count = error_count + 1;
                $display("ERROR 9C: Request-valid timeout");
            end
            else begin

                saved_payload = DUT.request_buffer_data;

                timeout = 0;

                while (DUT.req_ack_S !== 1'b1 &&
                       timeout < 50) begin

                    @(negedge HCLK_S);

                    if (DUT.request_buffer_data !== saved_payload) begin
                        error_count = error_count + 1;
                        $display("ERROR 9C: Request payload changed");
                    end

                    timeout = timeout + 1;

                end

                if (timeout >= 50) begin
                    error_count = error_count + 1;
                    $display("ERROR 9C: Request acknowledgement timeout");
                end
                else begin
                    $display("PASS 9C: Request acknowledged");
                end

            end

        end

        wait_for_completion();

        report_test(
            "STAGE 9C REQUEST HANDSHAKE",
            HRESP_S == 2'b00
        );

        //========================================================
        // STAGE 9D: RESPONSE HANDSHAKE AND STABILITY
        //========================================================

        $display("\nSTAGE 9D: RESPONSE HANDSHAKE");

        reset_dut();

        HRDATA_M = 32'h6D3C2B1A;

        start_transfer(
            32'h0000030C,
            1'b0,
            3'b010,
            3'b000,
            2'b10,
            32'b0
        );

        begin : RESPONSE_CHECK

            integer timeout;
            logic [31:0] saved_response_data;
            logic [1:0] saved_response_code;

            timeout = 0;

            while (DUT.response_valid !== 1'b1 &&
                   timeout < 150) begin

                @(negedge HCLK_S);
                timeout = timeout + 1;

            end

            if (timeout >= 150) begin
                error_count = error_count + 1;
                $display("ERROR 9D: Response-valid timeout");
            end
            else begin

                saved_response_data = DUT.response_data;
                saved_response_code = DUT.response_code;

                repeat (2) begin
                    @(negedge HCLK_M);

                    if (DUT.response_data !== saved_response_data ||
                        DUT.response_code !== saved_response_code) begin

                        error_count = error_count + 1;
                        $display("ERROR 9D: Response payload changed");

                    end
                end

                if (saved_response_data !== 32'h6D3C2B1A) begin
                    error_count = error_count + 1;
                    $display("ERROR 9D: Response data mismatch");
                end
                else begin
                    $display("PASS 9D: Response payload stable");
                end

            end

        end

        begin : WAIT_FOR_READ_RESPONSE

    integer timeout;

    timeout = 0;

    while (!(HRDATA_S === 32'h6D3C2B1A &&
             HREADY_S_out === 1'b1) &&
             timeout < 150) begin

        @(negedge HCLK_S);
        timeout = timeout + 1;
    end

    #1;

    if (timeout >= 150) begin
        $display("FAIL 9D: Upstream read response timeout");
        error_count = error_count + 1;
    end
    else begin
        $display("PASS 9D: Upstream read response received");
    end

end

        report_test(
            "STAGE 9D RESPONSE HANDSHAKE",
            HRDATA_S == 32'h6D3C2B1A &&
            HRESP_S == 2'b00
        );

        //========================================================
        // STAGE 9E: AHB PIPELINED COMPLETION / NEXT-ADDRESS ACCEPT
        //========================================================

        $display("\nSTAGE 9E: RESPONSE COMPLETION / NEXT ADDRESS ACCEPT");

        reset_dut();

        before_address_count = address_count;
        before_data_count = data_count;

        // Start transfer 1. Its response will be delayed by the bridge.
        start_transfer(
            32'h00000310,
            1'b1,
            3'b010,
            3'b000,
            2'b10,
            32'hC3D2E1F0
        );

        // Wait until transfer 1 is stalled upstream.
            begin : WAIT_STALL
            integer t;
            t = 0;
            while (HREADY_S_out !== 1'b0 && t < 150) begin
                @(negedge HCLK_S);
                t = t + 1;
            end
        end
        // Present transfer 2 immediately after detecting upstream wait.
        
        HSEL_S   = 1'b1;
        HADDR_S  = 32'h00000314;
        HTRANS_S = 2'b10;
        HWRITE_S = 1'b1;
        HSIZE_S  = 3'b010;
        HBURST_S = 3'b000;
        HPROT_S  = 4'b0101;

        // Wait for the response-completion cycle.
        // Check the second address before the accepting rising edge.
        begin : CHECK_NEXT_ADDRESS_ACCEPT

            integer timeout;

            timeout = 0;

            while (HREADY_S_out !== 1'b1 && timeout < 150) begin
                @(negedge HCLK_S);
                timeout = timeout + 1;
            end

            #1;

            $display(
                "9E ACCEPT CHECK: HREADY=%b HSEL=%b HTRANS=%b ADDR=%h",
                HREADY_S_out,
                HSEL_S,
                HTRANS_S,
                HADDR_S
            );

                        if (timeout >= 150 ||
                HSEL_S !== 1'b1 ||
                HTRANS_S !== 2'b10 ||
                HREADY_S_out !== 1'b1) begin

                $display("ERROR 9E: Next address not ready for acceptance");
                error_count = error_count + 1;

            end
            else begin

                // Sample signals at the accepting rising edge,
                // before nonblocking assignments update the FSM.
                @(posedge HCLK_S);

                $display(
                    "[9E PRE-EDGE] STATE=%0d HREADY=%b HREADY_IN=%b HSEL=%b HTRANS=%b ACCEPT=%b CAPTURE=%b SUPPORTED=%b ADDR=%h",
                    DUT.u_sync_up_controller.state,
                    HREADY_S_out,
                    HREADY_S_in,
                    HSEL_S,
                    HTRANS_S,
                    DUT.address_accept,
                    DUT.capture_address,
                    DUT.transfer_supported,
                    HADDR_S
                );

                // Allow nonblocking assignments to complete.
                #1;

                $display(
                    "[9E POST-EDGE] STATE=%0d ADDR_REG=%h",
                    DUT.u_sync_up_controller.state,
                    DUT.addr_reg
                );

                if (DUT.addr_reg !== 32'h00000314 ||
                    DUT.u_sync_up_controller.state !== 4'd1) begin

                    $display("ERROR 9E: Second address was NOT captured");
                    error_count = error_count + 1;

                end
                else begin

                    $display("PASS 9E: Second address captured successfully");

                end
            end
            end  // Closes CHECK_NEXT_ADDRESS_ACCEPT

        // Transfer 2 is now in its write-data phase.
        @(negedge HCLK_S);
        HSEL_S   = 1'b0;
        HTRANS_S = 2'b00;
        HWDATA_S = 32'hE1F2A3B4;
        wait_for_completion();
        repeat (3) @(negedge HCLK_S);

        report_test(
            "STAGE 9E PIPELINED NEXT-ADDRESS ACCEPT",
            address_count == before_address_count + 2 &&
            data_count == before_data_count + 2 &&
            last_address == 32'h00000314 &&
            last_write_data == 32'hE1F2A3B4 &&
            HRESP_S == 2'b00
        );

        //========================================================
        // STAGE 10A: BACK-TO-BACK WRITE PIPELINING
        //========================================================

        $display("\nSTAGE 10A: BACK-TO-BACK WRITE PIPELINING");

        run_pipelined_pair(
            32'h00000600, 1'b1, 3'b010, 32'h1A2B3C4D, 32'b0,
            32'h00000604, 1'b1, 3'b010, 32'h2B3C4D5E, 32'b0,
            1'b0
        );

        report_test(
            "STAGE 10A BACK-TO-BACK WRITES",
            error_count == 0 &&
            HRESP_S == 2'b00
        );

        //========================================================
        // STAGE 10B: BACK-TO-BACK READ PIPELINING
        //========================================================

        $display("\nSTAGE 10B: BACK-TO-BACK READ PIPELINING");

        run_pipelined_pair(
            32'h00000610, 1'b0, 3'b010, 32'b0, 32'h0A1B2C3D,
            32'h00000614, 1'b0, 3'b010, 32'b0, 32'h4D3C2B1A,
            1'b0
        );

        report_test(
            "STAGE 10B BACK-TO-BACK READS",
            error_count == 0 &&
            HRESP_S == 2'b00 &&
            last_address == 32'h00000614 &&
            last_read_data == 32'h4D3C2B1A
        );

        //========================================================
        // STAGE 10C: READ FOLLOWED BY WRITE
        //========================================================

        $display("\nSTAGE 10C: READ FOLLOWED BY WRITE");

        run_pipelined_pair(
            32'h00000620, 1'b0, 3'b010, 32'b0, 32'h9876ABCD,
            32'h00000624, 1'b1, 3'b010, 32'hC001D00D, 32'b0,
            1'b0
        );

        report_test(
            "STAGE 10C READ THEN WRITE",
            error_count == 0 &&
            HRESP_S == 2'b00 &&
            last_address == 32'h00000624 &&
            last_write_direction == 1'b1 &&
            last_write_data == 32'hC001D00D
        );

        //========================================================
        // STAGE 10D: PIPELINING WITH DOWNSTREAM ADDRESS WAIT
        //========================================================

        $display("\nSTAGE 10D: PIPELINING WITH WAIT STATES");

        address_wait_count = 0;

        run_pipelined_pair(
            32'h00000630, 1'b1, 3'b010, 32'h31415926, 32'b0,
            32'h00000634, 1'b1, 3'b010, 32'h27182818, 32'b0,
            1'b1
        );

        report_test(
            "STAGE 10D PIPELINING WITH WAIT",
            error_count == 0 &&
            HRESP_S == 2'b00 &&
            address_wait_count >= 3 &&
            last_address == 32'h00000634 &&
            last_write_data == 32'h27182818
        );

        //========================================================
        // STAGE 10E: ADDRESS / CONTROL / DATA ASSOCIATION
        // Different transfer sizes and unique data patterns.
        //========================================================

        $display("\nSTAGE 10E: ADDRESS AND DATA ASSOCIATION");

        run_pipelined_pair(
            32'h00000640, 1'b1, 3'b001, 32'h00005A3C, 32'b0,
            32'h00000644, 1'b1, 3'b010, 32'h5E6F7081, 32'b0,
            1'b0
        );

        report_test(
            "STAGE 10E ADDRESS DATA ASSOCIATION",
            error_count == 0 &&
            HRESP_S == 2'b00 &&
            last_address == 32'h00000644 &&
            last_write_direction == 1'b1 &&
            last_transfer_size == 3'b010 &&
            last_write_data == 32'h5E6F7081
        );
      
        // CUSTOM ADDRESS AND DATA TEST

$display("\nCUSTOM ADDRESS AND DATA TEST");

before_address_count = address_count;
before_data_count = data_count;

run_write(32'h00003000, 3'b010, 32'h76543210);
run_write(32'h00003004, 3'b010, 32'h13572468);
run_write(32'h00003008, 3'b010, 32'h89ABCDEF);
run_write(32'h00004001, 3'b000, 32'h7654AB10);
run_write(32'h00004004, 3'b001, 32'h89ABC012);
run_write(32'h00004008, 3'b010, 32'h6D3C2B1A);

report_test(
    "CUSTOM ADDRESS DATA TEST",
    address_count == before_address_count + 6 &&
    data_count == before_data_count + 6 &&
    HRESP_S == 2'b00
);

        //========================================================
        // FINAL SUMMARY
        //========================================================

        $display("");
        $display("==============================================");
        $display("       FINAL VERIFICATION SUMMARY");
        $display("==============================================");

        $display("Test cases passed        : %0d", test_pass_count);
        $display("Test cases failed        : %0d", test_fail_count);
        $display("Monitor errors           : %0d", error_count);

        $display("==============================================");

        $finish;

    end

    //===========================================================
    // 15. GLOBAL TIMEOUT
    //===========================================================

    initial begin
        #1000000;
        $display("ERROR: GLOBAL TESTBENCH TIMEOUT");
        $finish;
    end
endmodule