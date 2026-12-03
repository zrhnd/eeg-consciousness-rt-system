# Integrasi MATLAB dengan Stream LSL dari BlueMuse

Dokumen ini merangkum langkah teknis untuk menerima stream EEG Muse 2 di MATLAB, setelah BlueMuse mem-publish-nya sebagai stream LSL (lihat percakapan sebelumnya soal cara pakai BlueMuse). Awalnya ditulis sebagai rencana murni (instalasi ditunda), tapi **12 Agustus 2026 dikonfirmasi user dan diverifikasi langsung**: BlueMuse dan `liblsl-Matlab` **sudah terpasang lebih dulu** di komputer ini (dari sesi kerja lain, di luar folder proyek `D:\SKRIPSI`) — lihat status di Bagian 1.

## Ringkasan Alur

```
Muse 2 (EEG, 256 Hz) --BLE--> BlueMuse --LSL outlet (type='EEG')--> MATLAB (liblsl-Matlab inlet) --pilih kanal AF7--> pipeline pra-pemrosesan
```

## 1. Library yang Dibutuhkan: `liblsl-Matlab`

MATLAB tidak punya dukungan LSL bawaan — perlu binding resmi dari proyek Lab Streaming Layer: [`labstreaminglayer/liblsl-Matlab`](https://github.com/labstreaminglayer/liblsl-Matlab).

**Status (dicek langsung, bukan asumsi):**
- **BlueMuse**: terkonfirmasi terinstal — terdaftar sebagai aplikasi Windows (`Get-StartApps` menemukan `BlueMuse`, AppID `07220b98-ffa5-4000-9f7c-e168a00899a6_...`).
- **`liblsl-Matlab`**: awalnya ditemukan ter-clone di `D:\ASPEN EEG\liblsl-Matlab` (proyek lain, di luar repo ini) — atas permintaan user (12 Agustus 2026), sekarang **sudah disalin ke dalam repo ini**: **`external/liblsl-Matlab`** (yaitu `D:\SKRIPSI\external\liblsl-Matlab`). Disalin via `robocopy` (170 file, ~1,88 MB), file khusus git/CI (`.git`, `.gitignore`, `.travis.yml`, `appveyor.yml`, `.bintray.json`) sengaja dikecualikan karena `.git`-nya adalah pointer submodule milik repo lain (`gitdir: ../../.git/modules/LSL/liblsl-matlab`), tidak relevan/valid di luar repo aslinya. Folder asal di `D:\ASPEN EEG` **tidak dihapus/dipindah** — tetap utuh untuk proyek lain itu, cuma disalin (copy, bukan move), supaya tidak mengganggu proyek lain yang mungkin masih memakainya.
- **Diverifikasi ulang khusus untuk salinan baru** ini (bukan cuma percaya hasil copy): `matlab -batch` dijalankan dengan `restoredefaultpath` dulu (supaya path lama ke `D:\ASPEN EEG` tidak ikut terpakai), lalu `addpath(genpath('D:\SKRIPSI\external\liblsl-Matlab'))`, lalu `lsl_loadlib()` — berhasil, versi library **114**, sama seperti salinan asli. Artinya salinan di dalam repo ini **berfungsi mandiri**, tidak bergantung pada folder asal.

**Langkah instalasi (riwayat — sudah selesai, tidak perlu diulang untuk salinan di `external/liblsl-Matlab`):**
1. Clone/download repo `liblsl-Matlab`.
2. Sediakan binary `liblsl` — ada 3 opsi (dari README resmi):
   - Dibiarkan saja — akan otomatis ter-download saat pertama kali dibutuhkan (bisa gagal tergantung koneksi/permission).
   - Download precompiled library dari halaman release `liblsl`, taruh manual di folder `liblsl-Matlab/bin`.
   - Build dari source sendiri.
3. Build file MEX: dari root repo di MATLAB jalankan `build_mex` (atau via command line: `matlab -nodesktop -nosplash -r 'build_mex'`). Butuh compiler C++ terpasang (di Windows biasanya Visual Studio).
4. Tambahkan folder `liblsl-Matlab` ke MATLAB path (rekursif): `addpath(genpath('path/to/liblsl-Matlab'))`, atau lewat menu File → Set Path.

### Cara referensikan dari script proyek ini

Supaya portable (tidak bergantung pada MATLAB path global milik komputer tertentu — inti alasan salinan ini dibuat), script MATLAB di repo ini sebaiknya menambahkan path **relatif terhadap lokasi file itu sendiri**, bukan path absolut, contoh:

```matlab
addpath(genpath(fullfile(fileparts(mfilename('fullpath')), '..', 'external', 'liblsl-Matlab')));
```

(sesuaikan jumlah `'..'` dengan kedalaman folder script MATLAB nanti relatif terhadap root repo). Dengan begini, proyek ini tetap bisa jalan di komputer lain (mis. laptop RSSA, komputer dosen) selama folder `external/liblsl-Matlab` ikut disalin/di-clone bersama repo — tidak perlu instalasi ulang manual seperti sebelumnya.

**Catatan**: MATLAB path global di komputer ini kemungkinan masih memuat path lama ke `D:\ASPEN EEG\liblsl-Matlab` juga (belum dihapus, di luar scope perubahan ini) — tidak masalah, kedua salinan isinya identik, tidak menyebabkan konflik fungsional, cuma redundan.

## 2. Kode Dasar: Resolve Stream & Baca Data

Contoh resmi dari `liblsl-Matlab/examples/ReceiveData.m` (dikutip apa adanya):

```matlab
%% instantiate the library
disp('Loading the library...');
lib = lsl_loadlib();

% resolve a stream...
disp('Resolving an EEG stream...');
result = {};
while isempty(result)
    result = lsl_resolve_byprop(lib,'type','EEG'); end

% create a new inlet
disp('Opening an inlet...');
inlet = lsl_inlet(result{1});

disp('Now receiving data...');
while true
    % get data from the inlet
    [vec,ts] = inlet.pull_sample();
    fprintf('%.2f\t',vec);
    fprintf('%.5f\n',ts);
end
```

`lsl_resolve_byprop(lib,'type','EEG')` mencari stream LSL manapun yang tipe metadata-nya `'EEG'` — BlueMuse mem-publish stream EEG-nya dengan tipe ini, jadi tidak perlu tahu nama persis stream-nya (bisa berbeda per versi BlueMuse/nama device).

## 3. Pola yang Lebih Cocok untuk Real-Time: `pull_chunk`

`pull_sample()` di atas membaca satu sampel per panggilan (cocok untuk demo/debug). Untuk buffering sinyal secara kontinu ke pipeline klasifikasi real-time proyek ini, pola **`pull_chunk`** lebih sesuai (dari `ReceiveDataInChunks.m`, dikutip apa adanya):

```matlab
while true
    [chunk,stamps] = inlet.pull_chunk();
    for s=1:length(stamps)
        fprintf('%.2f\t',chunk(:,s));
        fprintf('%.5f\n',stamps(s));
    end
    pause(0.05);
end
```

`chunk` berbentuk `(n_channel x n_sample_baru)` — cocok langsung diakumulasi ke buffer sliding-window (30 detik, stride 5 detik, sesuai pipeline pra-pemrosesan prototipe, commit `81e14e4` — TENTATIF, panjang segmen final masih menunggu keluaran tahap segmentasi) untuk proyek ini nanti, alih-alih diproses satu sampel per satu sampel.

## 4. Memilih Kanal AF7

Batasan masalah proposal skripsi menetapkan kanal yang dipakai penelitian ini adalah **AF7** saja (dari 4 kanal Muse 2: TP9, AF7, AF8, TP10). Urutan kanal ini **diverifikasi langsung dari source code BlueMuse** (`BlueMuse.App/Misc/Constants.cs`, komentar: *"Muse no AUX GATT characteristics for the 4 EEG channels, in order: TP9-AF7-AF8-TP10. Applies to SMXT and Muse 2."*) — jadi tiap baris `chunk`/`vec` yang diterima MATLAB terurut:

| Indeks (1-based, MATLAB) | Kanal |
|---|---|
| 1 | TP9 |
| 2 | **AF7** ← dipakai proyek ini |
| 3 | AF8 |
| 4 | TP10 |

Jadi ambil `chunk(2,:)` (atau `vec(2)` untuk `pull_sample`) sebagai sinyal yang diproses lebih lanjut.

**Sudah dikonfirmasi empiris (12 September 2026)**: urutan ini awalnya cuma terverifikasi dari source code BlueMuse (Agustus 2026), tapi sekarang sudah diuji langsung ke perangkat Muse 2 sungguhan oleh user (di laptopnya sendiri) — urutan kanal TP9-AF7-AF8-TP10 (AF7 di indeks ke-2) **cocok persis** dengan dugaan dari source code. Tidak perlu diverifikasi ulang lagi kecuali BlueMuse di-*update* ke versi yang berbeda dari yang dipakai saat pengujian ini.

## 5. Yang Belum Dikerjakan / Perlu Diverifikasi Saat Implementasi

- [x] Instalasi `liblsl-Matlab` — **sudah selesai**, dan sekarang tersalin ke dalam repo di `external/liblsl-Matlab` (Bagian 1), terverifikasi berfungsi mandiri (`lsl_loadlib()` berhasil, versi 114).
- [ ] Script MATLAB proyek ini pakai `addpath` relatif ke `external/liblsl-Matlab` seperti dicontohkan di Bagian 1, bukan mengandalkan path global komputer.
- [x] Coba `ReceiveData.m`/`ReceiveDataInChunks.m` (Bagian 2-3) dengan BlueMuse benar-benar streaming dari Muse 2 asli — **selesai, berhasil** (12 September 2026, diuji user di laptopnya sendiri): BlueMuse terpasang lewat `Install.ps1` (perlu Developer Mode diaktifkan dulu di Settings -> Privacy & Security -> For Developers, dan `Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass` supaya skrip PowerShell-nya bisa jalan), Muse 2 tersambung, MATLAB berhasil menerima data lewat `pull_chunk`.
- [x] Verifikasi empiris urutan & jumlah kanal langsung dari metadata stream BlueMuse (Bagian 4) — **selesai, berhasil** (12 September 2026): urutan kanal cocok persis dengan dugaan dari source code (AF7 di indeks ke-2).
- [ ] Rancang buffer sliding-window (30s/5s) di MATLAB berbasis `pull_chunk`, disambungkan ke pipeline pra-pemrosesan (notch → lowpass/decimate → DC offset → normalisasi) yang sudah diporting dari pipeline pra-pemrosesan (commit `81e14e4`).
- [ ] Uji end-to-end: BlueMuse streaming → MATLAB inlet → buffer → klasifikasi TCN → tampil di GUI, sekaligus ukur waktu komputasinya (rumusan masalah #3).

## Referensi

- [BlueMuse (kowalej)](https://github.com/kowalej/BlueMuse)
- [BlueMuse Constants.cs — urutan kanal EEG Muse](https://github.com/kowalej/BlueMuse/blob/master/BlueMuse.App/Misc/Constants.cs)
- [liblsl-Matlab (labstreaminglayer)](https://github.com/labstreaminglayer/liblsl-Matlab)
- [liblsl-Matlab README](https://github.com/labstreaminglayer/liblsl-Matlab/blob/master/README.md)
- [ReceiveData.m](https://github.com/labstreaminglayer/liblsl-Matlab/blob/master/examples/ReceiveData.m)
- [ReceiveDataInChunks.m](https://github.com/labstreaminglayer/liblsl-Matlab/blob/master/examples/ReceiveDataInChunks.m)
