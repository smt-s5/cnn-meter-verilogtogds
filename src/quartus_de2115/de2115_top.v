// Demo DE2-115: SW3..SW0 pilih gambar 0..9, KEY0 mulai, KEY1 reset, hasil di HEX0
module de2115_top (
    input  wire       CLOCK_50,   // 50 MHz
    input  wire [1:0] KEY,             // aktif rendah
    input  wire [3:0] SW,
    output reg  [6:0] HEX0,            // aktif rendah
    output wire [1:0] LEDG             // LEDG0 = selesai, LEDG1 = sibuk
);
    reg clk25 = 0;                     // 50 MHz / 2
    always @(posedge CLOCK_50) clk25 <= ~clk25;

    reg [2:0] sync_go = 0, sync_rst = 0;
    always @(posedge clk25) begin
        sync_go  <= {sync_go[1:0],  ~KEY[0]};
        sync_rst <= {sync_rst[1:0], ~KEY[1]};
    end
    wire rst = sync_rst[1];
    wire go  = sync_go[1] & ~sync_go[2];

    reg [7:0] images [0:639];          // 10 gambar, 64 piksel
    initial $readmemh("../data/fpga_images.hex", images);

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
            sel <= (SW > 4'd9) ? 4'd9 : SW;
        end else if (loading) begin
            p <= p + 6'd1;
            if (p == 6'd63) begin loading <= 0; start <= 1; end
        end
        if (done) shown <= 1;
    end

    top u_cnn (.clk(clk25), .rst(rst), .pix_valid(loading), .pix_in(images[addr]),
               .start(start), .busy(busy), .done(done), .digit(digit));

    assign LEDG = {busy, shown};
    always @(*) begin                  // urutan {g,f,e,d,c,b,a}
        case (shown ? digit : 4'hF)
            4'd0: HEX0 = 7'b1000000;  4'd1: HEX0 = 7'b1111001;
            4'd2: HEX0 = 7'b0100100;  4'd3: HEX0 = 7'b0110000;
            4'd4: HEX0 = 7'b0011001;  4'd5: HEX0 = 7'b0010010;
            4'd6: HEX0 = 7'b0000010;  4'd7: HEX0 = 7'b1111000;
            4'd8: HEX0 = 7'b0000000;  4'd9: HEX0 = 7'b0010000;
            default: HEX0 = 7'b0111111;  // "-"
        endcase
    end
endmodule
