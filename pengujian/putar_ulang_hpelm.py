"""PUTAR_ULANG_HPELM  Sliding window 30 detik/langkah 5 detik dengan HPELM (Ikbar).

Memutar ulang data uji Bab 6 dengan pra-pemrosesan, ekstraksi fitur, dan model
HPELM dari aplikasi Ikbar (C:\\ConsciousnesApp_Code\\ConsciousnesApp_Code):
kalibrasi Muse 2, downsampling 128 Hz, notch 60 Hz, FIR low-pass, koreksi DC,
normalisasi [-1, 1], fitur MAV, SD, PP_Gamma, lalu best_hpelm_model.hdf5.
Jalankan dengan Python virtual environment aplikasi Ikbar:
  C:\\ConsciousnesApp_Code\\.venv\\Scripts\\python.exe putar_ulang_hpelm.py
  C:\\ConsciousnesApp_Code\\.venv\\Scripts\\python.exe putar_ulang_hpelm.py transisi
"""
import csv
import os
import sys
import time

import hpelm
import numpy as np

APP = r'C:\ConsciousnesApp_Code\ConsciousnesApp_Code'
sys.path[:0] = [APP, os.path.join(APP, 'src')]
from src.core.preprocessor import CalibratedPreprocessor          # noqa: E402
from src.core.feature_extractor import CalibratedFeatureExtractor  # noqa: E402

JENDELA_S, LANGKAH_S, TIMER_S, FS = 30, 5, 0.2, 256
REKAMAN = r'C:\Skripsi\TCN\gui_percobaan\rekaman'
DATA = [  # sama dengan daftar_data_uji.m
    ('Subjek 1', 1, os.path.join(REKAMAN, 'sadar', 'data_muse_anas_sadar.csv'), 0),
    ('Subjek 2', 1, os.path.join(REKAMAN, 'sadar', 'data_muse_andan_sadar.csv'), 0),
    ('Subjek 3', 1, os.path.join(REKAMAN, 'sadar', 'data_muse_muhfi_sadar.csv'), 0),
    ('Subjek 4', 1, os.path.join(REKAMAN, 'sadar', 'data_muse_nida_sadar_sadar.csv'), 0),
    ('Subjek 5', 1, os.path.join(REKAMAN, 'sadar', 'data_muse_shandy_sadar.csv'), 0),
    ('Pasien RS', 0, os.path.join(REKAMAN, 'perekaman_2026-11-26_09-44-49', 'raw.csv'), 45 * 60),
]

pra = CalibratedPreprocessor()
fitur = CalibratedFeatureExtractor()
model = hpelm.ELM(3, 1)
model.load(os.path.join(APP, 'models', 'hpelm', 'best_hpelm_model.hdf5'))
nJendela = JENDELA_S * FS

FOLDER = os.path.dirname(os.path.abspath(__file__))
TRANSISI = len(sys.argv) > 1 and sys.argv[1] == 'transisi'
if TRANSISI:   # rangkaian sadar -> tidak sadar -> sadar dari uji_transisi.m
    DATA = [(f'Rangkaian {k}', None, os.path.join(FOLDER, 'data_transisi', f'transisi_{k}.csv'), 0)
            for k in range(1, 6)]

baris = []
for k, (nama, aktual, berkas, mulai) in enumerate(DATA, start=1):
    R = np.loadtxt(berkas, delimiter=',', skiprows=0 if TRANSISI else 1)
    t = R[:, 0] - R[0, 0]
    j = (t >= mulai) & (t < mulai + (900 if TRANSISI else 600))
    t, x = t[j] - t[j][0], R[j, 1]
    buf = np.zeros(0)
    tKlas, p, benar, n = -np.inf, 0, 0, 0
    for tick in np.arange(TIMER_S, t[-1] + TIMER_S, TIMER_S):
        q = np.searchsorted(t, tick, side='right')
        buf = np.concatenate([buf, x[p:q]])[-nJendela:]
        p = q
        if len(buf) < nJendela or tick - tKlas < LANGKAH_S - 1e-9:
            continue
        tKlas = tick
        t0 = time.perf_counter()
        bersih = pra.preprocess_window(buf.copy(), apply_calibration=True)
        t1 = time.perf_counter()
        mav, sd, ppg = fitur.extract_features(bersih)
        t2 = time.perf_counter()
        keluaran = float(model.predict(np.array([[mav, sd, ppg]], dtype=np.float32))[0][0])
        t3 = time.perf_counter()
        sadar = int(keluaran <= 0.5)          # 0 = Sadar, 1 = Tidak Sadar pada model Ikbar
        if TRANSISI:
            aktual = int(tick < 300 or tick >= 600)
        baris.append([round(tick, 1), sadar, 1 - keluaran, (t1 - t0) * 1000, (t2 - t1) * 1000,
                      (t3 - t2) * 1000, (t3 - t0) * 1000, JENDELA_S, 3, k, aktual])
        benar += sadar == aktual
        n += 1
    print(f'Sliding Window 30 s HPELM  {nama:10s} {n:5d} klasifikasi  benar {100 * benar / n:.1f}%')

with open(os.path.join(FOLDER, 'hasil_hpelm_transisi.csv' if TRANSISI else 'hasil_hpelm.csv'),
          'w', newline='') as f:
    w = csv.writer(f)
    w.writerow(['detik', 'sadar', 'skor', 'pra_ms', 'seg_ms', 'tcn_ms', 'e2e_ms', 'panjang_s',
                'metode', 'data', 'aktual'])
    w.writerows(baris)
