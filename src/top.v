// CNN INT8 8x8: Conv3x3(4) -> ReLU -> MaxPool2x2 -> FC(10) -> argmax, 1 unit MAC
`include "params.vh"
module top (
    input  wire       clk,
    input  wire       rst,        // reset sinkron, aktif tinggi
    input  wire       pix_valid,  // tulis 1 piksel (64 piksel, baris demi baris)
    input  wire [7:0] pix_in,     // 0..127
    input  wire       start,
    output wire       busy,
    output reg        done,       // pulsa 1 siklus
    output reg  [3:0] digit
);
    localparam IDLE = 3'd0, CONV_MAC = 3'd1, CONV_POOL = 3'd2,
               FC_MAC = 3'd3, FC_CMP = 3'd4;
    reg [2:0] state;

    reg [7:0] img  [0:63];
    reg [7:0] pool [0:35];
    reg [5:0] wptr;

    reg [1:0] f, py, px, win;     // filter, posisi pool, posisi jendela 2x2
    reg [1:0] kr, kc;             // posisi kernel 3x3
    reg [5:0] pidx;               // indeks keluaran pool (0..35)
    reg [5:0] i;                  // indeks input FC (0..35)
    reg [3:0] n;                  // neuron FC (0..9)
    reg [8:0] faddr;              // alamat bobot FC (0..359)
    reg [7:0] pmax;
    reg signed [23:0] acc, best;

    wire [2:0] row = {py, win[1]} + {1'b0, kr};
    wire [2:0] col = {px, win[0]} + {1'b0, kc};
    wire [5:0] caddr = {f, 3'b000} + {3'b000, f} + {2'b00, kr, 1'b0} + {4'b0000, kr} + {4'b0000, kc}; // f*9+kr*3+kc

    wire signed [7:0]  cw, fw;
    wire signed [23:0] cb, fb;
    conv_w_rom u_cw (.addr(caddr), .data(cw));
    conv_b_rom u_cb (.addr(f),     .data(cb));
    fc_w_rom   u_fw (.addr(faddr), .data(fw));
    fc_b_rom   u_fb (.addr(n),     .data(fb));

    // Satu multiplier dipakai bersama oleh konvolusi dan FC
    wire signed [7:0]  mul_a = (state == FC_MAC) ? $signed(pool[i]) : $signed(img[{row, col}]);
    wire signed [7:0]  mul_b = (state == FC_MAC) ? fw : cw;
    wire signed [15:0] prod  = mul_a * mul_b;

    // ReLU -> geser -> saturasi 127
    wire signed [23:0] shifted = acc >>> `SHIFT;
    wire [7:0] act   = acc[23] ? 8'd0 : (shifted > 24'sd127) ? 8'd127 : shifted[7:0];
    wire [7:0] newmax = (act > pmax) ? act : pmax;

    assign busy = (state != IDLE);

    always @(posedge clk) begin
        if (state == IDLE && pix_valid) img[wptr] <= pix_in;
        if (state == CONV_POOL && win == 2'd3) pool[pidx] <= newmax;
    end

    always @(posedge clk) begin
        if (rst) begin
            state <= IDLE; done <= 1'b0; digit <= 4'd0; wptr <= 6'd0;
        end else begin
            done <= 1'b0;
            case (state)
            IDLE: begin
                if (pix_valid) wptr <= wptr + 6'd1;
                if (start) begin
                    wptr <= 6'd0;
                    f <= 0; py <= 0; px <= 0; win <= 0; kr <= 0; kc <= 0;
                    pidx <= 0; pmax <= 0;
                    state <= CONV_MAC;
                end
            end
            CONV_MAC: begin
                acc <= ((kr == 0 && kc == 0) ? cb : acc) + prod;
                if (kc == 2'd2) begin
                    kc <= 0;
                    if (kr == 2'd2) begin kr <= 0; state <= CONV_POOL; end
                    else kr <= kr + 2'd1;
                end else kc <= kc + 2'd1;
            end
            CONV_POOL: begin
                state <= CONV_MAC;
                win <= win + 2'd1;
                if (win != 2'd3) pmax <= newmax;
                else begin
                    pmax <= 0;
                    pidx <= pidx + 6'd1;
                    if (px != 2'd2) px <= px + 2'd1;
                    else begin
                        px <= 0;
                        if (py != 2'd2) py <= py + 2'd1;
                        else begin
                            py <= 0;
                            if (f != 2'd3) f <= f + 2'd1;
                            else begin i <= 0; n <= 0; faddr <= 0; state <= FC_MAC; end
                        end
                    end
                end
            end
            FC_MAC: begin
                acc   <= ((i == 0) ? fb : acc) + prod;
                faddr <= faddr + 9'd1;
                if (i == 6'd35) begin i <= 0; state <= FC_CMP; end
                else i <= i + 6'd1;
            end
            FC_CMP: begin
                if (n == 0 || acc > best) begin best <= acc; digit <= n; end
                if (n == 4'd9) begin done <= 1'b1; state <= IDLE; end
                else begin n <= n + 4'd1; state <= FC_MAC; end
            end
            default: state <= IDLE;
            endcase
        end
    end
endmodule
