// Single-hart DMI. Abstract register access and halted-only System Bus Access.
// Requests stay asserted until done. ndmreset clears the SoC, not dmactive.
module debug_module(
    input logic clk,external_rst,rst,
    input logic [40:0] request,
    input logic valid,
    output logic [33:0] response,
    output logic done,ndmreset,
    output logic [2:0] boot_mode,
    input logic boot_mode_take,
    output logic halt_req,resume_req,
    input logic halted,resume_ack,bus_idle,dma_idle,
    output logic debug_mode,
    output core_types_pkg::debug_req_t reg_req,
    input logic reg_ready,
    input core_types_pkg::rsp_t reg_rsp,
    output logic reg_take,
    output core_types_pkg::data_req_t dbg,
    input logic dbg_ready,
    input core_types_pkg::rsp_t dbg_rsp,
    output logic dbg_take
);
    import soc_map_pkg::*;
    typedef enum logic [2:0] {IDLE,REG_REQ,REG_WAIT,MEM_REQ,MEM_WAIT} state_t;
    state_t state;
    logic active,have_reset,halt,resume,nonexistent;
    logic [31:0] data0,sbaddr,sbdata,command;
    logic [2:0] cmderr,sberror,size;
    logic onaddr,ondata,inc,busyerror,store;
    logic [31:0] read_data;
    logic [2:0] boot_pending;
    wire [6:0] addr=request[40:34];
    wire [31:0] data=request[33:2];
    wire wr=request[1:0]==2;
    wire rd=request[1:0]==1;
    wire reg_busy=state==REG_REQ || state==REG_WAIT;
    wire sb_busy=state==MEM_REQ || state==MEM_WAIT;
    wire ready=debug_mode && halted && !rst;
    wire [4:0] shift={sbaddr[1:0],3'b0};
    wire [31:0] mask=size==0 ? 32'hff : size==1 ? 32'hffff : '1;
    wire [31:0] address=addr==7'h39 ? data : sbaddr;
    wire [31:0] stride=32'd1<<size;
    wire start=(wr && addr==7'h39 && onaddr) || (addr==7'h3c && (wr || (rd && ondata)));
    assign halt_req=active && halt && !nonexistent;
    assign resume_req=active && resume && !nonexistent && state==IDLE && !halt && (ready || resume_ack);
    assign reg_req='{valid:state==REG_REQ,write:command[16],regno:command[15:0],wdata:data0};
    assign reg_take=state==REG_WAIT;
    assign dbg.valid=state==MEM_REQ;
    assign dbg.addr=sbaddr;
    assign dbg.write=store;
    assign dbg.be=(size==0 ? 4'b1 : size==1 ? 4'b11 : 4'hf)<<sbaddr[1:0];
    assign dbg.wdata=sbdata<<shift;
    assign dbg_take=state==MEM_WAIT;
    assign done=valid && !external_rst;
    assign response={rd && active ? read_data : 32'b0,2'b0};
    always_comb begin
        read_data=0;
        case(addr)
            7'h04: read_data=data0;
            7'h10: begin
                read_data[0]=active; read_data[1]=ndmreset;
                read_data[16]=nonexistent;
            end
            7'h11: begin
                read_data=32'h82;
                read_data[15:14]={2{nonexistent}};
                read_data[13:12]={2{!nonexistent && rst}};
                read_data[11:10]={2{!nonexistent && !rst && !ready}};
                read_data[9:8]={2{!nonexistent && ready}};
                read_data[17:16]={2{!nonexistent && resume_ack}};
                read_data[19:18]={2{!nonexistent && have_reset}};
            end
            7'h16: begin read_data[3:0]=1; read_data[10:8]=cmderr; read_data[12]=reg_busy; end
            7'h38: begin
                read_data=32'h20000407;
                read_data[22:12]={busyerror,sb_busy,onaddr,size,inc,ondata,sberror};
            end
            7'h39: read_data=sbaddr;
            7'h3c: read_data=sbdata;
            7'h70: read_data=32'h47325231; // G2R1 boot reset capability, version 1
            7'h71: read_data[2:0]=boot_pending;
            default: ;
        endcase
    end
    always_ff @(posedge clk) begin
        if(rst || !halted) debug_mode<=0;
        else if(bus_idle && dma_idle) debug_mode<=1;
        if(external_rst) begin
            active<=0; ndmreset<=0; halt<=0; resume<=0; nonexistent<=0;
            have_reset<=1;
            boot_pending<=0;
            boot_mode<=0;
        end else begin
            if(boot_mode_take || (rst && !ndmreset)) boot_mode<=0;
            if(done && wr && active && addr==7'h71 && !ndmreset)
                boot_pending<=(data<=32'd4) ? data[2:0] : 3'd0;
            if(done && addr==7'h10 && wr) begin
                active<=data[0];
                ndmreset<=data[0] && data[1];
                halt<=data[0] && data[31];
                resume<=data[0] && data[30];
                nonexistent<=data[0] && data[16];
                if(data[28] && !data[16]) have_reset<=0;
                if(data[0] && data[1] && !ndmreset) begin
                    boot_mode<=boot_pending;
                    boot_pending<=0;
                end else if(!data[0]) boot_pending<=0;
            end
            if(rst) have_reset<=1;
        end
        if(rst || !active) begin
            state<=IDLE; cmderr<=0; sberror<=0; busyerror<=0;
            size<=2; onaddr<=0; ondata<=0; inc<=0; store<=0;
            sbaddr<=0; sbdata<=0; data0<=0; command<=0;
        end else begin
            if(done) begin
                if(addr==4 || addr==7'h16 || addr==7'h17) begin
                    if(reg_busy && (wr || addr==4)) begin
                        if(cmderr==0) cmderr<=1;
                    end else if(wr && addr==4) data0<=data;
                    else if(wr && addr==7'h16) cmderr<=cmderr & ~data[10:8];
                    else if(wr && addr==7'h17 && cmderr==0) begin
                        if(!ready || resume_req || nonexistent) cmderr<=4;
                        else if(sb_busy) cmderr<=1;
                        else if(data[31:18]!=14'h8) cmderr<=2;
                        else if(data[17]) begin command<=data; state<=REG_REQ; end
                    end
                end
                if(addr==7'h38 && wr && !sb_busy) begin
                    if(data[22]) busyerror<=0;
                    sberror<=sberror & ~data[14:12];
                    onaddr<=data[20]; size<=data[19:17]; inc<=data[16]; ondata<=data[15];
                end
                if(addr==7'h39 || addr==7'h3c) begin
                    if(sb_busy) busyerror<=1;
                    else if(!busyerror && sberror==0) begin
                        if(wr && addr==7'h39) sbaddr<=data;
                        if(wr && addr==7'h3c) sbdata<=data;
                        if(start) begin
                            if(!ready || resume_req || reg_busy || nonexistent) sberror<=7;
                            else if(size>2) sberror<=4;
                            else if((address & (stride-1))!=0) sberror<=3;
                            else if((address & ~(MAIN_RAM_SIZE-1))!=MAIN_RAM_BASE) sberror<=2;
                            else begin store<=addr==7'h3c && wr; state<=MEM_REQ; end
                        end
                    end
                end
            end
            case(state)
                REG_REQ: if(reg_ready) state<=REG_WAIT;
                REG_WAIT: if(reg_rsp.valid) begin
                    if(reg_rsp.err) cmderr<=3;
                    else if(!command[16]) data0<=reg_rsp.rdata;
                    state<=IDLE;
                end
                MEM_REQ: if(dbg_ready) state<=MEM_WAIT;
                MEM_WAIT: if(dbg_rsp.valid) begin
                    if(dbg_rsp.err) sberror<=2;
                    else begin
                        if(!store) sbdata<=(dbg_rsp.rdata>>shift) & mask;
                        if(inc) sbaddr<=sbaddr+stride;
                    end
                    state<=IDLE;
                end
                default: ;
            endcase
        end
    end
endmodule
