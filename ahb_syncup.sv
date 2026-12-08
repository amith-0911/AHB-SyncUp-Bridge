// Code your design here
`timescale 1ns/1ps

//============================================================
// MODULE 1: TRANSACTION BUFFER
// Temporarily stores the AHB request and response data during bridge operation.
// Request: written in HCLK_S domain, read in HCLK_M domain.
// Response: written in HCLK_M domain, read in HCLK_S domain.
// Request payload width = 77 bits.
//============================================================
module transaction_buffer (
    input  logic HCLK_S,
    input  logic HCLK_M,
    input  logic HRESETn,

    input  logic req_wr_en,
    input  logic [76:0] req_wr_data,
    output logic [76:0] req_data,

    input  logic rsp_wr_en,
    input  logic [33:0] rsp_wr_data,
    output logic [33:0] rsp_data
);

    logic [76:0] request_reg;//77-bit register: 32-bit address + 2-bit HTRANS + 1-bit HWRITE + 3-bit HSIZE + 3-bit HBURST + 4-bit HPROT + 32-bit HWDATA.
    logic [33:0] response_reg;//34-bit register: 32-bit HRDATA + 2-bit HRESP
  
// always_ff is used to describe sequential logic triggered by a clock edge
    always_ff @(posedge HCLK_S or negedge HRESETn) begin
        if (!HRESETn)
            request_reg <= '0;           //'0 means fill all bits of the destination with zero so request_reg <= '0; sets all 77 bits of request_reg to 0.
        else if (req_wr_en)
            request_reg <= req_wr_data;  // Updates request_reg on the clock edge
    end

    always_ff @(posedge HCLK_M or negedge HRESETn) begin // Update response register on fast clock edge or reset
    	if (!HRESETn)
        	response_reg <= '0;          // Clear response register during active-low reset
    	else if (rsp_wr_en)
        	response_reg <= rsp_wr_data; // Store response data when write enable is high
	end
    assign req_data = request_reg;		// Continuously transfers request register data to req_data
    assign rsp_data = response_reg;		// Continuously transfers response register data to rsp_data

endmodule


//============================================================
// MODULE 2: REQUEST HANDSHAKE
// Synchronizes request and acknowledgement signals between the 100 MHz and 200 MHz clock domains.
// Payload is held stable while request is outstanding.
//============================================================
module request_handshake (
    input  logic HCLK_S,
    input  logic HCLK_M,
    input  logic HRESETn,

    input  logic req_valid_S,
    output logic req_ack_S,

    output logic req_valid_M,
    input  logic req_ack_M
);

    logic valid_meta_M; // First-stage synchronizer for request-valid signal in the 200 MHz domain.
	logic valid_sync_M; // Second-stage synchronizer for request-valid signal in the 200 MHz domain.

	logic ack_meta_S;   // First-stage synchronizer for acknowledgement in the 100 MHz domain.
	logic ack_sync_S;   // Second-stage synchronizer for acknowledgement in the 100 MHz domain.
    always_ff @(posedge HCLK_M or negedge HRESETn) begin
        if (!HRESETn) begin
    		valid_meta_M <= 1'b0;  // Clear first synchronizer stage during reset
    		valid_sync_M <= 1'b0;  // Clear second synchronizer stage during reset
		end
		else begin
    		valid_meta_M <= req_valid_S;  // Capture request-valid signal in first stage
    		valid_sync_M <= valid_meta_M; // Synchronize request-valid signal through second stage
		end
    end

    always_ff @(posedge HCLK_S or negedge HRESETn) begin
        if (!HRESETn) begin
            ack_meta_S <= 1'b0;
            ack_sync_S <= 1'b0;
        end else begin
            ack_meta_S <= req_ack_M;
            ack_sync_S <= ack_meta_S;
        end
    end

    assign req_valid_M = valid_sync_M;
    assign req_ack_S   = ack_sync_S;

endmodule


//============================================================
// MODULE 3: AHB SLAVE INTERFACE
// Receives and captures address, control, and write data from the upstream AHB master
//============================================================
module ahb_slave_if (
    input  logic HCLK_S,
    input  logic HRESETn,

    input  logic HSEL_S,
    input  logic [31:0] HADDR_S,
    input  logic [1:0] HTRANS_S,
    input  logic HWRITE_S,
    input  logic [2:0] HSIZE_S,
    input  logic [2:0] HBURST_S,
    input  logic [3:0] HPROT_S,
    input  logic [31:0] HWDATA_S,

    input  logic capture_address,
    input  logic capture_write_data,

    output logic [31:0] addr_reg,
    output logic [1:0] trans_reg,
    output logic write_reg,
    output logic [2:0] size_reg,
    output logic [2:0] burst_reg,
    output logic [3:0] prot_reg,
    output logic [31:0] wdata_reg
);

    always_ff @(posedge HCLK_S or negedge HRESETn) begin
        if (!HRESETn) begin
            addr_reg  <= 32'b0;
            trans_reg <= 2'b00;
            write_reg <= 1'b0;
            size_reg  <= 3'b010;
            burst_reg <= 3'b000;
            prot_reg  <= 4'b0;
            wdata_reg <= 32'b0;
        end else begin

        if (capture_address) begin
    		addr_reg  <= HADDR_S;  // Capture the upstream transfer address.
    		trans_reg <= HTRANS_S; // Capture the AHB transfer type.
    		write_reg <= HWRITE_S; // Capture the read/write control.
    		size_reg  <= HSIZE_S;  // Capture the transfer size.
    		burst_reg <= HBURST_S;// Capture the burst type.
    		prot_reg  <= HPROT_S;  // Capture the protection attributes.
		end

		if (capture_write_data)
    		wdata_reg <= HWDATA_S; // Capture the upstream write data.
        end
    end

endmodule


//============================================================
// MODULE 4: AHB MASTER INTERFACE
// Downstream FSM Controls downstream AHB operations using a 3-state FSM
// Generates downstream AHB master signals and communicates with the destination AHB slave
//============================================================
module ahb_master_if (
    input  logic HCLK_M,
    input  logic HRESETn,

    input  logic start_transfer,

    input  logic [31:0] addr_in,
    input  logic [1:0] trans_in,
    input  logic write_in,
    input  logic [2:0] size_in,
    input  logic [2:0] burst_in,
    input  logic [3:0] prot_in,
    input  logic [31:0] wdata_in,

    input  logic HREADY_M,
    input  logic [1:0] HRESP_M,
    input  logic [31:0] HRDATA_M,

    output logic [31:0] HADDR_M,
    output logic [1:0] HTRANS_M,
    output logic HWRITE_M,
    output logic [2:0] HSIZE_M,
    output logic [2:0] HBURST_M,
    output logic [3:0] HPROT_M,
    output logic [31:0] HWDATA_M,

    output logic req_ack_M,
    output logic transfer_done,
    output logic [31:0] read_data,
    output logic [1:0] response
);

    typedef enum logic [1:0] {  // Defines a 2-bit enumerated type for the master FSM
    	M_IDLE,                 // Master interface is in idle state
    	M_ADDRESS,              // Master interface handles the address phase
    	M_DATA                  // Master interface handles the data phase
	} master_state_t;           // Names the custom state data type

  master_state_t state;       // Stores the current state of the master FSM (DS)

    always_ff @(posedge HCLK_M or negedge HRESETn) begin
        if (!HRESETn) begin
            state         <= M_IDLE;
            HADDR_M       <= 32'b0;
            HTRANS_M      <= 2'b00;
            HWRITE_M      <= 1'b0;
            HSIZE_M       <= 3'b010;
            HBURST_M      <= 3'b000;
            HPROT_M       <= 4'b0;
            HWDATA_M      <= 32'b0;
            req_ack_M     <= 1'b0;
            transfer_done <= 1'b0;
            read_data     <= 32'b0;
            response      <= 2'b00;
        end else begin

            transfer_done <= 1'b0;

            case (state)

                M_IDLE: begin
    			HTRANS_M <= 2'b00;

    			// Accept a request only once.
    			if (start_transfer && !req_ack_M) begin
        			HADDR_M   <= addr_in;       // IMPORTANT: missing assignment
       				HTRANS_M  <= trans_in;
        			HWRITE_M  <= write_in;
        			HSIZE_M   <= size_in;
        			HBURST_M  <= burst_in;
        			HPROT_M   <= prot_in;
        			HWDATA_M  <= wdata_in;

        			req_ack_M <= 1'b1;
        			state     <= M_ADDRESS;
    end
end

    				

                M_ADDRESS: begin
                    // Hold address/control stable until accepted.
                    if (HREADY_M) begin
                        HTRANS_M <= 2'b00;
                        state <= M_DATA;
                    end
                end

                M_DATA: begin
                    // Hold write data stable until data phase completes.
                    if (HREADY_M) begin
                        read_data <= HRDATA_M;
                        response <= HRESP_M;
                        transfer_done <= 1'b1;
                        state <= M_IDLE;
                    end
                end

                default: state <= M_IDLE;

            endcase

            // Acknowledge remains asserted until request is removed.
            if (!start_transfer && state == M_IDLE)
                req_ack_M <= 1'b0;

        end
    end

endmodule


//============================================================
// MODULE 5: SYNCHRONOUS UPSTREAM CONTROLLER
// Upstream FSM Controls the upstream transaction flow using an 8-state FSM.
// Controls the upstream transaction flow and manages the bridge's source-side operations
//============================================================
module sync_up_controller (
    input  logic HCLK_S,
    input  logic HRESETn,

    input  logic address_accept,
    input  logic transfer_supported,
    input  logic HREADY_S_in,

    input  logic req_ack_S,

    input  logic response_valid,
    input  logic [31:0] response_data,
    input  logic [1:0] response_code,

    input  logic [31:0] addr_reg,
    input  logic [1:0] trans_reg,
    input  logic write_reg,
    input  logic [2:0] size_reg,
    input  logic [2:0] burst_reg,
    input  logic [3:0] prot_reg,
    input  logic [31:0] wdata_reg,

    output logic capture_address,
    output logic capture_write_data,

    output logic req_write_enable,
    output logic req_valid,
    output logic [76:0] request_payload,

    output logic response_read_enable,

    output logic HREADY_S_out,
    output logic [1:0] HRESP_S,
    output logic [31:0] HRDATA_S
);

    typedef enum logic [3:0] {  // Defines a 4-bit enumerated data type for the FSM states
        S_IDLE,                 // Waits for a new AHB transaction
        S_DATA,                 // Captures the write data phase
    	S_PREPARE,              // Prepares the transaction for buffering
    	S_REQUEST,              // Sends the request to the downstream side
    	S_WAIT_RESPONSE,        // Waits for the downstream slave response
    	S_OKAY_RESPONSE,        // Sends a successful response upstream
    	S_ERROR_FIRST,          // Generates the first cycle of the ERROR response
    	S_ERROR_SECOND          // Generates the second cycle of the ERROR response
	} slave_state_t;            // Creates slave_state_t as the FSM state data type

  slave_state_t state;		// Stores the current state of slave FSM (US)

    // Combinational outputs for the upstream AHB interface.
    always_comb begin
        capture_address      = 1'b0;
        capture_write_data   = 1'b0;
        req_write_enable     = 1'b0;
        response_read_enable = 1'b0;

        HREADY_S_out = 1'b0;
        HRESP_S      = 2'b00;

        case (state)
            S_IDLE: begin
                HREADY_S_out = 1'b1;
                if (address_accept && transfer_supported)
                    capture_address = 1'b1;
            end

            S_DATA: begin
                capture_write_data = 1'b1;
            end

            S_PREPARE: begin
                req_write_enable = 1'b1;
            end

            S_REQUEST: begin
                HREADY_S_out = 1'b0;
            end

            S_WAIT_RESPONSE: begin
                HREADY_S_out = 1'b0;
                if (response_valid)
                    response_read_enable = 1'b1;
            end

            S_OKAY_RESPONSE: begin
    		HREADY_S_out = 1'b1;
    		HRESP_S      = 2'b00;

    		// Accept the next address during response completion.
    		if (address_accept && transfer_supported)
        		capture_address = 1'b1;
			end
            // AHB ERROR response: first cycle stalls, second completes.
            S_ERROR_FIRST: begin
                HREADY_S_out = 1'b0;
                HRESP_S      = 2'b01;
            end

            S_ERROR_SECOND: begin
                HREADY_S_out = 1'b1; //is the ready signal generated by the bridge on the US
              						 //1 - The bridge is ready to complete or accept a transfer
									 //0 - The bridge is not ready; the master must wait
                HRESP_S      = 2'b01;
            end

            default: begin
                HREADY_S_out = 1'b1;
                HRESP_S      = 2'b00;
            end
        endcase
    end

    // Request payload:collection of all information about AHB transaction that the bridge stores and transfers from US to DS
    // [76:45] address, [44:43] transfer, [42] write,
    // [41:39] size, [38:36] burst, [35:32] protection,
    // [31:0] write data.
    always_comb begin
        request_payload = {
            addr_reg,
            trans_reg,
            write_reg,
            size_reg,
            burst_reg,
            prot_reg,
            wdata_reg
        };
    end

    always_ff @(posedge HCLK_S or negedge HRESETn) begin
        if (!HRESETn) begin
            state     <= S_IDLE;
            req_valid <= 1'b0;
            HRDATA_S  <= 32'b0;
        end else begin
            case (state)
                S_IDLE: begin
                    req_valid <= 1'b0;

                    // An active selected address phase is either forwarded
                    // if supported, or rejected locally with an ERROR.
                    if (address_accept && HREADY_S_in) begin
                        if (transfer_supported)
                            state <= S_DATA;
                        else
                            state <= S_ERROR_FIRST;
                    end
                end

                S_DATA: begin
                    state <= S_PREPARE;
                end

                S_PREPARE: begin
                    req_valid <= 1'b1;
                    state <= S_REQUEST;
                end

                S_REQUEST: begin
                    if (req_ack_S) begin
                        req_valid <= 1'b0;
                        state <= S_WAIT_RESPONSE;
                    end
                end

                S_WAIT_RESPONSE: begin
                    if (response_valid) begin
                        HRDATA_S <= response_data;

                        if (response_code == 2'b01)
                            state <= S_ERROR_FIRST;
                        else
                            state <= S_OKAY_RESPONSE;
                    end
                end

                S_OKAY_RESPONSE: begin
                    // The current response completes in this cycle.
                    // If the upstream master presents the next address while
                    // HREADY is high, accept it on this edge. Its write-data
                    // phase is captured in the following S_DATA cycle.
                    if (address_accept && HREADY_S_in) begin
                        if (transfer_supported)
                            state <= S_DATA;
                        else
                            state <= S_ERROR_FIRST;
                    end else begin
                        state <= S_IDLE;
                    end
                end

                S_ERROR_FIRST: begin
                    // First AHB ERROR cycle: HREADY is low.
                    // Advance to the second ERROR cycle, where HREADY is high.
                    state <= S_ERROR_SECOND;
                end

                S_ERROR_SECOND: begin
                    // Second AHB ERROR cycle completes the transfer.
                    state <= S_IDLE;
                end

                default: begin
                    state     <= S_IDLE;
                    req_valid <= 1'b0;
                end
            endcase

        end
    end

endmodule


//============================================================
// MODULE 6: RESPONSE HANDLER
// Handles the downstream response and transfers response information back to the upstream side.
// Response payload remains stable until upstream acknowledges.
//============================================================
module response_handler (
    input  logic HCLK_M,
    input  logic HCLK_S,
    input  logic HRESETn,

    input  logic transfer_done,
    input  logic [31:0] read_data,
    input  logic [1:0] response,

    input  logic response_read_enable,

    output logic response_valid,
    output logic [31:0] response_data,
    output logic [1:0] response_code
);

    logic valid_M;

    logic ack_meta_M;
    logic ack_sync_M;

    logic valid_meta_S;
    logic valid_sync_S;

    always_ff @(posedge HCLK_M or negedge HRESETn) begin
        if (!HRESETn) begin
            valid_M <= 1'b0;
            response_data <= 32'b0;
            response_code <= 2'b00;
            ack_meta_M <= 1'b0;
            ack_sync_M <= 1'b0;
        end else begin

            ack_meta_M <= response_read_enable;
            ack_sync_M <= ack_meta_M;

            if (transfer_done) begin
                response_data <= read_data;
                response_code <= response;
                valid_M <= 1'b1;
            end

            if (ack_sync_M)
                valid_M <= 1'b0;

        end
    end

    always_ff @(posedge HCLK_S or negedge HRESETn) begin
        if (!HRESETn) begin
            valid_meta_S <= 1'b0;
            valid_sync_S <= 1'b0;
        end else begin
            valid_meta_S <= valid_M;
            valid_sync_S <= valid_meta_S;
        end
    end

    assign response_valid = valid_sync_S;  //Indicates that response-valid signal is synchronized to the source clock domain

endmodule


//============================================================
// MODULE 7: TOP LEVEL BRIDGE
// Top-level module that connects and integrates all six modules to form the complete AHB-to-AHB bridge.
//============================================================
module ahb_to_ahb_bridge (

    input logic HCLK_S,
    input logic HCLK_M,
    input logic HRESETn,

    input logic HSEL_S,
    input logic [31:0] HADDR_S,
    input logic [1:0] HTRANS_S,
    input logic HWRITE_S,
    input logic [2:0] HSIZE_S,
    input logic [2:0] HBURST_S,
    input logic [3:0] HPROT_S,
    input logic [31:0] HWDATA_S,
    input logic HREADY_S_in,

    output logic HREADY_S_out,
    output logic [1:0] HRESP_S,
    output logic [31:0] HRDATA_S,

    output logic [31:0] HADDR_M,
    output logic [1:0] HTRANS_M,
    output logic HWRITE_M,
    output logic [2:0] HSIZE_M,
    output logic [2:0] HBURST_M,
    output logic [3:0] HPROT_M,
    output logic [31:0] HWDATA_M,

    input logic HREADY_M,
    input logic [1:0] HRESP_M,
    input logic [31:0] HRDATA_M
);

    logic capture_address;
    logic capture_write_data;

    logic [31:0] addr_reg;
    logic [1:0] trans_reg;
    logic write_reg;
    logic [2:0] size_reg;
    logic [2:0] burst_reg;
    logic [3:0] prot_reg;
    logic [31:0] wdata_reg;

    logic address_accept;
    logic transfer_supported;

    logic req_write_enable;
    logic req_valid;
    logic req_ack_S;
    logic req_valid_M;
    logic req_ack_M;

    logic [76:0] request_payload;
    logic [76:0] request_buffer_data;

    logic transfer_done;
    logic [31:0] read_data;
    logic [1:0] response;

    logic response_valid;
    logic [31:0] response_data;
    logic [1:0] response_code;
    logic response_read_enable;

    logic [33:0] unused_rsp_data;

    // Accept any selected active transfer address phase for evaluation.
    // NONSEQ is the only supported transfer type for this SINGLE bridge.
    assign address_accept =
      HSEL_S && HTRANS_S[1] && HREADY_S_in && HREADY_S_out; // &&-Accept address only when bridge is selected, transfer is active, and both sides are ready

    // Unsupported transfers are handled locally and never reach downstream.
    assign transfer_supported =
        (HTRANS_S == 2'b10) &&
        (HBURST_S == 3'b000) &&
        ((HSIZE_S == 3'b000) ||
         (HSIZE_S == 3'b001) ||
         (HSIZE_S == 3'b010)) &&
        (((HSIZE_S == 3'b000)) ||
         ((HSIZE_S == 3'b001) && (HADDR_S[0] == 1'b0)) ||
         ((HSIZE_S == 3'b010) && (HADDR_S[1:0] == 2'b00))); // Accepts only NONSEQ SINGLE transfers with supported sizes and correctly aligned addresses
  
//------------------------------------------------------------------------------
// && means Logical AND - all conditions connected by && must be TRUE
// || means Logical OR - at least one condition connected by || must be TRUE
//------------------------------------------------------------------------------
    
  
  // MODULE 1: Transaction buffer
  transaction_buffer u_transaction_buffer (//u_ is a naming convention for identifying instances.
        .HCLK_S(HCLK_S),
        .HCLK_M(HCLK_M),
        .HRESETn(HRESETn),

        .req_wr_en(req_write_enable),
        .req_wr_data(request_payload),
        .req_data(request_buffer_data),

        .rsp_wr_en(1'b0),
        .rsp_wr_data(34'b0),
        .rsp_data(unused_rsp_data)
    );

    // MODULE 2: Request handshake
    request_handshake u_request_handshake (
        .HCLK_S(HCLK_S),
        .HCLK_M(HCLK_M),
        .HRESETn(HRESETn),

        .req_valid_S(req_valid),
        .req_ack_S(req_ack_S),

        .req_valid_M(req_valid_M),
        .req_ack_M(req_ack_M)
    );

    // MODULE 3: AHB slave interface
    ahb_slave_if u_ahb_slave_if (
        .HCLK_S(HCLK_S),
        .HRESETn(HRESETn),

        .HSEL_S(HSEL_S),
        .HADDR_S(HADDR_S),
        .HTRANS_S(HTRANS_S),
        .HWRITE_S(HWRITE_S),
        .HSIZE_S(HSIZE_S),
        .HBURST_S(HBURST_S),
        .HPROT_S(HPROT_S),
        .HWDATA_S(HWDATA_S),

        .capture_address(capture_address),
        .capture_write_data(capture_write_data),

        .addr_reg(addr_reg),
        .trans_reg(trans_reg),
        .write_reg(write_reg),
        .size_reg(size_reg),
        .burst_reg(burst_reg),
        .prot_reg(prot_reg),
        .wdata_reg(wdata_reg)
    );

    // MODULE 4: AHB master interface
    ahb_master_if u_ahb_master_if (
        .HCLK_M(HCLK_M),
        .HRESETn(HRESETn),

        .start_transfer(req_valid_M),

        .addr_in(request_buffer_data[76:45]),
        .trans_in(request_buffer_data[44:43]),
        .write_in(request_buffer_data[42]),
        .size_in(request_buffer_data[41:39]),
        .burst_in(request_buffer_data[38:36]),
        .prot_in(request_buffer_data[35:32]),
        .wdata_in(request_buffer_data[31:0]),

        .HREADY_M(HREADY_M),
        .HRESP_M(HRESP_M),
        .HRDATA_M(HRDATA_M),

        .HADDR_M(HADDR_M),
        .HTRANS_M(HTRANS_M),
        .HWRITE_M(HWRITE_M),
        .HSIZE_M(HSIZE_M),
        .HBURST_M(HBURST_M),
        .HPROT_M(HPROT_M),
        .HWDATA_M(HWDATA_M),

        .req_ack_M(req_ack_M),
        .transfer_done(transfer_done),
        .read_data(read_data),
        .response(response)
    );
  // MODULE 5: Upstream controller
    sync_up_controller u_sync_up_controller (
        .HCLK_S(HCLK_S),
        .HRESETn(HRESETn),

        .address_accept(address_accept),
        .transfer_supported(transfer_supported),
        .HREADY_S_in(HREADY_S_in),

        .req_ack_S(req_ack_S),

        .response_valid(response_valid),
        .response_data(response_data),
        .response_code(response_code),

        .addr_reg(addr_reg),
        .trans_reg(trans_reg),
        .write_reg(write_reg),
        .size_reg(size_reg),
        .burst_reg(burst_reg),
        .prot_reg(prot_reg),
        .wdata_reg(wdata_reg),

        .capture_address(capture_address),
        .capture_write_data(capture_write_data),

        .req_write_enable(req_write_enable),
        .req_valid(req_valid),
        .request_payload(request_payload),

        .response_read_enable(response_read_enable),

        .HREADY_S_out(HREADY_S_out),
        .HRESP_S(HRESP_S),
        .HRDATA_S(HRDATA_S)
    );

    // MODULE 6: Response handler
    response_handler u_response_handler (
        .HCLK_M(HCLK_M),
        .HCLK_S(HCLK_S),
        .HRESETn(HRESETn),

        .transfer_done(transfer_done),
        .read_data(read_data),
        .response(response),

        .response_read_enable(response_read_enable),

        .response_valid(response_valid),
        .response_data(response_data),
        .response_code(response_code)
    );

endmodule