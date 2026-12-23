// CPU also uses the local boot regions. Upstream must stop new CPU/DMA requests and drain before
// switching to debug. A stalled grant may not be revoked by a mode change.
module ram_arbiter #(parameter bit EARLY_GRANT=0)(
    input logic clk, rst, debug_mode,
    input core_types_pkg::data_req_t cpu,dma,dbg,
    output logic cpu_ready,dma_ready,dbg_ready,
    output core_types_pkg::rsp_t cpu_rsp,dma_rsp,dbg_rsp,
    input logic cpu_take,dma_take,dbg_take,
    output core_types_pkg::data_req_t tx,
    input logic tx_ready,
    input core_types_pkg::rsp_t rx,
    output logic rx_ready, idle
);
    import core_types_pkg::*;
    import soc_map_pkg::*;
    typedef enum logic [1:0] {CPU,DMA,DBG} master_t;
    master_t grant,owner,held;
    logic locked,turn,outstanding,local_err;
    logic accept,consume,allowed,space,take,requesting;
    data_req_t chosen;
    rsp_t result;
    always_comb begin
        if(locked) grant=held;
        else if(debug_mode) grant=DBG;
        else if(dma.valid && (turn || (!EARLY_GRANT && !cpu.valid))) grant=DMA;
        else grant=CPU;
        case(grant)
            DBG: chosen=dbg;
            DMA: chosen=dma;
            default: chosen=cpu;
        endcase
    end
    always_comb begin
        result=local_err ? {1'b1,1'b1,32'b0} : rx;
        result.valid=result.valid && outstanding && !rst;
        cpu_rsp=owner==CPU ? result : '0;
        dma_rsp=owner==DMA ? result : '0;
        dbg_rsp=owner==DBG ? result : '0;
        take=owner==CPU ? cpu_take : owner==DMA ? dma_take : dbg_take;
    end
    assign rx_ready=outstanding && !local_err && take && !rst;
    assign consume=result.valid && take;
    assign space=(!outstanding || consume) && !rst;
    // Predecode each source in parallel with grant selection.
    // Only the CPU can access boot memory.
    wire dma_ok=(dma.addr & ~(MAIN_RAM_SIZE-1))==MAIN_RAM_BASE;
    wire dbg_ok=(dbg.addr & ~(MAIN_RAM_SIZE-1))==MAIN_RAM_BASE;
    wire cpu_ok=(cpu.addr & ~(MAIN_RAM_SIZE-1))==MAIN_RAM_BASE ||
                (cpu.addr & ~(BOOT_ROM_SIZE-1))==BOOT_ROM_BASE ||
                (cpu.addr & ~(BOOT_RAM_SIZE-1))==BOOT_RAM_BASE;
    assign allowed=grant==CPU ? cpu_ok : grant==DMA ? dma_ok : dbg_ok;
    assign requesting=chosen.valid && space;
    always_comb begin
        tx=chosen;
        tx.valid=requesting && allowed;
    end
    assign accept=requesting && (!allowed || tx_ready);
    assign cpu_ready=grant==CPU && space && (!allowed || tx_ready);
    assign dma_ready=grant==DMA && space && (!allowed || tx_ready);
    assign dbg_ready=grant==DBG && space && (!allowed || tx_ready);
    assign idle=!locked && !outstanding && !requesting && !(EARLY_GRANT && dma.valid && !debug_mode);
    always_ff @(posedge clk) begin
        if(rst) begin
            locked<=0;
            outstanding<=0;
            local_err<=0;
            owner<=CPU;
            turn<=0;
        end else begin
            // Keep CPU.valid out of the address mux and IF collision comparator.
            // With no CPU request, an unreserved DMA offer waits at most one
            // extra arbitration cycle. A held grant still has priority.
            if(EARLY_GRANT && !debug_mode && dma.valid && !cpu.valid) turn<=1;
            if(requesting && !accept) begin
                locked<=1;
                held<=grant;
            end
            if(consume) outstanding<=0;
            if(accept) begin
                locked<=0;
                owner<=grant;
                outstanding<=1;
                local_err<=!allowed;
                if(grant!=DBG) turn<=grant==CPU;
            end
        end
    end
endmodule
