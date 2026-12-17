`timescale 1ns/1ps
module tb_top;
    localparam N = 100;
    reg clk = 0, rst = 1, pix_valid = 0, start = 0;
    reg [7:0] pix_in = 0;
    wire busy, done;
    wire [3:0] digit;

    reg [7:0]  images [0:N*64-1];
    reg [3:0]  expected [0:N-1];
    reg [3:0]  labels [0:N-1];
    reg [23:0] scores [0:N*10-1];

    integer k, p, cycles;
    integer mismatch = 0, correct = 0, score_err = 0;

    top dut (.clk(clk), .rst(rst), .pix_valid(pix_valid), .pix_in(pix_in),
             .start(start), .busy(busy), .done(done), .digit(digit));

    always #20 clk = ~clk;   // 25 MHz

`ifndef GLS
    // bandingkan 10 skor FC dengan golden model (bit-exact)
    always @(posedge clk)
        if (dut.state == 3'd4 && dut.acc !== $signed(scores[k*10 + dut.n]))
            score_err = score_err + 1;
`endif

    initial begin
        $readmemh("data/test_images.hex", images);
        $readmemh("data/expected.hex", expected);
        $readmemh("data/labels.hex", labels);
        $readmemh("data/scores.hex", scores);
        $dumpfile("wave.vcd");
        $dumpvars(1, tb_top);
        $dumpvars(1, tb_top.dut);

        repeat (3) @(negedge clk);
        rst = 0;
        for (k = 0; k < N; k = k + 1) begin
            for (p = 0; p < 64; p = p + 1) begin
                @(negedge clk); pix_valid = 1; pix_in = images[k*64 + p];
            end
            @(negedge clk); pix_valid = 0; start = 1;
            @(negedge clk); start = 0;
            cycles = 0;
            while (!done) begin
                @(negedge clk); cycles = cycles + 1;
                if (cycles > 5000) begin $display("TIMEOUT"); $finish; end
            end
            if (digit !== expected[k]) mismatch = mismatch + 1;
            if (digit === labels[k])   correct  = correct + 1;
            if (k < 10) $display("gambar %0d: label=%0d  RTL=%0d  golden=%0d", k, labels[k], digit, expected[k]);
        end
        $display("--------------------------------------");
        $display("Beda dengan golden : %0d dari %0d", mismatch, N);
        $display("Skor FC tidak sama : %0d", score_err);
        $display("Akurasi            : %0d/%0d", correct, N);
        $display("Siklus per gambar  : %0d", cycles);
        if (mismatch == 0 && score_err == 0) $display("HASIL: PASS");
        else $display("HASIL: FAIL");
        $finish;
    end
endmodule
