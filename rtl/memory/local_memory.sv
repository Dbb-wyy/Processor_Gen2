// One outstanding response per port. Data port accepts an already arbitrated
// request. External decoding must route MMIO around this block.
module local_memory #(
    parameter string ROM_FILE="",
    parameter string RAM_FILE=""
) (
    input logic clk, rst,
    input core_types_pkg::fetch_req_t fetch,
    output logic fetch_ready,
    output core_types_pkg::rsp_t inst,
    input logic inst_ready,
    input core_types_pkg::data_req_t data,
    output logic data_ready,
    output core_types_pkg::rsp_t resp,
    input logic resp_ready
);
    import soc_map_pkg::*;
    localparam int RW=$clog2(BOOT_ROM_SIZE), BW=$clog2(BOOT_RAM_SIZE),
                   MW=$clog2(MAIN_RAM_SIZE);
    (* ram_style="block" *) logic [31:0] ram [0:MAIN_RAM_SIZE/4-1];
    (* ram_style="block" *) logic [31:0] boot [0:BOOT_RAM_SIZE/4-1];
    (* rom_style="block" *) logic [31:0] rom [0:BOOT_ROM_SIZE/4-1];
    initial begin
        if(ROM_FILE!="") $readmemh(ROM_FILE,rom);
        if(RAM_FILE!="") $readmemh(RAM_FILE,ram);
    end
    wire im=fetch.addr[31:MW]==MAIN_RAM_BASE[31:MW];
    wire ir=fetch.addr[31:RW]==BOOT_ROM_BASE[31:RW];
    wire dm=data.addr[31:MW]==MAIN_RAM_BASE[31:MW];
    wire db=data.addr[31:BW]==BOOT_RAM_BASE[31:BW];
    wire dr=data.addr[31:RW]==BOOT_ROM_BASE[31:RW];
    wire legal_be=data.be==(4'b0001<<data.addr[1:0]) ||
                  (data.addr[0]==0 && data.be==(4'b0011<<data.addr[1:0])) ||
                  (data.addr[1:0]==0 && data.be==4'hf);
    wire bad_data=!legal_be || !(dm || db || (dr && !data.write));
    wire bad_fetch=(!im && !ir) || fetch.addr[1:0]!=0;
    wire d_fire=data.valid && data_ready;
    wire conflict=d_fire && data.write && legal_be && dm && im &&
                  fetch.addr[MW-1:2]==data.addr[MW-1:2];
    wire i_fire=fetch.valid && fetch_ready;
    logic [31:0] im_q,ir_q,dm_q,db_q,dr_q;
    logic iv,ie,dv,de;
    logic use_im,use_dm,use_db,store;
    assign data_ready=!rst && (!dv || resp_ready);
    assign fetch_ready=!rst && (!iv || inst_ready) && !conflict;
    assign inst={iv,ie,use_im ? im_q : ir_q};
    assign resp={dv,de,store ? 32'b0 : use_dm ? dm_q : use_db ? db_q : dr_q};
    always_ff @(posedge clk) begin
        if(rst) begin
            iv<=0;
            dv<=0;
        end else begin
            if(!iv || inst_ready) iv<=i_fire;
            if(data_ready) dv<=data.valid;
        end
        if(i_fire) begin
            ie<=bad_fetch;
            use_im<=im;
        end
        if(d_fire) begin
            de<=bad_data;
            use_dm<=dm;
            use_db<=db;
            store<=data.write;
        end
    end
    // The RAM output registers hold under backpressure, including when B
    // writes a word that A returned on a previous cycle.
    always @(posedge clk) begin
        if(i_fire && im && !bad_fetch) im_q<=ram[fetch.addr[MW-1:2]];
        if(i_fire && ir && !bad_fetch) ir_q<=rom[fetch.addr[RW-1:2]];
    end
    always @(posedge clk) begin
        if(d_fire && legal_be && dr && !data.write) dr_q<=rom[data.addr[RW-1:2]];
        if(d_fire && legal_be && dm) begin
            dm_q<=ram[data.addr[MW-1:2]];
            for(int i=0;i<4;i++)
                if(data.write && data.be[i])
                    ram[data.addr[MW-1:2]][8*i+:8]<=data.wdata[8*i+:8];
        end
        if(d_fire && legal_be && db) begin
            db_q<=boot[data.addr[BW-1:2]];
            for(int i=0;i<4;i++)
                if(data.write && data.be[i])
                    boot[data.addr[BW-1:2]][8*i+:8]<=data.wdata[8*i+:8];
        end
    end
endmodule
