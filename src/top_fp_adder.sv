module top_fp_adder(
  input  logic      clk,
  input  logic [15:0]      srca,
  input  logic [15:0]      srcb,
  input  logic             op,      // 0 = suma, 1 = resta  (a - b = a + (-b))
  input  logic [2:0]       rm,      // modo de redondeo   RNE=0, RTZ=1, RDN=2, RUP=3, RMM=4
  output logic [15:0]      result,
  output logic [4:0]       fflags   // {NV, DZ, OF, UF, NX}
);

//registros para medir timing en Quartus
logic [15:0] srca_reg, srcb_reg;
logic op_reg;
logic [2:0] rm_reg;
logic [15:0] result_reg;
logic [4:0] fflags_reg;

always_ff @(posedge clk) begin
    srca_reg <= srca;
    srcb_reg <= srcb;
    op_reg   <= op;
    rm_reg   <= rm;
end



  fp_adder u_fp_adder (
    .srca   (srca_reg),
    .srcb   (srcb_reg),
    .op     (op_reg),
    .rm     (rm_reg),
    .result (result_reg),
    .fflags (fflags_reg)
  );

  always_ff @(posedge clk) begin
    result <= result_reg;
    fflags <= fflags_reg;
  end


endmodule