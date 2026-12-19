// One M context. Input bit n-1 is synchronous, active high source ID n.
// Pending requests survive deassertion. Completion rearms the gateway.
module plic32(
    input logic clk,rst,
    input logic [31:0] sources,
    input lite_pkg::apb_t p,
    output lite_pkg::apb_rsp_t q,
    output logic meip
);
    import soc_map_pkg::*;
    logic [31:0] pending,enabled,in_service;
    logic [2:0] prio[0:31];
    logic [2:0] threshold;
    logic [31:0] candidates[1:7];
    logic [31:0] notify_bits,best;
    logic [5:0] claim;
    wire [4:0] index=p.addr[6:2]-5'd1;
    wire priority_word=p.addr>=PLIC_PRIO1_ADDR && p.addr<=PLIC_PRIO1_ADDR+124 && p.addr[1:0]==0;
    wire transfer=p.sel && p.enable && !q.err;
    wire claim_read=transfer && !p.write && p.addr==PLIC_CLAIM_COMPLETE_ADDR;
    wire complete=transfer && p.write && p.addr==PLIC_CLAIM_COMPLETE_ADDR;
    // A registered snapshot taken on APB setup is available on access.
    // Threshold gates notification only. Polling claim still works.
    for(genvar i=0;i<32;i++) begin : gateway
        wire eligible=enabled[i] && pending[i];
        assign notify_bits[i]=eligible && prio[i]>threshold;
        for(genvar rank=1;rank<=7;rank++) begin : level
            always_ff @(posedge clk) candidates[rank][i]<=!rst && eligible && prio[i]==rank;
        end
    end
    always_comb begin
        best=0;
        for(int rank=1;rank<=7;rank++)
            if(|candidates[rank]) best=candidates[rank];
    end
    wire [31:0] winner=best & -best;
    always_comb begin
        claim=0;
        for(int i=0;i<32;i++) if(winner[i]) claim |= 6'(i+1);
        q.ready=1;
        q.err=p.write && p.strb!=15;
        q.rdata=0;
        case(p.addr)
            PLIC_BASE: ;
            PLIC_PENDING0_ADDR: begin q.rdata={pending[30:0],1'b0}; q.err=p.write; end
            PLIC_PENDING1_ADDR: begin q.rdata={31'b0,pending[31]}; q.err=p.write; end
            PLIC_ENABLE0_ADDR: q.rdata={enabled[30:0],1'b0};
            PLIC_ENABLE1_ADDR: q.rdata={31'b0,enabled[31]};
            PLIC_THRESHOLD_ADDR: q.rdata={29'b0,threshold};
            PLIC_CLAIM_COMPLETE_ADDR: q.rdata={26'b0,claim};
            default: if(priority_word) q.rdata={29'b0,prio[index]}; else q.err=1;
        endcase
    end
    always_ff @(posedge clk) begin
        if(rst) begin
            enabled<=0; pending<=0; in_service<=0; threshold<=0; meip<=0;
            for(int i=0;i<32;i++) prio[i]<=0;
        end else begin
            meip<=|notify_bits;
            pending<=(pending | (sources & ~in_service)) & ~(claim_read ? winner : 0);
            if(claim_read) in_service<=in_service | winner;
            if(complete && p.wdata>=1 && p.wdata<=32 && enabled[p.wdata[4:0]-5'd1])
                in_service[p.wdata[4:0]-5'd1]<=0;
            if(transfer && p.write) case(p.addr)
                PLIC_ENABLE0_ADDR: enabled[30:0]<=p.wdata[31:1];
                PLIC_ENABLE1_ADDR: enabled[31]<=p.wdata[0];
                PLIC_THRESHOLD_ADDR: threshold<=p.wdata[2:0];
                default: if(priority_word) prio[index]<=p.wdata[2:0];
            endcase
        end
    end
endmodule
