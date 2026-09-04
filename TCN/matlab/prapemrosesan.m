%% PRAPEMROSESAN - Pipeline pra-pemrosesan data latih BIS (Liu et al., 2018) di MATLAB
%
% Menghasilkan dataset window berlabel untuk pelatihan TCN, langsung dari berkas
% mentah data/raw/case*.mat.
%
% Urutan tahap (sesuai proposal skripsi):
%   tambal sampel terklip -> FIR band-stop 49-51 Hz -> resample ke 128 Hz
%   -> low-pass bersama 51,2 Hz -> koreksi DC offset -> segmentasi + label + normalisasi
%
% Porting dari prototipe Python (commit 81e14e4, notebooks/preprocessing.ipynb).
% Tahap PEMROSESAN SINYAL ditulis supaya hasilnya COCOK PERSIS dengan prototipe itu
% -- lihat catatan "kesetaraan numerik" di bawah. Kecocokan itu dipakai sebagai uji
% kebenaran porting, dan sudah diverifikasi: jumlah window, waktu, dan pct_clipped
% identik untuk keduapuluh empat subjek.
%
% Tahap PELABELAN sengaja BERBEDA sejak 2 September 2026: prototipe memakai ambang
% tunggal (BIS >= 65 = Sadar), berkas ini memakai skema tiga zona dengan zona transisi
% 65-85 dibuang (lihat blok konstanta). Jadi jumlah window keluaran kedua berkas TIDAK
% lagi sama, dan itu memang disengaja -- bukan tanda porting yang rusak.
%
% Keluaran: data/processed/windows.mat  (X, y, case_id, window_end_time_s, pct_clipped)
%
% Cara jalan:
%   - VS Code : buka berkas ini, tekan tombol Run (atau MATLAB: Run File)
%   - MATLAB  : prapemrosesan
%   Direktori kerja tidak berpengaruh -- path diturunkan dari lokasi berkas ini.
%
% ---------------------------------------------------------------------------------
% CATATAN KESETARAAN NUMERIK DENGAN scipy
%
% Tiga tempat MATLAB berbeda default dengan Python. Ketiganya ditangani eksplisit
% lewat fungsi lokal di bagian bawah berkas ini, supaya hasilnya bisa dibandingkan
% angka-per-angka dengan prototipe:
%
%   1. RESAMPLE. scipy.signal.resample berbasis FFT; resample() MATLAB berbasis
%      polyphase FIR dan butuh rasio p/q bilangan bulat. Untuk rasio di sini
%      (128 / ~124,8 Hz) rat() menghasilkan p/q ribuan (mis. 3877/3802) -- filter
%      polyphase sebesar itu tidak praktis. Dipakai resample_fft() yang meniru
%      algoritma scipy langsung: satu FFT, satu IFFT, panjang keluaran eksak.
%
%   2. PERSENTIL. prctile() MATLAB memakai konvensi posisi (i-0,5)/n, sedangkan
%      numpy.percentile default memakai i/(n-1). Untuk IQR pada window 3.840 sampel
%      selisihnya kecil tapi nyata. Dipakai persentil_numpy().
%
%   3. rfft/irfft. MATLAB tidak punya padanan langsung; disusun manual lewat
%      pencerminan konjugat di irfft_numpy().
%
% SATU SELISIH YANG TIDAK DIHILANGKAN (disengaja, sudah diukur):
%   filtfilt() MATLAB dan sosfiltfilt() scipy memakai panjang padding tepi yang
%   berbeda (scipy padlen=27 untuk filter ini). Koefisien SOS-nya sendiri IDENTIK.
%   Akibatnya hanya di tepi sinyal:
%     - bagian tengah sinyal cocok sampai 3,8e-10
%     - ~30 sampel di kedua ujung berbeda sampai 1,2e-01
%   Diukur pada case1 (613 window): 612 window cocok sampai 9,3e-10; hanya window
%   PERTAMA yang terpengaruh (selisih maks 0,0747, korelasi 0,9999945).
%   Dibiarkan apa adanya -- filtfilt() bawaan adalah perilaku MATLAB yang benar untuk
%   sistem final; menyamakan padding ke scipy justru berarti meniru detail implementasi
%   yang bukan bagian dari spesifikasi.
% ---------------------------------------------------------------------------------

clear; clc;
t_mulai_total = tic;

%% ============================ KONSTANTA ============================
% Setiap nilai di bawah diberi alasannya masing-masing pada komentar di sampingnya.
% Mengubah salah satunya berarti model harus dilatih ulang: data uji real-time wajib
% melewati parameter yang sama persis dengan data latih.

FS_TARGET       = 128;    % Hz, laju seragam keluaran (sesuai proposal)
BIS_INTERVAL    = 5;      % detik, interval pengambilan nilai BIS
% Pelabelan tiga zona. Window yang nilai BIS-nya jatuh di antara kedua ambang ini
% (65 <= BIS <= 85, "light anaesthesia") DIBUANG, bukan diberi label -- klasifikasinya
% biner, jadi zona yang secara klinis bukan sadar dan bukan pula tidak sadar justru
% mengaburkan batas kelas. Ambang bawah 65 mengikuti Johansen, Sebel dan Sigl (2000)
% sebagaimana diadopsi Liu et al. (2018); ambang atas 85 adalah keputusan metodologis
% penelitian ini, bukan angka dari literatur.
BIS_AMBANG_BAWAH = 65;    % BIS <  65          -> Tidak Sadar
BIS_AMBANG_ATAS  = 85;    % BIS >  85          -> Sadar
                          % 65 <= BIS <= 85    -> dibuang (zona transisi)

BANDSTOP_LO     = 49.0;   % Hz, tepi bawah stopband FIR
BANDSTOP_HI     = 51.0;   % Hz, tepi atas stopband FIR
BANDSTOP_TRANS  = 1.0;    % Hz, lebar transisi -> menentukan jumlah tap
LOWPASS_CUTOFF  = 51.2;   % Hz, = 0,8 x 64 Hz (0,8 x Nyquist target)

% TIDAK ADA AMBANG CLIPPING (keputusan 2 September 2026). Window yang mengandung
% sampel terklip TETAP DIPAKAI seluruhnya. Proporsi sampel terkliipnya tetap dihitung
% dan disimpan sebagai pct_clipped -- jadi kalau nanti perlu disaring atau dianalisis,
% datanya sudah tersedia tanpa menjalankan ulang pipeline.
WINDOW_S        = 30;     % detik
STEP_S          = 5;      % detik, disamakan dengan BIS_INTERVAL

WIN_N  = round(WINDOW_S * FS_TARGET);   % 3840 sampel
STEP_N = round(STEP_S   * FS_TARGET);   % 640 sampel

% ---- Figur diagnostik: menampilkan satu subjek di tiap tahap pemrosesan.
% Ubah FIGURE_CASE ke nama berkas subjek mana pun ('case1', 'case12', ...).
% Kosongkan ('') untuk mematikan figur sepenuhnya -- pipeline tetap jalan normal.
FIGURE_CASE      = 'case1';
FIGURE_ZOOM_S    = 8;      % panjang cuplikan domain waktu, detik

% Cara memilih cuplikan yang ditampilkan:
%   'bersih'   - cari bagian paling sedikit clipping. DEFAULT, karena di sinilah
%                efek penapisan bisa dinilai: sinyalnya EEG sungguhan.
%   'klipping' - cari bagian paling banyak clipping. Berguna khusus untuk melihat
%                kerja penambalan, TAPI panel penapisan jadi tidak informatif di
%                sana -- sinyalnya didominasi garis interpolasi, bukan EEG.
% Isi FIGURE_ZOOM_DARI dengan angka (detik) untuk menimpa kedua mode di atas.
FIGURE_ZOOM_MODE = 'bersih';
FIGURE_ZOOM_DARI = [];

% Path diturunkan dari lokasi BERKAS INI, bukan dari direktori kerja -- supaya skrip
% jalan sama saja dijalankan lewat "Run File" di VS Code, lewat MATLAB desktop, atau
% dari folder mana pun. Kalau memakai path relatif biasa ('../data/raw'), skrip gagal
% begitu direktori kerjanya bukan folder matlab/.
DIR_SKRIP  = fileparts(mfilename('fullpath'));
DIR_MENTAH = fullfile(DIR_SKRIP, '..', 'data', 'raw');
DIR_HASIL  = fullfile(DIR_SKRIP, '..', 'data', 'processed');

assert(isfolder(DIR_MENTAH), 'Folder data mentah tidak ditemukan: %s', DIR_MENTAH);
if ~isfolder(DIR_HASIL), mkdir(DIR_HASIL); end

fprintf('FS_TARGET=%d Hz | window %d sampel (%ds) | stride %d sampel (%ds)\n', ...
    FS_TARGET, WIN_N, WINDOW_S, STEP_N, STEP_S);
fprintf('FIR band-stop %.1f-%.1f Hz (transisi %.1f Hz) | low-pass %.1f Hz\n', ...
    BANDSTOP_LO, BANDSTOP_HI, BANDSTOP_TRANS, LOWPASS_CUTOFF);
fprintf('Label: BIS<%d Tidak Sadar | BIS>%d Sadar | %d-%d dibuang (zona transisi)\n', ...
    BIS_AMBANG_BAWAH, BIS_AMBANG_ATAS, BIS_AMBANG_BAWAH, BIS_AMBANG_ATAS);
fprintf('Clipping: tidak menggugurkan window, hanya dicatat sebagai pct_clipped\n\n');

%% ============================ URUTAN SUBJEK ============================
% Diurutkan numerik (case1, case2, ..., case24), bukan leksikografis -- supaya
% urutan window di keluaran sama persis dengan prototipe Python.

berkas = dir(fullfile(DIR_MENTAH, '*.mat'));
nomor  = zeros(numel(berkas), 1);
for i = 1:numel(berkas)
    d = regexp(berkas(i).name, '\d+', 'match');
    nomor(i) = str2double(d{1});
end
[~, urut] = sort(nomor);
berkas = berkas(urut);
n_subjek = numel(berkas);
fprintf('Ditemukan %d berkas subjek.\n\n', n_subjek);

%% ============================ PIPELINE PER SUBJEK ============================

X_sel      = cell(n_subjek, 1);   % window ternormalisasi per subjek
y_sel      = cell(n_subjek, 1);
tend_sel   = cell(n_subjek, 1);
pclip_sel  = cell(n_subjek, 1);
case_sel   = cell(n_subjek, 1);

% Implied_Fs_Hz sengaja ikut disimpan meski tidak dipakai tahap berikutnya: itu
% satu-satunya besaran per subjek di tabel ini yang TIDAK bisa diturunkan dari kolom
% lain. Tanpa kolom ini, mengetahui laju sampling sesungguhnya tiap subjek menuntut
% membuka ulang seluruh berkas mentah.
ringkas = table('Size', [n_subjek 9], ...
    'VariableTypes', {'string','double','double','double','double','double','double','double','double'}, ...
    'VariableNames', {'Case','Implied_Fs_Hz','N_Window','N_Excluded_Sentinel','N_Excluded_Transisi', ...
                      'N_Sadar','N_TidakSadar','Pct_Sadar','Pct_Window_Terklip'});

fprintf('%-8s %11s %9s %8s %8s %8s %9s %8s\n', ...
    'case', 'implied_fs', 'n_window', 'ex_sent', 'ex_tran', 'n_sadar', 'pct_klip', 'waktu');
fprintf('%s\n', repmat('-', 1, 78));

fig = struct('aktif', false);   % diisi hanya untuk subjek FIGURE_CASE

for i = 1:n_subjek
    t_subjek = tic;
    nama_case = erase(berkas(i).name, '.mat');

    % ---- Muat. Berkas MAT v7.3 berisi EEG (1xN) dan bis (1xM) bertipe double.
    S   = load(fullfile(DIR_MENTAH, berkas(i).name));
    eeg = double(S.EEG(:)).';
    bis = double(S.bis(:)).';

    n_eeg = numel(eeg);
    n_bis = numel(bis);

    % ---- Laju tersirat per subjek. JANGAN pakai 128 Hz sebagai laju sinyal mentah:
    % laju sesungguhnya 123,055-125,549 Hz, dan menebaknya menimbulkan penyimpangan
    % 2,53% dari durasi (sampai 8,78 menit di case12). Lihat eda.md Bagian 1.1.
    implied_fs = n_eeg / (n_bis * BIS_INTERVAL);

    % ---- Sidik jari clipping ADC, dihitung pada sinyal MENTAH sebelum filtering.
    % Filtering zero-phase menghaluskan nilai berulang persis di titik ekstrem
    % sehingga sidik jarinya hilang kalau dihitung belakangan. Metode: eda.md Bagian 3.1.
    terklip = (eeg == min(eeg)) | (eeg == max(eeg));

    % ---- Titik tangkap figur. Salinan disimpan HANYA untuk subjek terpilih, dan
    % hanya dibaca setelah loop selesai -- tidak mengubah jalannya pipeline.
    rekam_figur = ~isempty(FIGURE_CASE) && strcmp(nama_case, FIGURE_CASE);
    if rekam_figur
        fig.aktif    = true;
        fig.nama     = nama_case;
        fig.fs_asli  = implied_fs;
        fig.bis      = bis;
        fig.mentah   = eeg;
        fig.terklip  = terklip;
    end

    % ---- Tambal sampel terklip (interpolasi linear dari titik sah terdekat).
    eeg = tambal_terklip(eeg, terklip);
    if rekam_figur, fig.tertambal = eeg; end

    % ---- FIR band-stop 49-51 Hz, zero-phase.
    eeg = bandstop_fir(eeg, implied_fs, BANDSTOP_LO, BANDSTOP_HI, BANDSTOP_TRANS);
    if rekam_figur, fig.bandstop = eeg; end

    % ---- Resample ke laju target. n_target dihitung dari DURASI terukur, bukan dari
    % rasio sampel -- inilah yang menjamin ujung tiap window berhimpit persis dengan
    % satu titik BIS (5 detik x 128 Hz = 640 sampel bulat).
    n_target = round(n_eeg / implied_fs * FS_TARGET);
    assert(n_target == n_bis * BIS_INTERVAL * FS_TARGET, ...
        '%s: n_target %d != n_bis*5*128 %d', nama_case, n_target, n_bis*BIS_INTERVAL*FS_TARGET);
    eeg = resample_fft(eeg, n_target);
    if rekam_figur, fig.resample = eeg; end

    % ---- Low-pass bersama 51,2 Hz di kisi 128 Hz. Tahap inilah yang menyamakan bentuk
    % spektral jalur data latih dan jalur data uji (Muse 2). Perlu karena cutoff
    % anti-aliasing decimate() ternormalisasi terhadap laju SUMBER, dan kedua jalur
    % bersumber dari laju berbeda (~124,8 Hz vs 256 Hz); tanpa tahap bersama ini
    % pita 52-64 Hz kedua jalur berbeda jauh.
    eeg = lowpass_bersama(eeg, FS_TARGET, LOWPASS_CUTOFF);
    if rekam_figur, fig.lowpass = eeg; end

    % ---- Mask clipping dipetakan ke kisi baru dengan tetangga-terdekat (biner,
    % jadi bukan interpolasi linear).
    terklip_rs = petakan_mask(terklip, implied_fs, FS_TARGET, n_target);

    % ---- Koreksi DC offset (zero-centering) pada sinyal penuh, sebelum segmentasi.
    eeg = eeg - mean(eeg);
    if rekam_figur, fig.dc = eeg; fig.terklip_rs = terklip_rs; end

    % ---- Segmentasi + pelabelan + normalisasi robust per window.
    [Xi, yi, tendi, pclipi, n_ex_sent, n_ex_tran] = segmentasi_label( ...
        eeg, bis, terklip_rs, WIN_N, STEP_N, FS_TARGET, BIS_INTERVAL, ...
        BIS_AMBANG_BAWAH, BIS_AMBANG_ATAS);

    if rekam_figur
        fig.X = Xi;  fig.y = yi;  fig.tend = tendi;  fig.pclip = pclipi;
    end

    X_sel{i}     = Xi;
    y_sel{i}     = yi;
    tend_sel{i}  = tendi;
    pclip_sel{i} = pclipi;
    case_sel{i}  = repmat(string(nama_case), numel(yi), 1);

    n_win   = numel(yi);
    n_sadar = sum(yi == 1);
    pct_win_klip = 100 * mean(pclipi > 0);   % porsi window yang memuat sampel terklip
    % Urutan nilai di sini HARUS sama persis dengan urutan VariableNames di atas --
    % pencocokannya berdasar posisi, bukan nama, jadi nilai yang tertukar tidak
    % memicu error apa pun, hanya menghasilkan CSV yang salah kolom.
    ringkas(i, :) = {string(nama_case), implied_fs, n_win, n_ex_sent, n_ex_tran, ...
                     n_sadar, n_win - n_sadar, 100 * n_sadar / max(n_win, 1), pct_win_klip};

    fprintf('%-8s %11.4f %9d %8d %8d %8d %8.1f%% %7.1fs\n', ...
        nama_case, implied_fs, n_win, n_ex_sent, n_ex_tran, n_sadar, pct_win_klip, toc(t_subjek));
end

%% ============================ GABUNG DAN SIMPAN ============================

X                 = vertcat(X_sel{:});
y                 = vertcat(y_sel{:});
case_id           = vertcat(case_sel{:});
window_end_time_s = vertcat(tend_sel{:});
pct_clipped       = vertcat(pclip_sel{:});
clear X_sel y_sel case_sel tend_sel pclip_sel

n_total    = size(X, 1);
n_kandidat = n_total + sum(ringkas.N_Excluded_Sentinel) + sum(ringkas.N_Excluded_Transisi);

fprintf('\n%s\n', repmat('=', 1, 78));
fprintf('Total window LOLOS : %d dari %d kandidat\n', n_total, n_kandidat);
fprintf('  - %d di-exclude: label jatuh di titik sentinel BIS (nilai -1, kode error alat)\n', ...
    sum(ringkas.N_Excluded_Sentinel));
fprintf('  - %d di-exclude: label di zona transisi %d-%d (light anaesthesia)\n', ...
    sum(ringkas.N_Excluded_Transisi), BIS_AMBANG_BAWAH, BIS_AMBANG_ATAS);
fprintf('  - clipping TIDAK menggugurkan window: seluruhnya dipertahankan\n');
fprintf('Window ber-clipping: %d (%.1f%%), pct_clipped rata-rata %.2f%%, maks %.1f%%\n', ...
    sum(pct_clipped > 0), 100*mean(pct_clipped > 0), mean(pct_clipped), max(pct_clipped));
fprintf('Bentuk X           : %d x %d (%s)\n', size(X,1), size(X,2), class(X));
fprintf('Rasio kelas pooled : Sadar %.2f%% / Tidak Sadar %.2f%%\n', ...
    100*mean(y==1), 100*mean(y==0));
fprintf('Baseline mayoritas : %.2f%%  (akurasi model yang selalu menjawab kelas mayoritas)\n', ...
    100*max(mean(y==1), mean(y==0)));
fprintf('%s\n\n', repmat('=', 1, 78));

berkas_keluaran = fullfile(DIR_HASIL, 'windows.mat');
save(berkas_keluaran, 'X', 'y', 'case_id', 'window_end_time_s', 'pct_clipped', '-v7.3');
writetable(ringkas, fullfile(DIR_HASIL, 'manifest_matlab.csv'));

info = dir(berkas_keluaran);
fprintf('Disimpan: %s (%.1f MB)\n', berkas_keluaran, info.bytes/1e6);
fprintf('Disimpan: %s\n', fullfile(DIR_HASIL, 'manifest_matlab.csv'));
fprintf('\nTotal waktu: %.1f detik\n', toc(t_mulai_total));

%% ============================ FIGUR DIAGNOSTIK ============================

if ~isempty(FIGURE_CASE)
    if fig.aktif
        tampilkan_figur(fig, FS_TARGET, BANDSTOP_LO, BANDSTOP_HI, LOWPASS_CUTOFF, ...
            BIS_AMBANG_BAWAH, BIS_AMBANG_ATAS, BIS_INTERVAL, FIGURE_ZOOM_S, ...
            FIGURE_ZOOM_MODE, FIGURE_ZOOM_DARI);
    else
        warning('FIGURE_CASE "%s" tidak ada di %s -- figur dilewati.', FIGURE_CASE, DIR_MENTAH);
    end
end

%% ============================ FUNGSI LOKAL ============================

function x = tambal_terklip(x, terklip)
% Ganti sampel yang menempel di batas ADC dengan interpolasi linear dari titik sah
% terdekat. Dilakukan pada sinyal PENUH sebelum filtering, supaya nilai salah tidak
% menyebar ke tetangganya lewat filter zero-phase.
    if ~any(terklip), return; end
    idx = 1:numel(x);
    sah = ~terklip;
    x(terklip) = interp1(idx(sah), x(sah), idx(terklip), 'linear', 'extrap');
end


function y = bandstop_fir(x, fs, lo, hi, transisi_hz)
% FIR band-stop, zero-phase.
%
% Jumlah tap DIHITUNG dari lebar transisi dalam Hz (aturan jendela Hamming:
% n ~ 3,3*fs/df), bukan angka tetap. Alasannya: FIR dirancang di frekuensi
% ternormalisasi, jadi jumlah tap tetap akan memberi respons berbeda di jalur latih
% (fs~124,8 Hz) dan jalur uji Muse 2 (fs=256 Hz). Dengan tap ikut skala fs, respons
% dalam satuan Hz identik di kedua jalur (selisih <0,1 dB).
%
% filtfilt (zero-phase) WAJIB: FIR satu arah menggeser sinyal (n_tap-1)/2 sampel --
% pada 413 tap @124,8 Hz itu 1,65 detik -- dan pergeseran sebesar itu merusak
% keselarasan window terhadap titik BIS.
    n_tap = ceil(3.3 * fs / transisi_hz);
    if mod(n_tap, 2) == 0
        n_tap = n_tap + 1;   % ganjil -> FIR tipe I (simetris), nol di tengah stopband terjamin
    end
    % fir1: argumen pertama ORDE = n_tap-1, frekuensi ternormalisasi thd Nyquist (bukan Hz)
    b = fir1(n_tap - 1, [lo hi] / (fs/2), 'stop');

    n_min = 3 * (n_tap - 1);   % syarat panjang filtfilt
    assert(numel(x) > n_min, ...
        'Sinyal terlalu pendek untuk filtfilt: %d sampel, minimal %d (%.1f detik @%.1f Hz)', ...
        numel(x), n_min, n_min/fs, fs);

    y = filtfilt(b, 1, x);
end


function y = lowpass_bersama(x, fs, cutoff)
% Low-pass Chebyshev I orde-8, ripple 0,05 dB, zero-phase. Desain yang sama dipakai
% decimate() sebagai anti-aliasing default.
%
% Dijalankan SETELAH standardisasi laju, sebagai tahap bersama kedua jalur. Ini yang
% menyamakan bentuk spektral data latih dan data uji: cutoff decimate ternormalisasi
% terhadap laju SUMBER, dan kedua jalur bersumber dari laju berbeda (256 vs ~124,8 Hz).
% Tanpa tahap ini, jalur latih tidak terfilter sama sekali di 52-64 Hz sementara jalur
% uji sudah dipangkas -20,1 dB pada 56 Hz.
    [z, p, k] = cheby1(8, 0.05, cutoff / (fs/2));
    [sos, g]  = zp2sos(z, p, k);
    y = filtfilt(sos, g, x);
end


function m_rs = petakan_mask(m, fs_asal, fs_target, n_target)
% Petakan mask biner ke kisi laju baru dengan TETANGGA TERDEKAT (bukan interpolasi
% linear) -- tiap sampel baru mewarisi status sampel asal yang waktunya terdekat.
    t = (0:n_target-1) / fs_target;
    idx = round(t * fs_asal) + 1;                  % +1: MATLAB berbasis 1
    idx = min(max(idx, 1), numel(m));
    m_rs = m(idx);
end


function [X, y, t_end, pct_clip, n_ex_sent, n_ex_tran] = segmentasi_label( ...
        eeg, bis, terklip, win_n, step_n, fs, bis_interval, ambang_bawah, ambang_atas)
% Potong sinyal jadi window, beri label dari titik BIS terdekat ke UJUNG window,
% saring, lalu normalisasi robust per window.
%
% Label diambil dari ujung window (bukan tengah/awal) karena window mewakili
% "30 detik terakhir sampai saat ini" -- konsisten dengan skenario real-time.
%
% Ada DUA saringan, keduanya berdasar nilai BIS (label), diterapkan berurutan:
%   1. Sentinel BIS (nilai < 0) = kode error alat. Window yang labelnya jatuh di titik
%      sentinel DIBUANG, tanpa pemulihan (keputusan dosen pembimbing, 29 Agustus 2026).
%   2. Zona transisi (ambang_bawah <= BIS <= ambang_atas) DIBUANG. Kelasnya biner, jadi
%      window yang secara klinis bukan sadar dan bukan pula tidak sadar dihilangkan
%      supaya batas antar kelas tegas.
%
% Clipping TIDAK menggugurkan window (keputusan 2 September 2026) -- seluruh window
% dipertahankan berapa pun proporsi sampel terkliipnya. Proporsi itu tetap dihitung
% dan dikembalikan lewat pct_clip sebagai metadata per window.
%
% Urutan saringan penting untuk pelaporan: tiap window hanya dihitung pada saringan
% pertama yang menjatuhkannya, sehingga penghitungnya tidak tumpang-tindih dan
% n_lolos + n_ex_sent + n_ex_tran = jumlah kandidat.

    n = numel(eeg);
    n_kandidat = floor((n - win_n) / step_n) + 1;

    % Prealokasi seukuran kandidat, dipotong di akhir sesuai yang benar-benar lolos.
    X        = zeros(n_kandidat, win_n, 'single');
    y        = zeros(n_kandidat, 1, 'int8');
    t_end    = zeros(n_kandidat, 1);
    pct_clip = zeros(n_kandidat, 1);

    k = 0;
    n_ex_sent = 0;
    n_ex_tran = 0;

    for w = 1:n_kandidat
        i0 = (w-1) * step_n + 1;
        i1 = i0 + win_n - 1;

        waktu_akhir = i1 / fs;                        % detik sejak awal rekaman
        idx_bis = round(waktu_akhir / bis_interval);  % 1-based: tidak perlu -1 seperti Python
        idx_bis = min(max(idx_bis, 1), numel(bis));
        nilai_bis = bis(idx_bis);

        if nilai_bis < 0                              % sentinel -> buang
            n_ex_sent = n_ex_sent + 1;
            continue
        end

        if nilai_bis >= ambang_bawah && nilai_bis <= ambang_atas   % zona transisi -> buang
            n_ex_tran = n_ex_tran + 1;
            continue
        end

        % Dicatat sebagai metadata window, TIDAK dipakai untuk menggugurkan.
        p_clip = 100 * mean(terklip(i0:i1));

        seg = eeg(i0:i1);

        % Normalisasi robust: (x - median) / IQR. Tahan terhadap outlier/artefak,
        % dan dihitung per window (bukan global) sesuai urutan pipeline di proposal.
        med = median(seg);
        iqr_seg = iqr_numpy(seg);
        if iqr_seg > 0
            seg = (seg - med) / iqr_seg;
        else
            seg = seg - med;                          % window datar: hindari bagi nol
        end

        k = k + 1;
        X(k, :)     = single(seg);
        % Setelah saringan zona transisi, nilai_bis pasti < ambang_bawah atau
        % > ambang_atas -- jadi satu perbandingan sudah cukup memisahkan keduanya.
        y(k)        = int8(nilai_bis > ambang_atas);  % 1 = Sadar, 0 = Tidak Sadar
        t_end(k)    = waktu_akhir;
        pct_clip(k) = p_clip;
    end

    X        = X(1:k, :);
    y        = y(1:k);
    t_end    = t_end(1:k);
    pct_clip = pct_clip(1:k);
end


function d = iqr_numpy(x)
% IQR = persentil ke-75 dikurangi ke-25, memakai konvensi numpy.percentile
% dengan method='linear' (default numpy).
%
% TIDAK memakai prctile()/iqr() MATLAB: konvensi posisinya berbeda -- MATLAB memakai
% (i-0,5)/n sedangkan numpy memakai i/(n-1). Untuk IQR pada window 3.840 sampel
% selisihnya kecil tapi nyata, dan menghalangi perbandingan angka-per-angka
% terhadap prototipe Python.
%
% Menyortir SEKALI untuk kedua persentil: fungsi ini dipanggil 28.711 kali pada
% larik 3.840 elemen, jadi sortir ganda terasa nyata di waktu total.
    xs = sort(x(:));
    d  = persentil_dari_terurut(xs, 75) - persentil_dari_terurut(xs, 25);
end


function v = persentil_dari_terurut(xs, p)
% Interpolasi linear pada larik yang SUDAH terurut, konvensi numpy: posisi = p/100*(n-1).
    n = numel(xs);
    if n == 1, v = xs(1); return; end
    pos  = (p/100) * (n - 1);       % posisi 0-based
    lo   = floor(pos);
    frac = pos - lo;
    if lo >= n - 1
        v = xs(n);
    else
        v = xs(lo+1) + frac * (xs(lo+2) - xs(lo+1));   % +1: MATLAB berbasis 1
    end
end


function y = resample_fft(x, num)
% Padanan scipy.signal.resample(x, num) -- resampling berbasis FFT.
%
% Kenapa bukan resample() bawaan MATLAB: fungsi itu berbasis polyphase FIR dan butuh
% rasio p/q bilangan bulat. Untuk rasio di sini (128 / ~124,8 Hz), rat() menghasilkan
% p/q di kisaran ribuan (mis. 3877/3802) -- filter polyphase sebesar itu tidak praktis.
% Metode FFT memberi panjang keluaran eksak by construction, cukup satu FFT + satu IFFT,
% dan cocok persis dengan prototipe Python sehingga bisa diverifikasi angka-per-angka.
%
% Algoritma mengikuti scipy (jalur masukan real):
%   s_fac = n_x/num ; m = min(num, n_x) ; m2 = floor(m/2)+1
%   X = rfft(x)(1:m2) ; kalau m genap dan num~=n_x, bin m/2 dikali 2 (turun) / 0,5 (naik)
%   y = irfft(X / s_fac, num)
    x = x(:).';
    n_x = numel(x);
    if num == n_x, y = x; return; end

    s_fac = n_x / num;
    m  = min(num, n_x);
    m2 = floor(m/2) + 1;

    Xf = fft(x);
    Xf = Xf(1:floor(n_x/2)+1);        % sisi positif (padanan rfft)
    Xf = Xf(1:m2);

    if mod(m, 2) == 0                 % bin tak berpasangan di m/2
        if num < n_x
            Xf(m/2 + 1) = Xf(m/2 + 1) * 2;
        else
            Xf(m/2 + 1) = Xf(m/2 + 1) * 0.5;
        end
    end

    y = irfft_numpy(Xf / s_fac, num);
end


function y = irfft_numpy(Xpos, n)
% Padanan numpy.fft.irfft(Xpos, n). MATLAB tidak punya irfft, jadi spektrum dua sisi
% disusun manual lewat pencerminan konjugat. Xpos di-zero-pad/potong ke floor(n/2)+1
% lebih dulu, sesuai perilaku numpy.
    separuh = floor(n/2) + 1;
    Xp = zeros(1, separuh);
    k  = min(numel(Xpos), separuh);
    Xp(1:k) = Xpos(1:k);

    Y = zeros(1, n);
    Y(1:separuh) = Xp;
    if mod(n, 2) == 0
        Y(separuh+1:n) = conj(Xp(separuh-1:-1:2));
    else
        Y(separuh+1:n) = conj(Xp(separuh:-1:2));
    end

    y = real(ifft(Y));
end


function tampilkan_figur(F, fs_target, bs_lo, bs_hi, lp_cut, ...
                          amb_bawah, amb_atas, bis_interval, zoom_s, zoom_mode, zoom_dari)
% Menampilkan satu subjek di tiap tahap pipeline: tiga figur, semuanya digambar dari
% data yang DITANGKAP saat pipeline berjalan (bukan dihitung ulang), jadi yang terlihat
% benar-benar sinyal yang masuk ke dataset.
%
% Catatan sumbu waktu -- ini yang paling gampang salah: tahap 1-3 masih di laju ASLI
% subjek (implied_fs, ~123-125,5 Hz), tahap 4-6 sudah di 128 Hz. Keduanya digambar
% terhadap waktu ABSOLUT dalam detik supaya sejajar. Memakai 128 Hz untuk tahap 1-3
% akan menggeser sumbunya 2,53%.

    fs0 = F.fs_asli;
    n0  = numel(F.mentah);
    n1  = numel(F.dc);

    % ---- Tentukan cuplikan yang ditampilkan.
    if ~isempty(zoom_dari)
        t_awal = zoom_dari;
        pilih  = 'ditentukan manual';
    else
        lebar = max(1, round(zoom_s * fs0));
        kerapatan = movsum(double(F.terklip), lebar) / lebar;

        % Hindari 60 detik di kedua ujung rekaman: di sana ada transien tepi filtfilt,
        % jadi cuplikan dari situ tidak mewakili sinyal pada umumnya.
        tepi = min(round(60 * fs0), floor((numel(kerapatan) - 1) / 2));
        sah  = false(size(kerapatan));
        sah(tepi+1 : end-tepi) = true;
        kerapatan(~sah) = NaN;

        if strcmpi(zoom_mode, 'klipping')
            [nilai, ipusat] = max(kerapatan);
            pilih = sprintf('otomatis "klipping": area terpadat, %.1f%% terklip', 100*nilai);
        else
            [nilai, ipusat] = min(kerapatan);
            pilih = sprintf('otomatis "bersih": area terbersih, %.1f%% terklip', 100*nilai);
        end
        t_awal = max(0, (ipusat - lebar/2) / fs0);
    end
    t_awal  = min(t_awal, max(0, n0/fs0 - zoom_s));
    t_akhir = t_awal + zoom_s;

    ptg = @(fs, n) max(1, round(t_awal*fs) + 1) : min(n, round(t_akhir*fs));
    j0  = ptg(fs0, n0);          % indeks di kisi laju asli
    j1  = ptg(fs_target, n1);    % indeks di kisi 128 Hz
    w0  = (j0 - 1) / fs0;
    w1  = (j1 - 1) / fs_target;

    fprintf('\nFigur untuk %s | cuplikan %.1f-%.1f detik (%s)\n', ...
        F.nama, t_awal, t_akhir, pilih);
    fprintf('  laju asli %.4f Hz -> %d Hz | %d sampel terklip di cuplikan\n', ...
        fs0, fs_target, sum(F.terklip(j0)));

    %% ---------------- FIGUR 1: domain waktu, tahap demi tahap ----------------
    % Enam panel, satu per tahap pipeline -- murni perbandingan bentuk sinyal antar
    % tahap. Efek penapisan sengaja TIDAK ditunjukkan di sini: pada skala-y sinyal
    % penuh yang dibuang penapis terlalu kecil untuk terlihat, dan bukti kerjanya
    % sudah disajikan di Figur 2 (spektrum) tempat perbedaannya memang terbaca.
    figure('Name', sprintf('%s - tahap pemrosesan (domain waktu)', F.nama), ...
           'Color', 'w', 'Position', [60 40 1000 900]);
    tl = tiledlayout(6, 1, 'TileSpacing', 'compact', 'Padding', 'compact');

    biru = [0.10 0.35 0.65];

    tahap = { ...
        w0, F.mentah(j0),    sprintf('1. Sinyal mentah  (%.2f Hz)', fs0),                    1 ; ...
        w0, F.tertambal(j0), '2. Setelah tambal sampel terklip (interpolasi linear)',        0 ; ...
        w0, F.bandstop(j0),  sprintf('3. Setelah FIR band-stop %.0f-%.0f Hz (zero-phase)', bs_lo, bs_hi), 0 ; ...
        w1, F.resample(j1),  sprintf('4. Setelah resample ke %d Hz', fs_target),             0 ; ...
        w1, F.lowpass(j1),   sprintf('5. Setelah low-pass bersama %.1f Hz', lp_cut),         0 ; ...
        w1, F.dc(j1),        '6. Setelah koreksi DC offset (siap disegmentasi)',             0 };

    for k = 1:size(tahap, 1)
        nexttile; hold on
        plot(tahap{k,1}, tahap{k,2}, 'LineWidth', 0.7, 'Color', biru);
        if tahap{k,4}   % panel 1: tandai sampel yang menempel di batas ADC
            mk = F.terklip(j0);
            if any(mk)
                plot(w0(mk), F.mentah(j0(mk)), '.', 'MarkerSize', 9, ...
                     'Color', [0.85 0.15 0.15]);
                legend({'sinyal', 'sampel terklip'}, 'Location', 'best', 'Box', 'off');
            end
        end
        title(tahap{k,3}, 'FontWeight', 'normal');
        xlim([t_awal t_akhir]); grid on; box off
        if k < size(tahap, 1), set(gca, 'XTickLabel', []); end
    end
    xlabel(tl, 'Waktu (detik)');
    ylabel(tl, 'Amplitudo (satuan ADC mentah)');
    sgtitle(sprintf('%s - sinyal di tiap tahap pra-pemrosesan   (%s)', F.nama, pilih), ...
            'FontWeight', 'bold');

    %% ---------------- FIGUR 2: spektrum tiap tahap ----------------
    % Di domain waktu efek penapis hampir tak terlihat; di sinilah bedanya muncul.
    %
    % Kurva "setelah resample" sengaja dipertahankan meski berimpit dengan "setelah
    % band-stop": keberimpitan itulah hasilnya, yaitu bukti bahwa perubahan laju
    % ~125 -> 128 Hz tidak mengubah isi spektral sinyal. Kurva itu juga satu-satunya
    % yang memuat pita di atas Nyquist asli subjek -- pita yang baru ada setelah
    % resample -- sehingga sekaligus menunjukkan tidak ada aliasing yang tersuntik
    % ke sana (PSD-nya ~88 dB di bawah pita sinyal).
    figure('Name', sprintf('%s - spektrum tiap tahap', F.nama), ...
           'Color', 'w', 'Position', [120 60 1100 620]);

    [P1, f1] = pwelch(F.mentah,   hann(4096), 2048, 8192, fs0);
    [P3, f3] = pwelch(F.bandstop, hann(4096), 2048, 8192, fs0);
    [P4, f4] = pwelch(F.resample, hann(4096), 2048, 8192, fs_target);
    [P5, f5] = pwelch(F.lowpass,  hann(4096), 2048, 8192, fs_target);
    dB = @(P) 10*log10(max(P, realmin));

    for panel = 1:2
        subplot(1, 2, panel); hold on
        plot(f1, dB(P1), 'LineWidth', 1.0, 'Color', [0.60 0.60 0.60]);
        % Band-stop tebal solid, resample tipis putus-putus DI ATASNYA. Keduanya
        % berimpit (selisih median <0,2 dB, RMS <0,6 dB), jadi kalau digambar sama
        % tebal dan sama-sama solid yang satu menutupi yang lain sepenuhnya dan
        % pembaca mengira ada tahap yang hilang. Dengan garis putus, oranye di
        % bawahnya tetap terlihat di sela-sela dan keberimpitannya justru terbaca.
        plot(f3, dB(P3), 'LineWidth', 2.2, 'Color', [0.90 0.55 0.10]);
        plot(f4, dB(P4), 'LineWidth', 1.0, 'Color', [0.15 0.50 0.25], 'LineStyle', '--');
        plot(f5, dB(P5), 'LineWidth', 1.2, 'Color', [0.10 0.35 0.65]);
        xline(bs_lo,  ':',  'Color', [0.5 0.5 0.5]);
        xline(bs_hi,  ':',  'Color', [0.5 0.5 0.5]);
        xline(lp_cut, '--', sprintf('%.1f Hz', lp_cut), 'Color', [0.75 0.10 0.10], ...
              'LabelVerticalAlignment', 'bottom');
        xline(fs0/2,  '-.', sprintf('Nyquist asli %.1f Hz', fs0/2), ...
              'Color', [0.35 0.35 0.35], 'LabelVerticalAlignment', 'top');
        grid on; box off
        xlabel('Frekuensi (Hz)'); ylabel('PSD (dB/Hz)');
        if panel == 1
            xlim([0 fs_target/2]);
            title('Seluruh pita', 'FontWeight', 'normal');
            legend({'1. mentah', '3. setelah band-stop', ...
                    '4. setelah resample (berimpit dengan 3)', ...
                    '5. setelah low-pass'}, 'Location', 'southwest', 'Box', 'off');
        else
            xlim([40 fs_target/2]);
            title('Perbesaran 40 Hz - Nyquist: takik 50 Hz dan lereng low-pass', ...
                  'FontWeight', 'normal');
            % Pita di kanan garis ini hanya dimiliki kurva resample: sebelum resample
            % sinyal tidak punya frekuensi setinggi itu.
            xregion(fs0/2, fs_target/2, 'FaceColor', [0.20 0.60 0.30], ...
                    'FaceAlpha', 0.07, 'EdgeColor', 'none');
        end
    end
    sgtitle(sprintf('%s - spektrum di tiap tahap penapisan', F.nama), 'FontWeight', 'bold');

    %% ---------------- FIGUR 3: pelabelan dan window keluaran ----------------
    figure('Name', sprintf('%s - pelabelan dan window', F.nama), ...
           'Color', 'w', 'Position', [180 50 1000 880]);

    % --- Atas: jejak BIS penuh berikut ketiga zona.
    subplot(3, 1, 1); hold on
    t_bis = (1:numel(F.bis)) * bis_interval / 60;      % menit
    xl = [0 max(t_bis)];
    patch([xl fliplr(xl)], [amb_bawah amb_bawah amb_atas amb_atas], ...
          [0.95 0.85 0.55], 'FaceAlpha', 0.45, 'EdgeColor', 'none');
    sah = F.bis >= 0;
    plot(t_bis(sah), F.bis(sah), 'LineWidth', 1.0, 'Color', [0.15 0.15 0.15]);
    if any(~sah)
        plot(t_bis(~sah), zeros(1, sum(~sah)), 'v', 'MarkerSize', 5, ...
             'MarkerFaceColor', [0.85 0.15 0.15], 'MarkerEdgeColor', 'none');
    end
    yline(amb_bawah, '--', sprintf('%d', amb_bawah), 'Color', [0.75 0.10 0.10]);
    yline(amb_atas,  '--', sprintf('%d', amb_atas),  'Color', [0.10 0.45 0.20]);
    xlim(xl); ylim([-5 100]); grid on; box off
    xlabel('Waktu (menit)'); ylabel('Nilai BIS');
    title(sprintf(['Jejak BIS:  <%d Tidak Sadar  |  %d-%d zona transisi (dibuang)  |  >%d Sadar' ...
                   '     ->  %d window lolos, %d Sadar'], ...
                  amb_bawah, amb_bawah, amb_atas, amb_atas, numel(F.y), sum(F.y == 1)), ...
          'FontWeight', 'normal');
    if any(~sah)
        legend({'zona transisi', 'BIS', 'sentinel (-1, dibuang)'}, ...
               'Location', 'best', 'Box', 'off');
    end

    % --- Dua panel bawah: contoh window SETELAH normalisasi robust, satu per kelas --
    % inilah bentuk yang dilihat TCN. Dipisah per panel (bukan ditumpuk pada satu sumbu)
    % supaya bentuk gelombang masing-masing kelas terbaca utuh tanpa saling menutupi.
    t_win = (0:size(F.X, 2)-1) / fs_target;
    contoh = { ...
        find(F.y == 0, 1), 'Tidak Sadar', [0.10 0.35 0.65] ; ...
        find(F.y == 1, 1), 'Sadar',       [0.85 0.35 0.10] };

    % Skala-y DISAMAKAN untuk kedua panel. Kalau tiap panel diskalakan sendiri, dua
    % window beramplitudo sangat berbeda akan tampak sama besar dan perbandingannya
    % menyesatkan -- padahal perbedaan amplitudo justru salah satu pembeda antar kelas.
    ymaks = 0;
    for c = 1:size(contoh, 1)
        if ~isempty(contoh{c,1})
            ymaks = max(ymaks, max(abs(F.X(contoh{c,1}, :))));
        end
    end
    if ymaks == 0, ymaks = 1; end
    ylim_sama = [-1.05 1.05] * double(ymaks);

    for c = 1:size(contoh, 1)
        subplot(3, 1, c + 1); hold on
        k = contoh{c,1};
        if isempty(k)
            title(sprintf('Kelas %s: tidak ada window pada subjek ini', contoh{c,2}), ...
                  'FontWeight', 'normal');
            axis off
            continue
        end
        plot(t_win, F.X(k, :), 'LineWidth', 0.7, 'Color', contoh{c,3});
        yline(0, '-', 'Color', [0.75 0.75 0.75]);
        xlim([0 t_win(end)]); ylim(ylim_sama); grid on; box off
        ylabel('Amplitudo (satuan IQR)');
        title(sprintf('%s -- window #%d, berakhir t=%.0f dtk, clipping %.2f%%', ...
                      contoh{c,2}, k, F.tend(k), F.pclip(k)), 'FontWeight', 'normal');
        if c == size(contoh, 1)
            xlabel(sprintf('Waktu dalam window (detik) -- %d sampel = %.0f detik @ %d Hz', ...
                           size(F.X, 2), size(F.X, 2)/fs_target, fs_target));
        else
            set(gca, 'XTickLabel', []);
        end
    end
    sgtitle(sprintf('%s - pelabelan tiga zona dan window keluaran', F.nama), 'FontWeight', 'bold');
end
