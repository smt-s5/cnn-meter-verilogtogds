// Demo Basys 3: sw[3:0] pilih gambar 0..9, btnC mulai, btnU reset, hasil di 7-segment
module fpga_top (
    input  wire       clk,      // 100 MHz
    input  wire       btnC,
    input  wire       btnU,
    input  wire [3:0] sw,
    output reg  [6:0] seg,
    output wire [3:0] an,
    output wire [1:0] led       // led0 = selesai, led1 = sibuk
);
    reg [1:0] div = 0;
    always @(posedge clk) div <= div + 2'd1;
    wire clk25;
`ifdef SIM
    assign clk25 = div[1];
`else
    BUFG u_bufg (.I(div[1]), .O(clk25));
`endif

    reg [2:0] sync_c = 0, sync_u = 0;
    always @(posedge clk25) begin
        sync_c <= {sync_c[1:0], btnC};
        sync_u <= {sync_u[1:0], btnU};
    end
    wire rst = sync_u[1];
    wire go  = sync_c[1] & ~sync_c[2];

    reg [7:0] images [0:639];            // 10 gambar pertama
    initial $readmemh("fpga_images.hex", images);

    reg       loading = 0, start = 0, shown = 0;
    reg [5:0] p = 0;
    reg [3:0] sel = 0;
    wire      busy, done;
    wire [3:0] digit;
    wire [9:0] addr = {sel, 6'd0} + {4'd0, p};

    always @(posedge clk25) begin
        start <= 0;
        if (rst) begin loading <= 0; shown <= 0; p <= 0; end
        else if (go && !loading && !busy) begin
            loading <= 1; p <= 0; shown <= 0;
            sel <= (sw > 4'd9) ? 4'd9 : sw;
        end else if (loading) begin
            p <= p + 6'd1;
            if (p == 6'd63) begin loading <= 0; start <= 1; end
        end
        if (done) shown <= 1;
    end

    top u_cnn (.clk(clk25), .rst(rst), .pix_valid(loading), .pix_in(images[addr]),
               .start(start), .busy(busy), .done(done), .digit(digit));

    assign an  = 4'b1110;
    assign led = {busy, shown};
    always @(*) begin                     // aktif rendah, urutan {g,f,e,d,c,b,a}
        case (shown ? digit : 4'hF)
            4'd0: seg = 7'b1000000;  4'd1: seg = 7'b1111001;
            4'd2: seg = 7'b0100100;  4'd3: seg = 7'b0110000;
            4'd4: seg = 7'b0011001;  4'd5: seg = 7'b0010010;
            4'd6: seg = 7'b0000010;  4'd7: seg = 7'b1111000;
            4'd8: seg = 7'b0000000;  4'd9: seg = 7'b0010000;
            default: seg = 7'b0111111;    // "-"
        endcase
    end
endmodule
