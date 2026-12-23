// M06 IALIGN=32. One word can wait in skid, a second in the response
// channel. A held request must handshake even if the PC is redirected.
module fetch32 #(parameter logic [31:0] RESET_PC=0)(
    input logic clk,rst,redirect,
    input logic [31:0] target,
    output core_types_pkg::fetch_req_t req,
    input logic grant,
    input core_types_pkg::rsp_t rsp,
    output logic take,
    output logic valid,
    output logic [31:0] pc,insn,
    output logic fault,
    input logic consume
);
    logic [31:0] next_pc,sent_pc,old_addr,held_pc,held_insn;
    logic held_fault,held,pending,discard,old_offer;
    wire arriving=pending && rsp.valid && !discard;
    assign valid=held || arriving;
    assign pc=held ? held_pc : sent_pc;
    assign insn=held ? held_insn : rsp.rdata;
    assign fault=held ? held_fault : rsp.err;
    // Once skid is full, release it before accepting another response.
    // Keeps branch and downstream stall decisions off the BRAM enable.
    assign take=pending && (discard || !held);
    wire popped=rsp.valid && take;
    assign req.valid=!rst && (!pending || popped);
    assign req.addr=old_offer ? old_addr : next_pc;
    wire fired=req.valid && grant;
    always_ff @(posedge clk) begin
        if(rst) begin
            next_pc<=RESET_PC;
            pending<=0;
            held<=0;
            discard<=0;
            old_offer<=0;
        end else begin
            if(redirect) next_pc<=target;
            else if(fired && !old_offer) next_pc<=next_pc+4;
            if(fired) begin
                pending<=1;
                sent_pc<=req.addr;
                discard<=old_offer || redirect;
                old_offer<=0;
            end else begin
                if(popped) pending<=0;
                if(redirect && pending) discard<=1;
                if(redirect && req.valid) begin
                    old_offer<=1;
                    old_addr<=req.addr;
                end
            end
            // Capture the word whenever the slot is empty. Only the valid
            // bit needs the late decode/consume decision.
            if(!held) begin
                held_pc<=sent_pc;
                held_insn<=rsp.rdata;
                held_fault<=rsp.err;
            end
            if(redirect || consume) held<=0;
            else if(arriving && take) held<=1;
        end
    end
endmodule
