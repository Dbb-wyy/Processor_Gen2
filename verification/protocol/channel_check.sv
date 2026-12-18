// Simulation only. Sample both channels at the rising edge.
module channel_check #(parameter int WIDTH=32)(
 input logic clk, rst, valid, ready,
 input logic [WIDTH-1:0] payload,
 input core_types_pkg::rsp_t rsp,
 input logic rsp_ready
);
  logic pending, hold_req, hold_rsp;
  logic [WIDTH-1:0] last;
  core_types_pkg::rsp_t saved;
  wire take = valid && ready;
  wire done = rsp.valid && rsp_ready;
  always_ff @(posedge clk) begin
    if (rst) begin
      pending <= 0;
      hold_req <= 0;
      hold_rsp <= 0;
    end else begin
      if (hold_req && (!valid || last != payload)) $fatal(1,"unstable_req");
      if (hold_rsp && saved != rsp) $fatal(1,"unstable_rsp");
      if (rsp.valid && !pending) $fatal(1,"unexpected_rsp");
      if (take && pending && !done) $fatal(1,"second_req");
      pending <= take || (pending && !done);
      hold_req <= valid && !ready;
      hold_rsp <= rsp.valid && !rsp_ready;
      last <= payload;
      saved <= rsp;
    end
  end
endmodule
