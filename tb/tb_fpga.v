`timescale 1ns/1ps
module tb_fpga;
    reg clk = 0, btnC = 0, btnU = 0;
    reg [3:0] sw = 0;
    wire [6:0] seg; wire [3:0] an; wire [1:0] led;
    reg [3:0] expected [0:99];
    integer k, err = 0;
    fpga_top dut (.clk(clk), .btnC(btnC), .btnU(btnU), .sw(sw), .seg(seg), .an(an), .led(led));
    always #5 clk = ~clk;
    initial begin
        $readmemh("expected.hex", expected);
        btnU = 1; #400; btnU = 0; #400;
        for (k = 0; k < 10; k = k + 1) begin
            sw = k; btnC = 1; #400; btnC = 0;
            #100000;
            if (!led[0] || dut.digit !== expected[k]) err = err + 1;
            $display("sw=%0d -> digit=%0d seg=%b", k, dut.digit, seg);
        end
        if (err == 0) $display("FPGA TOP: PASS");
        else $display("FPGA TOP: FAIL");
        $finish;
    end
endmodule
