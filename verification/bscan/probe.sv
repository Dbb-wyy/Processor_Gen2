`timescale 1ns/1ps
// M04.1 standalone bitstream. One USER2 scan: low word first, LSB first.
module bscan_probe;
    wire capture, shift, update, sel, tck, tdi, tap_reset;
    logic [63:0] scan = 0;
    logic [31:0] scratch = 0;
    logic [6:0] count = 0;
    BSCANE2 #(.JTAG_CHAIN(2)) user2 (
        .CAPTURE(capture), .SHIFT(shift), .UPDATE(update), .SEL(sel),
        .TCK(tck), .TDI(tdi), .TDO(scan[0]), .RESET(tap_reset),
        .DRCK(), .RUNTEST(), .TMS()
    );
    always_ff @(posedge tck) begin
        if (tap_reset) begin
            scratch <= 0;
            count <= 0;
            scan <= 0;
        end else if (sel) begin
            if (capture) begin
                scan <= {scratch,32'h12345678};
                count <= 0;
            end else if (shift) begin
                scan <= {tdi,scan[63:1]};
                if (count < 65) count <= count + 1'b1;
            end else if (update) begin
                if (count == 64 && scan[31:0] == 32'h57524954)
                    scratch <= scan[63:32];
                count <= 0;
            end
        end
    end
endmodule
