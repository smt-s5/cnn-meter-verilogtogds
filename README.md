# Klasifikasi Digit Meteran Listrik/Air 8×8 dengan CNN INT8 untuk Pembacaan Otomatis pada Smart Meter

## 1. Keperluan
| Kebutuhan | Untuk |
|---|---|
| Ubuntu / WSL2 (Windows) | semua langkah |
| Python 3, numpy, pillow | training |
| Icarus Verilog, GTKWave | simulasi |
| Yosys | cek sintesis |
| Vivado + board Basys 3 | demo FPGA |
| Nix + LibreLane (PDK SKY130) | RTL ke GDS |

```bash
sudo apt update
sudo apt install -y python3-pip python3-numpy python3-pil iverilog gtkwave yosys make
```

## 2. Isi folder
```
python/train_quantize.py  dataset, training, kuantisasi, ekspor
src/top.v                 CNN + FSM + 1 MAC
src/weights_rom.v         bobot (dibuat otomatis)
src/params.vh             nilai shift (dibuat otomatis)
tb/tb_top.v, tb_fpga.v    testbench
fpga/fpga_top.v, basys3.xdc
data/*.hex                gambar uji, jawaban golden, skor
config.json               LibreLane
```

## 3. Arsitektur
Input 8×8 → Conv 3×3 (4 filter) → ReLU → geser 9 bit → MaxPool 2×2 → FC 36→10 → argmax.
Bobot dan aktivasi INT8, bias dan akumulator 24 bit.

FSM: `IDLE → CONV_MAC (9 siklus) → CONV_POOL → ... → FC_MAC (36 siklus) → FC_CMP → IDLE`.
Total 1810 siklus per gambar, atau sekitar 72 µs pada 25 MHz.

Protokol: kirim 64 piksel (0..127) dengan `pix_valid=1`, beri pulsa `start`, tunggu pulsa `done`, baca `digit`.

## 4. Alur pengerjaan (jalankan dari folder utama)

### Langkah 1 - Training
```bash
make train
```
Untuk memakai foto meter asli, potong per digit lalu simpan di `data_asli/0/` sampai `data_asli/9/`, kemudian jalankan ulang `make train` dan semua langkah sesudahnya.

### Langkah 2 - Simulasi RTL
```bash
make sim       # harus muncul HASIL: PASS
make wave      # tampilkan clk, start, done, digit, state, acc
make sim-fpga  # harus muncul FPGA TOP: PASS
```

### Langkah 3 - Cek sintesis dan simulasi netlist
```bash
make synth     # statistik di synth.log
make gls       # simulasi netlist generik Yosys (bukan netlist SKY130)
```

### Langkah 4 - FPGA (Vivado)
1. Create Project, pilih part `xc7a35tcpg236-1` (Basys 3).
2. Add design sources: `src/top.v`, `src/weights_rom.v`, `src/params.vh`, `fpga/fpga_top.v`, `data/fpga_images.hex`.
3. Add constraints: `fpga/basys3.xdc`. Set `fpga_top` sebagai top.
4. Run Synthesis → Implementation → Generate Bitstream → Program Device.
5. Atur SW3..SW0 (0–9), tekan BTNC. Digit muncul di 7-segment dan LD0 menyala. BTNU untuk reset.
6. Catat Utilization, Timing (WNS), dan Power.

### Langkah 5 - LibreLane (RTL ke GDS)
Pasang Nix dan cache-nya sesuai panduan:
https://librelane.readthedocs.io/en/latest/getting_started/newcomers/index.html
```bash
git clone https://github.com/librelane/librelane/ ~/librelane
nix-shell ~/librelane/shell.nix
librelane --smoke-test
cd ~/meter_cnn
make gds      # hasil di runs/<tag>/final/
make view     # buka layout di KLayout
```
Cek di `runs/<tag>/final/metrics.json`: pelanggaran DRC, LVS, antenna, setup/hold slack, luas, daya.
Jika routing gagal, turunkan `FP_CORE_UTIL` (misalnya 25). Jika timing gagal, naikkan `CLOCK_PERIOD`.

## 5. Hasil yang sudah diuji
| Uji | Hasil |
|---|---|
| Akurasi float / INT8 (3000 gambar sintetis) | 100% / 100% |
| RTL vs golden model (100 gambar, digit dan 10 skor) | sama persis |
| Simulasi netlist generik Yosys | PASS |
| Top FPGA (10 gambar) | PASS |
| Perkiraan Artix-7 (Yosys, bukan Vivado) | ±430 LUT, ±150 FF, 1 DSP |

**Belum diuji:** Vivado, board fisik, dan LibreLane/GDS.

## 6. Keterbatasan (tulis di laporan)
- Akurasi 100% berasal dari data **sintetis** satu jenis huruf, jadi bukan akurasi di lapangan. Foto meter asli kemungkinan memberi hasil lebih rendah.
- Hanya satu digit. Deteksi dan pemotongan digit dari foto dilakukan di luar chip.
- Digit roda yang berada di antara dua angka belum ditangani.

## 7. Susunan laporan
Latar belakang → rancangan sistem → arsitektur CNN dan FSM → kuantisasi → simulasi (waveform) → FPGA (utilisasi, foto demo) → GDS (layout, DRC/LVS, timing, daya) → kesimpulan.
