`timescale 1ns/1ps
// Single-outstanding bundled-data toggle handshake. Both endpoints power up
// together. TAP reset discards an outstanding reply but never resets a toggle.
module scan_dtm(
    input wire clk,tck,tdi,cap,shift,upd,cs_sel,dmi_sel,trst,
    output wire tdo,
    output wire [40:0] request,
    output wire valid,
    input wire [33:0] response,input wire done
);
    logic [40:0] sr=0, req_mailbox=0;
    logic [33:0] reply_hold=0;
    // The sender holds the entire word through acknowledgement. Synchronize
    // its bits twice, and the matching toggle three times before consumption.
    (* ASYNC_REG="TRUE" *) logic [40:0] req_meta=0, req_word=0;
    (* ASYNC_REG="TRUE" *) logic [33:0] rsp_meta=0, reply=0;
    assign request=req_word;
    logic req_toggle=0,ack_toggle=0;
    (* ASYNC_REG="TRUE" *) logic [2:0] req_sync=0,ack_sync=0;
    logic [1:0] sticky=0;
    logic pending=0,discard=0;
    logic [5:0] count=0;
    assign valid=req_sync[2]!=ack_toggle;
    assign tdo=sr[0];
    always_ff @(posedge clk) begin
        req_meta<=req_mailbox;
        req_word<=req_meta;
        req_sync <= {req_sync[1:0],req_toggle};
        if (valid && done) begin
            reply_hold<=response;
            ack_toggle<=req_sync[2];
        end
    end
    wire busy=req_toggle!=ack_sync[2];
    wire completion=pending && !busy && !discard;
    wire [1:0] status=sticky!=0 ? sticky : completion ? reply[1:0] : 0;
    wire [31:0] dtmcs={17'b0,3'd3,status,6'd7,4'd1};
    always_ff @(posedge tck) begin
        rsp_meta<=reply_hold;
        reply<=rsp_meta;
        ack_sync <= {ack_sync[1:0],ack_toggle};
        if (completion && reply[1:0]!=0 && sticky==0) sticky<=reply[1:0];
        if (trst) begin
            discard<=1;
            sticky<=0;
            pending<=0;
            count<=0;
            sr<=0;
        end else if (cs_sel || dmi_sel) begin
            if(cap) begin
                count<=0;
                if(cs_sel) sr<={9'b0,dtmcs};
                else begin
                    sr<={req_mailbox[40:34],completion ? reply[33:2] : 32'b0,
                         busy ? 2'd3 : status};
                    if(busy && sticky==0) sticky<=3;
                    if(!busy) pending<=0;
                end
            end else if(shift) begin
                sr<={tdi,sr[40:1]};
                if(count<42) count<=count+1'b1;
            end else if(upd) begin
                count<=0;
                // A 32-bit CS scan ends in sr[40:9].
                if(cs_sel && count==32 && (sr[25] || sr[26])) begin
                    sticky<=0;
                    if(sr[26]) begin
                        discard<=1;
                        pending<=0;
                    end else if(!busy) pending<=0;
                end
                if(dmi_sel && count==41 && !busy && status==0 &&
                   (sr[1:0]==1 || sr[1:0]==2)) begin
                    req_mailbox<=sr;
                    req_toggle<=!req_toggle;
                    pending<=1;
                    discard<=0;
                end
            end
        end
    end
endmodule
