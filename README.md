# EEG Consciousness RT System

Sistem klasifikasi kesadaran real-time dari sinyal EEG satu kanal (Muse 2, kanal AF7), hasil gabungan
dua skripsi mahasiswa Teknik Komputer, Universitas Brawijaya:

- **Adaptive segmentation (CTXSEG)** oleh Moh Anas Masrur
- **Temporal Convolutional Network (TCN)** oleh Muhammad Zurin Hanandi Abdillah

## Alur sistem

```
Muse 2 (256 Hz) --BLE--> BlueMuse --LSL--> Akuisisi & Pra-pemrosesan real-time
    --> CTXSEG (segmentasi adaptif) --> TCN (klasifikasi Sadar / Tidak Sadar) --> GUI
```

## Struktur folder

| Folder | Isi |
|---|---|
| `data/` | `dataset/` (EEG-BIS, Liu et al., 2018) dan `rekaman/` (rekaman Muse 2) |
| `external/` | Pustaka pihak ketiga (`liblsl-Matlab`, Win64) |
| `pelatihan/` | Pembacaan dataset, pra-pemrosesan, pelabelan, dan segmentasi CTXSEG |
| `tcn/` | Model utama: data latih, arsitektur, 5-fold, kalibrasi, model final, dan hasilnya (lihat `tcn/README.md`) |
| `gui/` | Aplikasi real-time beserta modelnya |
| `pengujian/` | Pengujian sistem dan keluarannya |
| `hasil/` | Gambar dan keluaran |
| `docs/` | Panduan akuisisi, panduan GUI, dan tangkapan layar |

## Cara menjalankan

Buka MATLAB, jadikan folder repositori ini sebagai folder kerja, lalu ketik:

```
mulai            % menu pilihan
mulai('gui')     % GUI real-time (Muse 2 -> BlueMuse -> LSL -> MATLAB)
mulai('replay')  % GUI replay: memutar ulang rekaman Muse 2 untuk pengujian
mulai('latih')   % jalur pelatihan CTXSEG dengan dataset EEG-BIS
```

Pelatihan dan pengujian model TCN dijalankan dari folder `tcn/`. Seluruh jalur bersifat relatif,
sehingga repositori boleh dipindah ke lokasi mana pun.

## Kebutuhan

- MATLAB R2024b atau lebih baru, dengan Signal Processing Toolbox, Statistics and Machine Learning
  Toolbox, dan Deep Learning Toolbox. Model utama dilatih di MATLAB R2026a.
- Hanya untuk GUI real-time: aplikasi BlueMuse (Windows) dan Muse 2 EEG Headband. Lihat
  `docs/akuisisi-lsl-matlab.md`. GUI replay dan pelatihan tidak memerlukannya.
- `hasil/segmented_ctxseg.mat` (1,1 GB) tidak disertakan karena melebihi batas GitHub, dan dibuat ulang
  oleh `pelatihan/main_pelatihan.m`.
- `pengujian/putar_ulang_hpelm.py` hanya untuk pembanding HPELM dan memerlukan kode aplikasi penelitian
  sebelumnya (Nashrullah, 2025) di luar repositori ini.
