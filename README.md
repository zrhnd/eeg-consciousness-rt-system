# EEG Consciousness RT System

Sistem klasifikasi kesadaran real-time dari sinyal EEG satu kanal (Muse 2, kanal AF7), hasil gabungan dua skripsi mahasiswa Teknik Komputer, Universitas Brawijaya:

- **Adaptive segmentation (CTXSEG)**
- **Temporal Convolutional Network (TCN)**

## Alur sistem

```
Muse 2 (256 Hz) --BLE--> BlueMuse --LSL--> Akuisisi & Pra-pemrosesan real-time
    --> CTXSEG (segmentasi adaptif) --> TCN (klasifikasi Sadar / Tidak Sadar) --> GUI
```

## Struktur repo dan kepemilikan

| Folder | Milik | Isi |
|---|---|---|
| `segmentasi/` | Moh Anas Masrur | Akuisisi, pra-pemrosesan real-time, dan segmentasi adaptif |
| `Sistem/` | Moh Anas Masrur | Sistem lengkap skripsi CTXSEG: pelatihan TCN dengan segmentasi CTXSEG, GUI real-time, GUI replay, program pengujian, data rekaman Muse 2, dan hasil pengujian (lihat `Sistem/README.md`) |
| `TCN/` | Muhammad Zurin Hanandi Abdillah | Model TCN, GUI, dan dokumentasi pendukungnya |
| `external/` | Bersama | Dependensi pihak ketiga (`liblsl-Matlab` untuk menerima stream LSL di MATLAB) |

Masing-masing hanya menyunting isi folder miliknya sendiri. Struktur di dalam `segmentasi/`, `Sistem/`, dan `TCN/` bebas ditata oleh pemiliknya masing-masing.

## Requirement

- MATLAB R2024b, dengan Signal Processing Toolbox dan Deep Learning Toolbox.
- `external/liblsl-Matlab/` untuk menerima stream LSL dari BlueMuse — lihat `TCN/docs/akuisisi-lsl-matlab.md` untuk detail setup.

## Status

Proyek skripsi sedang berjalan. Struktur repo ini baru disusun; kode fungsional TCN (arsitektur, pelatihan, evaluasi) dan CTXSEG akan menyusul.
