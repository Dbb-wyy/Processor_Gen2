module port_signature (
  `include "core_ports.svh"
);
endmodule

module contract_tb;
  import core_types_pkg::*;
  logic clk, rst, ready, accept;
  data_req_t req;
  rsp_t rsp;
  channel_check #(.WIDTH($bits(data_req_t))) dut(clk,rst,req.valid,ready,req,rsp,accept);
  task automatic tick;
    #1 clk=1;
    #1 clk=0;
  endtask
  initial begin
    clk=0; rst=1; req='0; rsp='0; ready=0; accept=1; tick();
    rst=0;
    if ($test$plusargs("unexpected_rsp")) begin rsp.valid=1; tick(); end
    req='{valid:1,addr:32'h30000000,write:1,be:4'hf,wdata:65};
    tick();
    if ($test$plusargs("unstable_req")) req.wdata=66;
    ready=1; tick();
    if ($test$plusargs("second_req")) tick();
    req='0; tick(); tick();
    rsp.valid=1; accept=0; tick();
    if ($test$plusargs("unstable_rsp")) rsp.err=1;
    tick();
    accept=1; tick(); // consume store acknowledgement
    rsp='0; req.valid=1; req.addr=32'h10000000; req.be=15; tick();
    repeat (4) begin
      rsp.valid=1; rsp.rdata=req.addr;
      req.addr=req.addr+4;
      tick(); // previous read response + next request
    end
    req='0; rsp.err=1; tick();
    rsp='0; tick();
    $display("contract smoke PASS");
    $finish;
  end
endmodule
