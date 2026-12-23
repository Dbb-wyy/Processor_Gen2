// Even channels consume RX data. Odd channels produce TX data.
// One outstanding RAM transaction. Per-channel ownership persists until drain.
module dma8 #(parameter logic [7:0] PRESENT=8'h3f)(
    input logic clk,rst,pause,
    input lite_pkg::apb_t p,
    output lite_pkg::apb_rsp_t q,
    input logic [7:0] request,
    input logic [3:0][31:0] rx,
    output logic [7:0] owned,irq,ack,
    output logic [31:0] tx,
    output core_types_pkg::data_req_t dma,
    input logic dma_ready,
    input core_types_pkg::rsp_t dma_rsp,
    output logic dma_take,idle
);
    import soc_map_pkg::*;
    typedef enum logic [1:0] {PICK,ISSUE,WAIT_RSP,SEND} state_t;
    state_t state;
    logic [31:0] base[8],cur[8];
    logic [15:0] len[8],remain[8];
    logic [10:0] ctrl[8];
    logic [2:0] flags[8],turn[4];
    logic [2:0] ch,winner;
    logic found;
    wire [2:0] sel=p.addr[7:5];
    wire [31:0] reg_addr={p.addr[31:8],3'b0,p.addr[4:0]};
    wire wr=p.sel && p.enable && p.write && q.ready && !q.err;
    wire config_wr=wr && reg_addr==DMA_CH0_CTRL_ADDR;
    wire [1:0] width=ctrl[ch][4:3];
    wire [31:0] step=32'd1<<width;
    wire [4:0] offset={cur[ch][1:0],3'b0};
    wire bad_addr=(cur[ch] & ~(MAIN_RAM_SIZE-1))!=MAIN_RAM_BASE ||
                  (cur[ch] & (step-1))!=0;
    wire error=(state==ISSUE && bad_addr) ||
               (state==WAIT_RSP && dma_rsp.valid && dma_rsp.err);
    wire success=(state==WAIT_RSP && dma_rsp.valid && !dma_rsp.err && !ch[0]) ||
                 (state==SEND && request[ch]);
    assign idle=state==PICK;
    assign dma_take=state==WAIT_RSP;
    for(genvar i=0;i<8;i++) begin
        assign owned[i]=ctrl[i][0];
        assign irq[i]=|(ctrl[i][10:8] & flags[i]);
    end
    always_comb begin
        q='{ready:1,err:p.write && p.strb!=15,rdata:0};
        case(reg_addr)
            DMA_CH0_CTRL_ADDR: begin
                q.rdata[10:0]=ctrl[sel];
                if(p.write && !p.wdata[0] && !idle && sel==ch) q.ready=0;
                if(p.write && ((owned[sel] && p.wdata[0]) ||
                    (p.wdata[0] && (!PRESENT[sel] || len[sel]==0 || p.wdata[4:3]==3)))) q.err=1;
            end
            DMA_CH0_BASE_ADDR: begin q.rdata=base[sel]; if(p.write && owned[sel]) q.err=1; end
            DMA_CH0_LEN_ADDR: begin q.rdata[15:0]=len[sel]; if(p.write && owned[sel]) q.err=1; end
            DMA_CH0_LEFT_ADDR: begin q.rdata[15:0]=remain[sel]; q.err=p.write; end
            DMA_CH0_FLAGS_ADDR: q.rdata[2:0]=flags[sel];
            default:q.err=1;
        endcase
    end
    always_comb begin
        found=0; winner=0;
        for(int rank=0;rank<4;rank++) begin
            for(int j=7;j>=0;j--) begin
                logic [2:0] k;
                k=turn[rank]+3'(j);
                if(owned[k] && request[k] && ctrl[k][6:5]==2'(rank)) begin
                    found=1; winner=k;
                end
            end
        end
    end
    logic [31:0] payload;
    always_comb begin
        dma.valid=state==ISSUE && !bad_addr;
        dma.addr=cur[ch];
        dma.write=!ch[0];
        dma.be=(width==0 ? 4'b1 : width==1 ? 4'b11 : 4'hf)<<cur[ch][1:0];
        dma.wdata=payload<<offset;
        ack=0;
        if(success) ack[ch]=1;
        tx=payload;
    end
    always_ff @(posedge clk) begin
        if(rst) begin
            state<=PICK; ch<=0; payload<=0;
            for(int i=0;i<8;i++) begin
                ctrl[i]<=0; base[i]<=0; cur[i]<=0; len[i]<=0; remain[i]<=0; flags[i]<=0;
            end
            for(int i=0;i<4;i++) turn[i]<=0;
        end else begin
            if(wr) case(reg_addr)
                DMA_CH0_BASE_ADDR: base[sel]<=p.wdata;
                DMA_CH0_LEN_ADDR: len[sel]<=p.wdata[15:0];
                DMA_CH0_CTRL_ADDR: begin
                    ctrl[sel]<=p.wdata[10:0] & 11'h77f;
                    if(p.wdata[0]) begin
                        cur[sel]<=base[sel]; remain[sel]<=len[sel]; flags[sel]<=0;
                    end
                end
                DMA_CH0_FLAGS_ADDR: flags[sel]<=flags[sel] & ~p.wdata[2:0];
                default: ;
            endcase
            case(state)
                PICK: if(found && !pause && !config_wr) begin
                    ch<=winner; payload<=rx[winner[2:1]]; state<=ISSUE;
                    turn[ctrl[winner][6:5]]<=winner+1'b1;
                end
                ISSUE: if(dma_ready) state<=WAIT_RSP;
                WAIT_RSP: if(dma_rsp.valid && ch[0]) begin
                    payload<=(dma_rsp.rdata>>offset) & (width==0 ? 32'hff : width==1 ? 32'hffff : '1);
                    state<=SEND;
                end
                default: ;
            endcase
            if(error) begin
                flags[ch][2]<=1; ctrl[ch][0]<=0; state<=PICK;
            end else if(success) begin
                state<=PICK;
                if(remain[ch]-1'b1==(len[ch]>>1)) flags[ch][0]<=1;
                if(remain[ch]==1) begin
                    flags[ch][1]<=1;
                    remain[ch]<=ctrl[ch][1] ? len[ch] : 0;
                    ctrl[ch][0]<=ctrl[ch][1]; cur[ch]<=base[ch];
                end else begin
                    remain[ch]<=remain[ch]-1'b1;
                    if(ctrl[ch][2]) cur[ch]<=cur[ch]+step;
                end
            end
        end
    end
endmodule
