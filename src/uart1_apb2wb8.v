module uart1_apb2wb8 #(
  parameter APB_ADDR_WIDTH = 32
) (
  input  wire                        clk,
  input  wire                        rst_n,
  input  wire [APB_ADDR_WIDTH-1:0]   PADDR,
  input  wire [31:0]                 PWDATA,
  input  wire                        PWRITE,
  input  wire                        PSEL,
  input  wire                        PENABLE,
  output reg  [31:0]                 PRDATA,
  output wire                        PREADY,
  output wire                        PSLVERR,

  output wire [2:0]                  wb_adr,
  output wire [7:0]                  wb_dat_i,
  input  wire [7:0]                  wb_dat_o,
  output wire                        wb_we,
  output wire                        wb_cyc,
  output wire                        wb_stb,
  input  wire                        wb_ack
);

  reg [31:0] wb_rdata_r;

  assign wb_adr   = PADDR[4:2];
  assign wb_dat_i = PWDATA[7:0];
  assign wb_we    = PWRITE;

  // Start the Wishbone request in APB setup phase so the UART core can see
  // the transaction as early as possible.
  assign wb_cyc   = PSEL;
  assign wb_stb   = PSEL;

  assign PREADY   = 1'b1;
  assign PSLVERR  = 1'b0;

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      wb_rdata_r <= 32'b0;
      PRDATA     <= 32'b0;
    end else begin
      if (wb_ack) begin
        wb_rdata_r <= {24'b0, wb_dat_o};
      end

      if (PSEL && PENABLE && !PWRITE) begin
        PRDATA <= wb_ack ? {24'b0, wb_dat_o} : wb_rdata_r;
      end else begin
        PRDATA <= 32'b0;
      end
    end
  end

endmodule
