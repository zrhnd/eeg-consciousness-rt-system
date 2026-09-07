%% PRAPEMROSESAN - Pipeline pra-pemrosesan data latih BIS (Liu et al., 2018) di MATLAB
%
% Menghasilkan dataset window berlabel untuk pelatihan TCN dari berkas mentah
% data/raw/case*.mat.
%
% Urutan tahap: resample ke 128 Hz -> penyaringan jala-jala (lihat konstanta
% NOTCH_UTAMA, tiga pilihan): 'FIR' = band-stop 49-51 Hz + high-pass 0,5 Hz +
% low-pass 51,2 Hz terpisah (rancangan sendiri); 'IIR' = notch 50 Hz +
% bandpass 0,5-63 Hz satu tahap (menyamai CTXSEG persis); 'FIR_BP' = band-stop
% 49-51 Hz TAPI dengan bandpass 0,5-63 Hz satu tahap (memisahkan pengaruh
% notch dari pengaruh pasca-filter, lihat docs/rencana-tcn.md Bagian B7) ->
% koreksi DC offset -> segmentasi + label + normalisasi.
%
% Keluaran: data/processed/windows.mat ('FIR'), windows_iir.mat ('IIR'), atau
% windows_fir_bp.mat ('FIR_BP') (X, y, case_id, window_end_time_s, pct_clipped)
%
% Cara jalan:
%   - VS Code : buka berkas ini, tekan tombol Run (atau MATLAB: Run File)
%   - MATLAB  : prapemrosesan
%   Direktori kerja tidak berpengaruh -- path diturunkan dari lokasi berkas ini.
%
% ---------------------------------------------------------------------------------
% KESETARAAN NUMERIK DENGAN scipy/numpy (RESAMPLE & PERSENTIL)
%
% resample() dan prctile() bawaan MATLAB punya konvensi berbeda dari
% scipy.signal.resample dan numpy.percentile, jadi dipakai fungsi lokal:
% resample_fft() (resampling berbasis FFT) dan persentil_dari_terurut()/
% iqr_numpy() (persentil konvensi numpy, method='linear'). irfft_numpy() menyusun
% manual padanan numpy.fft.irfft lewat pencerminan konjugat karena MATLAB tidak
% punya fungsi itu.
% ---------------------------------------------------------------------------------

clear; clc;
t_mulai_total = tic;

%% ============================ KONSTANTA ============================
% Mengubah salah satu nilai di bawah berarti model harus dilatih ulang: data uji
% real-time wajib melewati parameter yang sama persis dengan data latih.

FS_TARGET       = 128;    % Hz, laju seragam keluaran (sesuai proposal)
BIS_INTERVAL    = 5;      % detik, interval pengambilan nilai BIS

% Pelabelan tiga zona: window di zona transisi dibuang supaya batas antar kelas
% biner tetap tegas. Ambang bawah 65 mengikuti Johansen, Sebel dan Sigl (2000)
% via Liu et al. (2018); ambang atas 85 keputusan metodologis penelitian ini.
BIS_AMBANG_BAWAH = 65;    % BIS <  65          -> Tidak Sadar
BIS_AMBANG_ATAS  = 85;    % BIS >  85          -> Sadar
                          % 65 <= BIS <= 85    -> dibuang (zona transisi)

%% ---- Pilihan notch jalur utama: 'FIR' (default), 'IIR', atau 'FIR_BP' ----
% Menentukan filter mana yang dipakai untuk SELURUH windows.mat (bukan cuma
% Figur 4). Dipakai untuk membandingkan FIR vs IIR lewat hasil klasifikasi TCN,
% bukan cuma metrik SNR desain filter. Nama berkas keluaran mengikuti pilihan
% ini supaya ketiga varian tidak saling menimpa.
NOTCH_UTAMA = 'FIR';   % 'FIR', 'IIR', atau 'FIR_BP'

%% ---- Filter notch: band-stop FIR ----
% BANDSTOP_TRANS menentukan lebar transisi, yang menentukan jumlah tap fir1
% (aturan Harris, lihat bandstop_fir()).
BANDSTOP_LO     = 49.0;   % Hz
BANDSTOP_HI     = 51.0;   % Hz
BANDSTOP_TRANS  = 1.0;    % Hz, lebar transisi

%% ---- Filter high-pass dan low-pass (jalur FIR saja) ----
HIGHPASS_CUTOFF = 0.5;    % Hz
LOWPASS_CUTOFF  = 51.2;   % Hz, = 0,8 x 64 Hz (0,8 x Nyquist target) -- menyamakan
                          % cutoff anti-aliasing decimate() pada jalur data uji Muse2

%% ---- Filter notch: IIR + bandpass satu tahap (menyamai CTXSEG, diverifikasi
%% langsung dari segmentasi/preprocessed1.m, 7 September 2026) ----
NOTCH_F0     = 50.0;   % Hz, frekuensi jala-jala PLN
NOTCH_WIDTH  = 0.6;    % lebar notch dalam Hz -- dipakai lewat r = 1 - pi*NOTCH_WIDTH/fs
                       % (rumus desain bandwidth notch standar; BUKAN r = 1-NOTCH_WIDTH)
IIR_BANDPASS_ATAS = 63.0;  % Hz, jalur IIR memakai bandpass(x,[0.5 63],fs) satu tahap
                           % (fungsi bawaan MATLAB) menggantikan high-pass+low-pass terpisah

% NOTCH_UTAMA diterjemahkan ke dua sumbu independen (notch x pasca-filter) --
% lihat terapkan_notch()/terapkan_pasca() di bagian fungsi lokal.
switch upper(NOTCH_UTAMA)
    case 'FIR'
        NOTCH_METODE = 'FIR'; PASCA_METODE = 'hplp';
    case 'IIR'
        NOTCH_METODE = 'IIR'; PASCA_METODE = 'bandpass';
    case 'FIR_BP'
        NOTCH_METODE = 'FIR'; PASCA_METODE = 'bandpass';
    otherwise
        error('NOTCH_UTAMA tidak dikenali: %s (harus FIR, IIR, atau FIR_BP)', NOTCH_UTAMA);
end

% Pita SNR pembanding FIR vs IIR (Figur 4): sinyal = 0,5-63 Hz (menyamakan batas
% atas bandpass pra-pemrosesan skripsi teman/CTXSEG), noise = 48-52 Hz (rentang
% band-stop di atas).
SNR_BAND_SINYAL = [0.5 63];   % Hz
SNR_BAND_NOISE  = [48 52];    % Hz

% Clipping TIDAK menggugurkan window -- pct_clipped tetap dihitung dan disimpan
% sebagai metadata per window.
WINDOW_S        = 30;     % detik
STEP_S          = 5;      % detik, disamakan dengan BIS_INTERVAL

WIN_N  = round(WINDOW_S * FS_TARGET);   % 3840 sampel
STEP_N = round(STEP_S   * FS_TARGET);   % 640 sampel

% ---- Figur diagnostik: menampilkan satu subjek di tiap tahap pemrosesan.
% Kosongkan FIGURE_CASE ('') untuk mematikan figur -- pipeline tetap jalan normal.
FIGURE_CASE      = 'case1';
FIGURE_ZOOM_S    = 8;      % panjang cuplikan domain waktu, detik

% Cara memilih cuplikan: 'bersih' (default) cari area paling sedikit clipping;
% 'klipping' cari area paling banyak clipping. Isi FIGURE_ZOOM_DARI (detik) untuk
% menimpa keduanya.
FIGURE_ZOOM_MODE = 'bersih';
FIGURE_ZOOM_DARI = [];

% Path relatif terhadap lokasi berkas ini, bukan direktori kerja saat dijalankan.
DIR_SKRIP  = fileparts(mfilename('fullpath'));
DIR_MENTAH = fullfile(DIR_SKRIP, '..', 'data', 'raw');
DIR_HASIL  = fullfile(DIR_SKRIP, '..', 'data', 'processed');

assert(isfolder(DIR_MENTAH), 'Folder data mentah tidak ditemukan: %s', DIR_MENTAH);
if ~isfolder(DIR_HASIL), mkdir(DIR_HASIL); end

fprintf('FS_TARGET=%d Hz | window %d sampel (%ds) | stride %d sampel (%ds)\n', ...
    FS_TARGET, WIN_N, WINDOW_S, STEP_N, STEP_S);
if strcmpi(NOTCH_METODE, 'FIR')
    ket_notch_ringkas = sprintf('FIR band-stop %.1f-%.1f Hz', BANDSTOP_LO, BANDSTOP_HI);
else
    ket_notch_ringkas = sprintf('IIR notch %.1f Hz', NOTCH_F0);
end
if strcmpi(PASCA_METODE, 'hplp')
    ket_pasca_ringkas = sprintf('high-pass %.1f Hz + low-pass %.1f Hz terpisah', HIGHPASS_CUTOFF, LOWPASS_CUTOFF);
else
    ket_pasca_ringkas = sprintf('bandpass %.1f-%.1f Hz satu tahap', HIGHPASS_CUTOFF, IIR_BANDPASS_ATAS);
end
fprintf('NOTCH_UTAMA=%s -> notch: %s | pasca-filter: %s\n', NOTCH_UTAMA, ket_notch_ringkas, ket_pasca_ringkas);
fprintf('Label: BIS<%d Tidak Sadar | BIS>%d Sadar | %d-%d dibuang (zona transisi)\n', ...
    BIS_AMBANG_BAWAH, BIS_AMBANG_ATAS, BIS_AMBANG_BAWAH, BIS_AMBANG_ATAS);
fprintf('Clipping: tidak ditambal, tidak menggugurkan window, dicatat sebagai pct_clipped\n\n');

%% ============================ URUTAN SUBJEK ============================
% Diurutkan numerik (case1, case2, ..., case24), bukan leksikografis.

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

% Implied_Fs_Hz disimpan karena tidak bisa diturunkan dari kolom lain di tabel ini.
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

    % Berkas MAT v7.3 berisi EEG (1xN) dan bis (1xM) bertipe double.
    S   = load(fullfile(DIR_MENTAH, berkas(i).name));
    eeg = double(S.EEG(:)).';
    bis = double(S.bis(:)).';

    n_eeg = numel(eeg);
    n_bis = numel(bis);

    % Laju sesungguhnya tiap subjek (123-125,5 Hz), BUKAN 128 Hz -- menebaknya
    % menimbulkan penyimpangan durasi sampai 8,78 menit di case12.
    implied_fs = n_eeg / (n_bis * BIS_INTERVAL);

    % Sidik jari clipping ADC, dihitung pada sinyal mentah sebelum filtering
    % (filtering zero-phase menghaluskan nilai ekstrem berulang).
    terklip = (eeg == min(eeg)) | (eeg == max(eeg));

    % fig diisi hanya untuk subjek FIGURE_CASE, dibaca setelah loop selesai.
    rekam_figur = ~isempty(FIGURE_CASE) && strcmp(nama_case, FIGURE_CASE);
    if rekam_figur
        fig.aktif    = true;
        fig.nama     = nama_case;
        fig.fs_asli  = implied_fs;
        fig.bis      = bis;
        fig.mentah   = eeg;
        fig.terklip  = terklip;
    end

    %% ---- Resample ----
    % n_target dihitung dari DURASI terukur (bukan rasio sampel) supaya ujung tiap
    % window berhimpit persis dengan satu titik BIS.
    n_target = round(n_eeg / implied_fs * FS_TARGET);
    assert(n_target == n_bis * BIS_INTERVAL * FS_TARGET, ...
        '%s: n_target %d != n_bis*5*128 %d', nama_case, n_target, n_bis*BIS_INTERVAL*FS_TARGET);
    eeg = resample_fft(eeg, n_target);
    if rekam_figur, fig.resample = eeg; end

    %% ---- Filter Notch + Penyaringan Lanjutan (jalur utama: NOTCH_UTAMA) ----
    % Notch (NOTCH_METODE) dan pasca-filter (PASCA_METODE) dua sumbu independen
    % -- lihat penerjemahan NOTCH_UTAMA di bagian Konstanta.
    eeg = terapkan_notch(eeg, FS_TARGET, NOTCH_METODE, BANDSTOP_LO, BANDSTOP_HI, ...
        BANDSTOP_TRANS, NOTCH_F0, NOTCH_WIDTH);
    eeg = terapkan_pasca(eeg, FS_TARGET, PASCA_METODE, HIGHPASS_CUTOFF, LOWPASS_CUTOFF, IIR_BANDPASS_ATAS);
    if rekam_figur, fig.tersaring = eeg; end

    %% ---- Cabang Pembanding: 4 kombinasi notch x pasca-filter (hanya untuk Figur 4) ----
    % Memisahkan dua sumbu pilihan yang sebelumnya selalu berpasangan tetap
    % (FIR selalu dengan hp/lp terpisah, IIR selalu dengan bandpass): notch
    % (FIR/IIR) dan pasca-filter (hp/lp terpisah vs bandpass satu tahap),
    % supaya bisa dilihat kombinasi mana yang benar-benar berpengaruh.
    if rekam_figur
        fig.kombo = struct();
        fig.kombo.fir_hplp = terapkan_notch(fig.resample, FS_TARGET, 'FIR', ...
            BANDSTOP_LO, BANDSTOP_HI, BANDSTOP_TRANS, NOTCH_F0, NOTCH_WIDTH);
        fig.kombo.fir_hplp = terapkan_pasca(fig.kombo.fir_hplp, FS_TARGET, 'hplp', ...
            HIGHPASS_CUTOFF, LOWPASS_CUTOFF, IIR_BANDPASS_ATAS);

        fig.kombo.fir_bp = terapkan_notch(fig.resample, FS_TARGET, 'FIR', ...
            BANDSTOP_LO, BANDSTOP_HI, BANDSTOP_TRANS, NOTCH_F0, NOTCH_WIDTH);
        fig.kombo.fir_bp = terapkan_pasca(fig.kombo.fir_bp, FS_TARGET, 'bandpass', ...
            HIGHPASS_CUTOFF, LOWPASS_CUTOFF, IIR_BANDPASS_ATAS);

        fig.kombo.iir_hplp = terapkan_notch(fig.resample, FS_TARGET, 'IIR', ...
            BANDSTOP_LO, BANDSTOP_HI, BANDSTOP_TRANS, NOTCH_F0, NOTCH_WIDTH);
        fig.kombo.iir_hplp = terapkan_pasca(fig.kombo.iir_hplp, FS_TARGET, 'hplp', ...
            HIGHPASS_CUTOFF, LOWPASS_CUTOFF, IIR_BANDPASS_ATAS);

        fig.kombo.iir_bp = terapkan_notch(fig.resample, FS_TARGET, 'IIR', ...
            BANDSTOP_LO, BANDSTOP_HI, BANDSTOP_TRANS, NOTCH_F0, NOTCH_WIDTH);
        fig.kombo.iir_bp = terapkan_pasca(fig.kombo.iir_bp, FS_TARGET, 'bandpass', ...
            HIGHPASS_CUTOFF, LOWPASS_CUTOFF, IIR_BANDPASS_ATAS);
    end

    % Mask clipping dipetakan ke kisi baru dengan tetangga-terdekat (bukan interpolasi).
    terklip_rs = petakan_mask(terklip, implied_fs, FS_TARGET, n_target);

    %% ---- Koreksi DC Offset ----
    eeg = eeg - mean(eeg);
    if rekam_figur, fig.dc = eeg; fig.terklip_rs = terklip_rs; end

    %% ---- Segmentasi, Label, dan Normalisasi ----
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
    % Urutan nilai harus sama dengan VariableNames di atas (dicocokkan berdasar posisi).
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

switch upper(NOTCH_UTAMA)
    case 'FIR'
        nama_keluaran = 'windows.mat';
        nama_manifest = 'manifest_matlab.csv';
    case 'IIR'
        nama_keluaran = 'windows_iir.mat';
        nama_manifest = 'manifest_matlab_iir.csv';
    case 'FIR_BP'
        nama_keluaran = 'windows_fir_bp.mat';
        nama_manifest = 'manifest_matlab_fir_bp.csv';
end
berkas_keluaran = fullfile(DIR_HASIL, nama_keluaran);
save(berkas_keluaran, 'X', 'y', 'case_id', 'window_end_time_s', 'pct_clipped', '-v7.3');
writetable(ringkas, fullfile(DIR_HASIL, nama_manifest));

info = dir(berkas_keluaran);
fprintf('Disimpan: %s (%.1f MB)\n', berkas_keluaran, info.bytes/1e6);
fprintf('Disimpan: %s\n', fullfile(DIR_HASIL, nama_manifest));
fprintf('\nTotal waktu: %.1f detik\n', toc(t_mulai_total));

%% ============================ FIGUR DIAGNOSTIK ============================

if ~isempty(FIGURE_CASE)
    if fig.aktif
        tampilkan_figur(fig, FS_TARGET, NOTCH_F0, HIGHPASS_CUTOFF, LOWPASS_CUTOFF, ...
            BANDSTOP_LO, BANDSTOP_HI, SNR_BAND_SINYAL, SNR_BAND_NOISE, ...
            BIS_AMBANG_BAWAH, BIS_AMBANG_ATAS, BIS_INTERVAL, FIGURE_ZOOM_S, ...
            FIGURE_ZOOM_MODE, FIGURE_ZOOM_DARI, NOTCH_METODE, PASCA_METODE, IIR_BANDPASS_ATAS);
    else
        warning('FIGURE_CASE "%s" tidak ada di %s -- figur dilewati.', FIGURE_CASE, DIR_MENTAH);
    end
end

%% ============================ FUNGSI LOKAL ============================

function y = notch_iir(x, fs, f0, notch_width)
% Notch IIR via penempatan zero-pole manual -- rumus dan parameter diverifikasi
% persis menyamai segmentasi/preprocessed1.m milik CTXSEG (diperiksa langsung
% 7 September 2026). Zero tepat di unit circle pada f0 (penolakan sempurna di
% titik itu); radius pole r = 1 - pi*notch_width/fs (rumus desain bandwidth
% notch standar -- notch_width di sini adalah lebar pita dalam Hz, BUKAN
% "1-r" seperti sempat salah diasumsikan sebelumnya).
%
% Gain dinormalisasi terhadap DC: tanpa ini, poly(zeros)/poly(poles) punya
% penguatan >1 di luar notch, yang membuat sinyal melonjak tanpa mengubah
% lebar/kedalaman notch itu sendiri.
    fn = fs / 2;
    freqRatio = f0 / fn;
    zeros_ = [exp(1j*pi*freqRatio), exp(-1j*pi*freqRatio)];
    r_pole = 1 - (pi * notch_width / fs);
    poles_ = r_pole * zeros_;
    b = poly(zeros_);
    a = poly(poles_);
    gain_dc = polyval(b, 1) / polyval(a, 1);
    b = b / gain_dc;
    y = filtfilt(b, a, x);
end


function y = terapkan_notch(x, fs, notch_metode, bs_lo, bs_hi, bs_trans, notch_f0, notch_width)
% Tahap notch jala-jala saja, terpisah dari pasca-filter -- 'FIR' (band-stop)
% atau 'IIR' (pole-zero, parameter menyamai CTXSEG).
    if strcmpi(notch_metode, 'FIR')
        y = bandstop_fir(x, fs, bs_lo, bs_hi, bs_trans);
    else
        y = notch_iir(x, fs, notch_f0, notch_width);
    end
end


function y = terapkan_pasca(x, fs, pasca_metode, hp_cut, lp_cut, iir_bp_atas)
% Tahap pasca-notch saja, terpisah dari notch -- 'hplp' (high-pass + low-pass
% terpisah, rancangan sendiri) atau 'bandpass' (satu tahap 0,5-63 Hz, memakai
% fungsi bandpass() bawaan MATLAB, menyamai CTXSEG).
    if strcmpi(pasca_metode, 'hplp')
        y = highpass_bersama(x, fs, hp_cut);
        y = lowpass_bersama(y, fs, lp_cut);
    else
        y = bandpass(x, [hp_cut iir_bp_atas], fs);
    end
end


function y = terapkan_jalur_notch(x, fs, metode, bs_lo, bs_hi, bs_trans, hp_cut, lp_cut, ...
        notch_f0, notch_width, iir_bp_atas)
% Rangkaian penyaringan jala-jala LENGKAP untuk jalur utama ('FIR' atau
% 'IIR') -- notch dan pasca-filter berpasangan tetap sesuai rancangan yang
% berlaku: FIR selalu dengan hp/lp terpisah, IIR selalu dengan bandpass satu
% tahap (menyamai CTXSEG persis). Untuk menguji notch dan pasca-filter secara
% independen (4 kombinasi), pakai terapkan_notch()/terapkan_pasca() langsung.
    if strcmpi(metode, 'FIR')
        y = terapkan_notch(x, fs, 'FIR', bs_lo, bs_hi, bs_trans, notch_f0, notch_width);
        y = terapkan_pasca(y, fs, 'hplp', hp_cut, lp_cut, iir_bp_atas);
    else
        y = terapkan_notch(x, fs, 'IIR', bs_lo, bs_hi, bs_trans, notch_f0, notch_width);
        y = terapkan_pasca(y, fs, 'bandpass', hp_cut, lp_cut, iir_bp_atas);
    end
end


function y = highpass_bersama(x, fs, cutoff)
% Menghilangkan drift sangat lambat yang tidak sepenuhnya dihilangkan oleh
% Koreksi DC Offset (DC offset hanya menghilangkan komponen 0 Hz murni).
    y = highpass(x, cutoff, fs);
end


function y = lowpass_bersama(x, fs, cutoff)
% Low-pass Chebyshev I orde-8, ripple 0,05 dB, zero-phase -- desain yang sama
% dipakai decimate() sebagai anti-aliasing default. Dijalankan setelah
% standardisasi laju supaya bentuk spektral data latih dan data uji seragam.
    [z, p, k] = cheby1(8, 0.05, cutoff / (fs/2));
    [sos, g]  = zp2sos(z, p, k);
    y = filtfilt(sos, g, x);
end


function y = bandstop_fir(x, fs, lo, hi, trans_hz)
% FIR band-stop -- jalur utama pipeline. Jumlah tap dihitung dari lebar transisi
% (aturan Harris, ~3,3/lebar_transisi_ternormalisasi untuk fir1 Hamming default),
% dibulatkan ke ganjil supaya filter berfase-linear simetris genap.
    n_tap = ceil(3.3 * fs / trans_hz);
    if mod(n_tap, 2) == 0, n_tap = n_tap + 1; end
    b = fir1(n_tap - 1, [lo hi] / (fs/2), 'stop');
    y = filtfilt(b, 1, x);
end


function snr_db = hitung_snr(P, f, band_sinyal, band_noise)
% SNR pembanding DESAIN FILTER notch (bukan estimasi SNR EEG-vs-artefak umum):
% daya pita sinyal dibagi sisa daya di sekitar frekuensi jala-jala PLN.
% bandpower(...,'psd') mengintegralkan PSD (keluaran pwelch) memakai aturan
% trapesium -- Signal Processing Toolbox.
    p_sinyal = bandpower(P, f, band_sinyal, 'psd');
    p_noise  = bandpower(P, f, band_noise, 'psd');
    snr_db   = 10 * log10(p_sinyal / p_noise);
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
% Potong sinyal jadi window, beri label dari titik BIS terdekat ke UJUNG window
% (window mewakili "30 detik terakhir sampai saat ini", konsisten skenario
% real-time), saring, lalu normalisasi robust per window.
%
% Dua saringan berurutan, keduanya berdasar nilai BIS:
%   1. Sentinel (BIS < 0, kode error alat) -> dibuang tanpa pemulihan.
%   2. Zona transisi (ambang_bawah <= BIS <= ambang_atas) -> dibuang.
% Clipping TIDAK menggugurkan window -- pct_clip cuma metadata.
%
% Urutan saringan penting untuk pelaporan: tiap window hanya dihitung pada
% saringan pertama yang menjatuhkannya, sehingga n_lolos + n_ex_sent + n_ex_tran
% = jumlah kandidat.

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

        % Normalisasi robust: (x - median) / IQR, dihitung per window (bukan global).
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
        % > ambang_atas -- satu perbandingan sudah cukup memisahkan keduanya.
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
% IQR (persentil 75 - persentil 25) memakai konvensi numpy.percentile
% (method='linear'), beda dari prctile() bawaan MATLAB. Sort sekali dipakai
% untuk kedua persentil karena fungsi ini dipanggil puluhan ribu kali.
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
% Padanan scipy.signal.resample(x, num) berbasis FFT -- dipakai karena resample()
% bawaan MATLAB butuh rasio p/q bilangan bulat yang di sini tidak praktis
% (ribuan, karena rasio 128/~124,8 Hz tidak sederhana).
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
% Padanan numpy.fft.irfft(Xpos, n) -- MATLAB tidak punya fungsi ini, jadi spektrum
% dua sisi disusun manual lewat pencerminan konjugat.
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


function tampilkan_figur(F, fs_target, notch_f0, hp_cut, lp_cut, bs_lo, bs_hi, ...
                          snr_band_sinyal, snr_band_noise, ...
                          amb_bawah, amb_atas, bis_interval, zoom_s, zoom_mode, zoom_dari, ...
                          notch_metode, pasca_metode, iir_bp_atas)
% Menampilkan satu subjek di tiap tahap pipeline: empat figur, semuanya digambar
% dari data yang DITANGKAP saat pipeline berjalan (bukan dihitung ulang).
%
% Catatan sumbu waktu: tahap mentah masih di laju ASLI subjek (implied_fs,
% ~123-125,5 Hz); tahap sesudahnya sudah di 128 Hz karena resample dijalankan
% lebih dulu. Keduanya digambar terhadap waktu absolut (detik) supaya sejajar.

    fs0 = F.fs_asli;
    n0  = numel(F.mentah);
    n1  = numel(F.dc);

    if strcmpi(notch_metode, 'FIR')
        ket_notch_utama = sprintf('band-stop FIR %.0f-%.0f Hz', bs_lo, bs_hi);
    else
        ket_notch_utama = sprintf('notch IIR %.0f Hz', notch_f0);
    end
    if strcmpi(pasca_metode, 'hplp')
        ket_pasca = sprintf('high-pass %.1f Hz + low-pass %.1f Hz', hp_cut, lp_cut);
    else
        ket_pasca = sprintf('bandpass %.1f-%.1f Hz satu tahap', hp_cut, iir_bp_atas);
    end

    % ---- Tentukan cuplikan yang ditampilkan.
    if ~isempty(zoom_dari)
        t_awal = zoom_dari;
        pilih  = 'ditentukan manual';
    else
        lebar = max(1, round(zoom_s * fs0));
        kerapatan = movsum(double(F.terklip), lebar) / lebar;

        % Hindari 60 detik di kedua ujung rekaman: di sana ada transien tepi filtfilt.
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
    % Empat panel, satu per tahap pipeline -- murni perbandingan bentuk sinyal
    % antar tahap. Efek penapisan sengaja tidak ditunjukkan di sini (skalanya
    % terlalu halus); bukti kerjanya ada di Figur 2 (spektrum).
    figure('Name', sprintf('%s - tahap pemrosesan (domain waktu)', F.nama), ...
           'Color', 'w', 'Position', [60 40 1000 700]);
    tl = tiledlayout(4, 1, 'TileSpacing', 'compact', 'Padding', 'compact');

    biru = [0.10 0.35 0.65];

    tahap = { ...
        w0, F.mentah(j0),    sprintf('1. Sinyal mentah  (%.2f Hz)', fs0),                    1 ; ...
        w1, F.resample(j1),  sprintf('2. Setelah resample ke %d Hz', fs_target),             0 ; ...
        w1, F.tersaring(j1), sprintf('3. Setelah penyaringan bersama (%s + %s)', ...
                                      ket_notch_utama, ket_pasca),                            0 ; ...
        w1, F.dc(j1),        '4. Setelah koreksi DC offset (siap disegmentasi)',             0 };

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
    % Kurva "setelah resample" berimpit dengan "mentah" -- bukti perubahan laju
    % ~125 -> 128 Hz tidak mengubah isi spektral sinyal.
    figure('Name', sprintf('%s - spektrum tiap tahap', F.nama), ...
           'Color', 'w', 'Position', [120 60 1100 620]);

    [P1, f1] = pwelch(F.mentah,    hann(4096), 2048, 8192, fs0);
    [P2, f2] = pwelch(F.resample,  hann(4096), 2048, 8192, fs_target);
    [P3, f3] = pwelch(F.tersaring, hann(4096), 2048, 8192, fs_target);
    dB = @(P) 10*log10(max(P, realmin));

    for panel = 1:2
        subplot(1, 2, panel); hold on
        plot(f1, dB(P1), 'LineWidth', 1.0, 'Color', [0.60 0.60 0.60]);
        % Mentah tebal solid, resample tipis putus-putus DI ATASNYA -- keduanya
        % berimpit, jadi digambar beda gaya supaya keberimpitannya tetap terbaca.
        plot(f2, dB(P2), 'LineWidth', 1.0, 'Color', [0.15 0.50 0.25], 'LineStyle', '--');
        plot(f3, dB(P3), 'LineWidth', 1.6, 'Color', [0.10 0.35 0.65]);
        xline(hp_cut,   ':',  'Color', [0.5 0.5 0.5]);
        if strcmpi(notch_metode, 'FIR')
            xline(bs_lo, ':',  'Color', [0.5 0.5 0.5]);
            xline(bs_hi, ':',  sprintf('band-stop %.0f-%.0f Hz', bs_lo, bs_hi), 'Color', [0.5 0.5 0.5], ...
                  'LabelVerticalAlignment', 'bottom');
        else
            xline(notch_f0,   ':',  sprintf('notch %.0f Hz', notch_f0), 'Color', [0.5 0.5 0.5], ...
                  'LabelVerticalAlignment', 'bottom');
        end
        if strcmpi(pasca_metode, 'hplp')
            xline(lp_cut, '--', sprintf('%.1f Hz', lp_cut), 'Color', [0.75 0.10 0.10], ...
                  'LabelVerticalAlignment', 'bottom');
        else
            xline(iir_bp_atas, '--', sprintf('%.1f Hz', iir_bp_atas), 'Color', [0.75 0.10 0.10], ...
                  'LabelVerticalAlignment', 'bottom');
        end
        xline(fs0/2,    '-.', sprintf('Nyquist asli %.1f Hz', fs0/2), ...
              'Color', [0.35 0.35 0.35], 'LabelVerticalAlignment', 'top');
        grid on; box off
        xlabel('Frekuensi (Hz)'); ylabel('PSD (dB/Hz)');
        if panel == 1
            xlim([0 fs_target/2]);
            title('Seluruh pita', 'FontWeight', 'normal');
            legend({'1. mentah', '2. setelah resample (berimpit dengan 1)', ...
                    '3. setelah penyaringan bersama'}, 'Location', 'southwest', 'Box', 'off');
        else
            xlim([40 fs_target/2]);
            title('Perbesaran 40 Hz - Nyquist: bentuk penapisan jala-jala', ...
                  'FontWeight', 'normal');
            % Pita di kanan garis ini hanya dimiliki kurva resample/tersaring: sebelum
            % resample sinyal tidak punya frekuensi setinggi itu.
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

    % --- Dua panel bawah: contoh window SETELAH normalisasi robust, satu per kelas
    % -- inilah bentuk yang dilihat TCN. Dipisah per panel supaya bentuk gelombang
    % masing-masing kelas terbaca utuh tanpa saling menutupi.
    t_win = (0:size(F.X, 2)-1) / fs_target;
    contoh = { ...
        find(F.y == 0, 1), 'Tidak Sadar', [0.10 0.35 0.65] ; ...
        find(F.y == 1, 1), 'Sadar',       [0.85 0.35 0.10] };

    % Skala-y DISAMAKAN untuk kedua panel supaya perbandingan amplitudo antar
    % kelas tidak menyesatkan.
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

    %% ---------------- FIGUR 4: notch (FIR/IIR) x pasca-filter (hp/lp/bandpass), 4 kombinasi ----------------
    % Analisis/diskusi metodologi -- BUKAN bagian keluaran pipeline. Memisahkan
    % dua sumbu pilihan yang sebelumnya selalu berpasangan tetap: notch
    % (FIR/IIR) dan pasca-filter (hp/lp terpisah vs bandpass satu tahap).
    % Kombinasi "jalur utama" yang benar-benar dipakai untuk windows.mat
    % ditandai tersendiri di legenda (mengikuti notch_utama).
    kombo = { ...
        'fir_hplp', 'FIR notch + hp/lp',      [0.80 0.40 0.10] ; ...
        'fir_bp',   'FIR notch + bandpass',   [0.85 0.65 0.20] ; ...
        'iir_hplp', 'IIR notch + hp/lp',      [0.35 0.55 0.85] ; ...
        'iir_bp',   'IIR notch + bandpass',   [0.10 0.35 0.65] };

    kunci_utama = [lower(notch_metode) '_' pasca_metode];
    kunci_utama = strrep(kunci_utama, '_bandpass', '_bp');

    dB2 = @(P) 10*log10(max(P, realmin));
    n_kombo = size(kombo, 1);
    Pk = cell(n_kombo, 1); fk = cell(n_kombo, 1); snrk = zeros(n_kombo, 1);
    for i = 1:n_kombo
        [Pk{i}, fk{i}] = pwelch(F.kombo.(kombo{i,1}), hann(4096), 2048, 8192, fs_target);
        snrk(i) = hitung_snr(Pk{i}, fk{i}, snr_band_sinyal, snr_band_noise);
    end

    figure('Name', sprintf('%s - notch x pasca-filter, 4 kombinasi', F.nama), ...
           'Color', 'w', 'Position', [160 80 1150 640]);

    for panel = 1:2
        subplot(1, 2, panel); hold on
        for i = 1:n_kombo
            lebar = 1.0;
            if strcmp(kombo{i,1}, kunci_utama), lebar = 2.2; end
            plot(fk{i}, dB2(Pk{i}), 'LineWidth', lebar, 'Color', kombo{i,3});
        end
        xline(notch_f0, '--', sprintf('%.0f Hz', notch_f0), 'Color', [0.35 0.35 0.35], ...
              'LabelVerticalAlignment', 'bottom');
        grid on; box off
        xlabel('Frekuensi (Hz)'); ylabel('PSD (dB/Hz)');
        if panel == 1
            xlim([0 fs_target/2]);
            title('Seluruh pita', 'FontWeight', 'normal');
            teks_legenda = cell(n_kombo, 1);
            for i = 1:n_kombo
                tanda = '';
                if strcmp(kombo{i,1}, kunci_utama), tanda = ', JALUR UTAMA'; end
                teks_legenda{i} = sprintf('%s  (SNR %.1f dB%s)', kombo{i,2}, snrk(i), tanda);
            end
            legend(teks_legenda, 'Location', 'southwest', 'Box', 'off', 'FontSize', 8);
        else
            xlim([40 fs_target/2]);
            title('Perbesaran 40 Hz - Nyquist: bentuk penapisan tiap kombinasi', 'FontWeight', 'normal');
        end
    end
    sgtitle(sprintf(['%s - notch (FIR/IIR) x pasca-filter (hp/lp/bandpass), 4 kombinasi   ' ...
                     '(SNR = daya %.1f-%.1f Hz / daya %.0f-%.0f Hz)'], ...
                    F.nama, snr_band_sinyal(1), snr_band_sinyal(2), ...
                    snr_band_noise(1), snr_band_noise(2)), 'FontWeight', 'bold');

    fprintf('SNR 4 kombinasi notch x pasca-filter (%s):\n', F.nama);
    for i = 1:n_kombo
        tanda = '';
        if strcmp(kombo{i,1}, kunci_utama), tanda = ' [JALUR UTAMA]'; end
        fprintf('  %-22s %6.2f dB%s\n', kombo{i,2}, snrk(i), tanda);
    end
end
