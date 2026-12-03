# Model Utama: TCN dengan Segmentasi Adaptif CTXSEG

Kode untuk membuat data latih sampai model final klasifikasi kesadaran (Sadar atau Tidak Sadar) dari
EEG satu kanal. Arsitektur dan hyperparameter TCN mengikuti kolom Seizure pada Tabel 3 Walther et al.
(2023), sedangkan data dipotong dengan segmentasi adaptif CTXSEG berjendela 8 detik (1.024 sampel).

Folder ini memuat jalur pelatihan dan hasil pengujian model pada data EEG-BIS. Akuisisi Muse 2,
prapemrosesan dan segmentasi waktu nyata, serta GUI ada di folder `gui/`, sedangkan pengujian sistem
ada di folder `pengujian/`.

## Daftar Berkas

| Tahap | Berkas | Isi |
|---|---|---|
| Data latih | `buat_data_latih.m` | Skrip utama: memproses 24 rekaman dengan memanggil empat berkas di bawahnya |
| Prapemrosesan | `prapemrosesan_data_latih.m` | Notch IIR 50 Hz, bandpass Butterworth orde 6 (0,5 sampai 63 Hz), koreksi DC offset |
| Segmentasi | `segmentasi_data_latih.m` | CTXSEG (jendela 8 detik, langkah 1 sampel, alpha 0,1) |
| Pelabelan | `pelabelan_data_latih.m` | Label dari nilai BIS |
| Normalisasi | `normalisasi_segmen.m` | Robust scaling (median dan IQR) tiap segmen |
| Arsitektur | `buat_tcn_seizure_replika.m` | Susunan jaringan TCN |
| Pelatihan dan pengujian | `latih_ctxseg_walther_1lipatan.m` | Satu lipatan pada 5-fold cross validation berbasis subjek |
| Kendali pelatihan | `latih_dengan_patience_lintas_resume.m` | Checkpoint dan early stopping yang tetap berlanjut setelah pelatihan terhenti |
| Kalibrasi | `latih_kalibrasi_ctxseg_walther_wsec8.m` | 22 subjek latih dan 2 subjek validasi (case6 dan case16) untuk mencari epoch terbaik |
| Model final | `latih_model_final_ctxseg_walther_wsec8.m` | Latih ulang jaringan baru dengan 24 subjek sampai epoch hasil kalibrasi |
| Metrik | `evaluasi_lipatan.m` | Confusion matrix, accuracy, precision, recall, dan F1 satu lipatan |
| Hasil pengujian | `gambar_confusion_matrix.m` | Confusion matrix lima iterasi dan ringkasan metrik |
| Jumlah segmen | `evaluasi_jumlah_segmen_lipatan.m` | Jumlah segmen Sadar dan Tidak Sadar tiap lipatan |

## Label

| Nilai BIS | Label |
|---|---|
| Kurang dari 65 | Tidak Sadar (0) |
| 65 sampai 85 | Zona transisi, tidak dipakai |
| Lebih dari 85 | Sadar (1) |

Nilai BIS negatif adalah tanda kesalahan alat. Label segmen mengikuti kelompok dengan sampel
terbanyak. Segmen yang didominasi zona transisi atau nilai negatif diberi label -1 dan tidak dipakai
pada pelatihan. Sampel EEG yang terklip dipakai apa adanya.

## Pengaturan Pelatihan

| Parameter | Nilai |
|---|---|
| Blok TCN | 1 blok, dilatasi 1, 2, 4, 8, 16 |
| Ukuran filter | 3 (tidak disebutkan eksplisit pada paper, ditetapkan pada penelitian ini) |
| Jumlah filter | 64 |
| Dropout | 0,4 |
| Optimizer | SGD tanpa momentum |
| Learning rate | 0,1 |
| Ukuran mini-batch | 64 |
| Fungsi loss | Cross entropy berbobot kelas |
| Regularisasi L2 | Nilai bawaan MATLAB (0,0001) |
| Patience | 50 epoch (5-fold dan kalibrasi) |

## Kebutuhan

- MATLAB beserta Signal Processing Toolbox, Deep Learning Toolbox, dan Statistics and Machine Learning
  Toolbox. Pelatihan model utama dilakukan di MATLAB R2026a dengan CPU.
- Rekaman mentah `data/dataset/case1.mat` sampai `case24.mat` dari dataset Liu et al. (2018).

## Cara Menjalankan

Jadikan `tcn/` sebagai folder kerja MATLAB.

```matlab
% 1. Membuat data latih (hasil di data/processed/)
buat_data_latih

% 2. Pelatihan dan pengujian 5-fold
for k = 1:5
    latih_ctxseg_walther_1lipatan(k)
end

% 3. Kalibrasi untuk mencari epoch terbaik
latih_kalibrasi_ctxseg_walther_wsec8

% 4. Melatih model final
latih_model_final_ctxseg_walther_wsec8

% Melihat hasil pengujian yang tersimpan (tanpa melatih)
gambar_confusion_matrix
evaluasi_jumlah_segmen_lipatan
```

Hasil 5-fold bukan syarat untuk langkah 3 dan 4. Model final hanya membutuhkan data latih dan hasil
kalibrasi. Model final tidak memiliki data uji sendiri, sehingga kinerjanya diperkirakan dari 5-fold.

Pelatihan yang terhenti dilanjutkan dengan memanggil perintah yang sama.

## Hasil Pelatihan

Seluruh hasil disimpan di `tcn/hasil/walther-replika_butter6_wsec8/`:

| Lokasi | Isi |
|---|---|
| `lipatan1.mat` sampai `lipatan5.mat` | Model dan hasil uji tiap lipatan |
| `kalibrasi/model.mat` | Hasil kalibrasi, termasuk epoch terbaik |
| `model_final/model_final.mat` | Model final |

Model final yang sama dipakai GUI sebagai `gui/model/model_final_ctxseg_walther_wsec8_iir.mat`.

**Perhatian:** folder tersebut sudah berisi hasil model utama. Menjalankan ulang langkah 2, 3, atau 4
dapat menimpa hasil itu. Cadangkan folder tersebut lebih dahulu. `buat_data_latih` tidak menimpa data
yang sudah ada; isi nama lain, misalnya `buat_data_latih('data_uji_coba.mat')`.

## Catatan Asal Kode

- Lima berkas data latih di folder ini adalah susunan ulang dari satu skrip yang dipakai saat membuat
  data latih model utama. **Kesamaan keluarannya dengan data model utama belum diverifikasi.**
- Data latih difilter dengan menganggap laju sampling 128 Hz tanpa resample, sedangkan laju rekaman
  yang dihitung dari data berkisar 123,1 sampai 125,5 Hz. Sinyal Muse 2 pada waktu nyata diturunkan
  lajunya ke 128 Hz.
- Algoritme pada `segmentasi_data_latih.m` berasal dari penelitian segmentasi adaptif pada kelompok
  riset yang sama (fungsi `ctxseg_engine`, digabungkan ke fungsi utama dengan parameter ditulis tetap).
- Folder `pelatihan/` di akar repositori memuat jalur data latih milik penelitian segmentasi adaptif
  dan bukan jalur yang dijalankan skrip di folder ini.

## Rujukan

- Liu, Q., Ma, L., Fan, S.Z., Abbod, M.F. dan Shieh, J.S., 2018. Sample entropy analysis for the
  estimating depth of anaesthesia through human EEG signal at different levels of unconsciousness
  during surgeries. *PeerJ*, 2018(5), e4817. https://doi.org/10.7717/peerj.4817
- Walther, D., Viehweg, J., Haueisen, J. dan Mäder, P., 2023. A systematic comparison of deep learning
  methods for EEG time series analysis. *Frontiers in Neuroinformatics*, 17, 1067095.
  https://doi.org/10.3389/fninf.2023.1067095
