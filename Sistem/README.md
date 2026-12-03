# Sistem Klasifikasi Kesadaran — Segmentasi Adaptif CTXSEG + TCN

Semua berkas yang dibutuhkan sudah ada di dalam folder ini. Path yang dipakai bersifat
relatif terhadap folder `sistem`, jadi folder ini boleh dipindah ke lokasi mana pun.

## Cara menjalankan

Buka MATLAB R2024b, pindah ke folder `sistem`, lalu ketik:

```
mulai            % menu pilihan
mulai('gui')     % GUI real-time (Muse 2 -> BlueMuse -> LSL -> MATLAB)
mulai('replay')  % GUI replay: memutar ulang rekaman Muse 2 untuk pengujian
mulai('latih')   % jalur pelatihan dengan dataset EEG-BIS 24 case
```

## Struktur folder

```
sistem\
├─ mulai.m                 titik masuk sistem
├─ data\
│  ├─ dataset\             case1.mat ... case26.mat (EEG-BIS, Liu et al., 2018)
│  └─ rekaman\             rekaman Muse 2: sadar\ (5 subjek) dan pasien rumah sakit
├─ external\
│  └─ liblsl-Matlab\       pustaka Lab Streaming Layer untuk MATLAB (Win64)
├─ pelatihan\              jalur pelatihan
│  ├─ main_pelatihan.m     memanggil seluruh fungsi di bawah
│  ├─ baca_dataset.m       membaca case*.mat + sinkronisasi BIS ke EEG
│  ├─ pra_pemrosesan.m     notch 50 Hz, bandpass 0,5–63 Hz, koreksi DC offset
│  ├─ pelabelan_bis.m      label per sampel (BIS < 65 / > 85)
│  ├─ ctxseg.m             segmentasi adaptif CTXSEG (Algorithm 1)
│  ├─ evaluasi_batas.m     metrik Count, Delay, Sensitivity, Similarity (pemilihan α)
│  ├─ bentuk_segmen.m      potong segmen, label mayoritas, normalisasi
│  ├─ label_segmen.m       label mayoritas satu segmen
│  ├─ normalisasi_robust.m robust scaling (median, IQR)
│  └─ gambar_*.m           grafik Bab 5
├─ gui\                    aplikasi real-time
│  ├─ GUI_Monitoring_2024badaptive.mlapp
│  ├─ pra_pemrosesan_cepat.m, segmentasi_adaptif.m,
│  │  klasifikasi_window.m, kualitas_sinyal_realtime.m
│  ├─ model\model_final_ctxseg_walther_wsec8_iir.mat
│  └─ logo (*.png)
├─ pengujian\              pengujian Bab 6
│  ├─ GUI_Monitoring_Replay2024b.m   GUI replay
│  ├─ daftar_data_uji.m, koreksi_noise.m, uji_*.m, hitung_metrik_*.m, gambar_*.m
│  ├─ model\model_final_ctxseg_walther_wsec0p5.mat
│  └─ hasil_gui_replay\    keluaran GUI replay
└─ hasil\                  segmented_ctxseg.mat dan gambar Bab 5/6
```

## Kebutuhan perangkat

- MATLAB R2024b dengan Signal Processing Toolbox, Statistics and Machine Learning
  Toolbox, dan Deep Learning Toolbox.
- Hanya untuk GUI real-time: aplikasi BlueMuse (Windows) yang sudah terpasang dan
  Muse 2 EEG Headband. GUI replay dan pelatihan tidak memerlukan BlueMuse maupun Muse 2.
- Pelatihan TCN (bagian Muhammad Zurin Hanandi) memakai `hasil\segmented_ctxseg.mat`.
- `pengujian\putar_ulang_hpelm.py` hanya dipakai untuk pembanding HPELM dan memerlukan
  kode aplikasi penelitian sebelumnya (Nashrullah, 2025) di luar folder ini.
