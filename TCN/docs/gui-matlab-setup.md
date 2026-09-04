# Setup GUI Real-Time di MATLAB (App Designer)

Dokumen ini merangkum status kesiapan MATLAB untuk membangun GUI real-time proyek ini (visualisasi sinyal EEG + hasil klasifikasi, menjawab rumusan masalah #4 proposal skripsi). Status toolbox diverifikasi ulang lewat `ver` pada 2 September 2026; hasilnya di Bagian 2.

## 1. App Designer — Sudah Tersedia, Tidak Perlu Instalasi Terpisah

MATLAB App Designer (alat GUI resmi MATLAB sejak R2016a) sudah termasuk di instalasi **MATLAB dasar** — bukan toolbox terpisah, jadi tidak ada langkah "install" tersendiri untuk App Designer itu sendiri. Dikonfirmasi langsung dari instalasi MATLAB di komputer ini (`matlab -batch "ver"`):

```
MATLAB Version: 24.2.0.2833386 (R2024b) Update 4
Operating System: Microsoft Windows 11 Home Single Language Version 10.0 (Build 26200)
```

**Cara membuka**: ketik `appdesigner` di Command Window MATLAB, atau dari tab **Apps** → **App Designer**, atau **Home** → **New** → **App**.

## 2. Toolbox yang Relevan — Status di Komputer Ini

Dicek langsung (`ver`), bukan asumsi. Toolbox terpasang saat ini:

| Toolbox | Status | Relevansi ke proyek |
|---|---|---|
| Signal Processing Toolbox | **Terpasang** (24.2) | `fir1`, `filtfilt`, `cheby1`, `zp2sos` — satu-satunya toolbox yang benar-benar dibutuhkan `matlab/prapemrosesan.m`. |
| Statistics and Machine Learning Toolbox | **Terpasang** (24.2) | Berpotensi berguna untuk utilitas evaluasi (confusion matrix, dsb.). **Tidak** dipakai pipeline pra-pemrosesan: `prctile`/`iqr` sengaja tidak dipanggil karena konvensi persentilnya berbeda dari prototipe, jadi persentil dihitung lewat fungsi lokal. |
| Instrument Control Toolbox | **Terpasang** | Tidak esensial untuk jalur LSL (`liblsl-Matlab` pakai MEX sendiri, bukan lewat toolbox ini). |
| Control System Toolbox, Simulink, Stateflow, System Composer, Wavelet Toolbox | **Terpasang** | Tidak dipakai langsung di rencana pipeline saat ini. |
| **Deep Learning Toolbox** | **Terpasang** (24.2) | **Wajib** untuk TCN, dan sudah ada. Diverifikasi bukan sekadar dari daftar `ver`, tapi dengan mengecek keberadaan tiap fungsi yang dipakai rancangan arsitektur: `convolution1dLayer`, `dlnetwork`, `trainnet`, `trainingOptions`, `sequenceInputLayer`, `globalAveragePooling1dLayer`, `layerNormalizationLayer`, `additionLayer`, `dropoutLayer`, `reluLayer` — kesepuluhnya tersedia. |
| **DSP System Toolbox** | **BELUM terpasang** | **Opsional, tidak menghalangi.** Punya komponen visualisasi streaming siap pakai (`dsp.TimeScope`) yang cocok untuk plot EEG real-time. Tanpa toolbox ini GUI tetap bisa dibuat di App Designer pakai `animatedline`/`plot` + `drawnow limitrate` di dalam timer/callback — hanya lebih banyak kode sendiri. Ini satu-satunya toolbox yang masih kurang, dan tidak ada tahap pengerjaan yang terblokir karenanya. |

## 3. Cara Menambah Toolbox yang Kurang

Hanya relevan untuk DSP System Toolbox; Deep Learning Toolbox sudah terpasang.

1. Buka MATLAB → tab **Home** → **Add-Ons** → **Get Add-Ons** (atau lewat menu **Help** → **Add-Ons**).
2. Cari nama toolbox (`DSP System Toolbox`).
3. Klik **Install** — perlu koneksi internet dan akun MathWorks yang tertaut ke lisensi MATLAB yang sedang dipakai (lisensi terdeteksi di komputer ini: nomor `41250367`).
4. **Catatan lisensi**: ketersediaan toolbox tergantung jenis lisensi. Deep Learning Toolbox terbukti tercakup (sudah terpasang dan berfungsi); untuk DSP System Toolbox belum diverifikasi, cek langsung di Add-On Explorer kalau nanti diperlukan.

## 4. Rencana Struktur GUI (garis besar, belum diimplementasikan)

Berdasarkan rumusan masalah #4 proposal skripsi (GUI harus memvisualisasikan sinyal EEG dan hasil klasifikasi secara real-time):

- **Komponen 1 — Plot sinyal EEG**: menampilkan buffer sinyal AF7 terbaru (dari `pull_chunk` LSL, lihat `docs/akuisisi-lsl-matlab.md`), update berkala.
- **Komponen 2 — Indikator hasil klasifikasi**: menampilkan label Sadar/Tidak Sadar terkini dari model TCN, idealnya dengan riwayat singkat (mis. trace waktu, mirip trace BIS di `eda.ipynb` Bagian 2.1).
- **Komponen 3 — Status akuisisi**: info koneksi LSL/BlueMuse (tersambung/tidak), waktu komputasi per prediksi (untuk mengukur rumusan masalah #3 — real-time constraint).
- Timer/callback App Designer (`uifigure` + `timer` object, atau `startupFcn` dengan loop `pull_chunk` dijalankan via `timer` MATLAB) untuk update GUI berkala tanpa memblokir UI.

## 5. Yang Belum Dikerjakan / Perlu Diverifikasi

- [x] Instal **Deep Learning Toolbox** — **selesai**, terpasang versi 24.2 dan seluruh fungsi yang dibutuhkan rancangan TCN tersedia (diverifikasi 2 September 2026).
- [ ] **DSP System Toolbox** (opsional) — putuskan: pasang, atau build plot real-time manual dengan `animatedline` + `drawnow limitrate`. Tidak mendesak, GUI belum dikerjakan.
- [ ] Desain layout konkret App Designer (`.mlapp`) setelah pipeline akuisisi (`docs/akuisisi-lsl-matlab.md`) dan model TCN (MATLAB) sudah berjalan — GUI baru bisa diuji end-to-end setelah kedua itu ada.

## Referensi

- [MATLAB App Designer (dokumentasi resmi)](https://www.mathworks.com/products/matlab/app-designer.html)
- [Deep Learning Toolbox (dokumentasi resmi)](https://www.mathworks.com/products/deep-learning.html)
- [DSP System Toolbox (dokumentasi resmi)](https://www.mathworks.com/products/dsp-system.html)
