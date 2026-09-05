%% PRAPEMROSESAN - Pipeline pra-pemrosesan data latih BIS (Liu et al., 2018) di MATLAB
%
% Menghasilkan dataset window berlabel untuk pelatihan TCN, langsung dari berkas
% mentah data/raw/case*.mat.
%
% Urutan tahap (diperbarui 4 September 2026, lihat "RIWAYAT PERUBAHAN FILTER" di
% bawah untuk alasannya):
%   resample ke 128 Hz -> penyaringan bersama (notch IIR 50 Hz + high-pass 0,5 Hz
%   + low-pass 51,2 Hz, semuanya di kisi 128 Hz) -> koreksi DC offset
%   -> segmentasi + label + normalisasi
%
% Porting awal dari prototipe Python (commit 81e14e4, notebooks/preprocessing.ipynb).
% Tahap RESAMPLE dan PERSENTIL masih ditulis supaya hasilnya cocok persis dengan
% prototipe itu -- lihat catatan "kesetaraan numerik" di bawah. Tahap PENYAPISAN
% (filtering) TIDAK LAGI mengikuti prototipe Python sejak 4 September 2026 -- lihat
% riwayat perubahan di bawah.
%
% Tahap PELABELAN sengaja BERBEDA dari prototipe sejak 2 September 2026: prototipe
% memakai ambang tunggal (BIS >= 65 = Sadar), berkas ini memakai skema tiga zona
% dengan zona transisi 65-85 dibuang (lihat blok konstanta).
%
% Keluaran: data/processed/windows.mat  (X, y, case_id, window_end_time_s, pct_clipped)
%
% Cara jalan:
%   - VS Code : buka berkas ini, tekan tombol Run (atau MATLAB: Run File)
%   - MATLAB  : prapemrosesan
%   Direktori kerja tidak berpengaruh -- path diturunkan dari lokasi berkas ini.
%
% ---------------------------------------------------------------------------------
% RIWAYAT PERUBAHAN FILTER (4 September 2026)
%
% Sebelumnya tahap penyapisan memakai FIR band-stop 49-51 Hz (dihitung dari lebar
% transisi, diterapkan SEBELUM resample di laju asli subjek) diikuti low-pass
% bersama 51,2 Hz SESUDAH resample. Alasan awal memilih FIR band-stop adalah
% menyamakan metode dengan pra-pemrosesan skripsi teman (CTXSEG, yang memegang
% tahap ini pada diagram blok sistem) -- tapi setelah kode teman yang sesungguhnya
% diperiksa, metodenya ternyata BUKAN FIR band-stop, melainkan notch IIR (penempatan
% zero-pole manual di 50 Hz) diikuti bandpass 0,5-63 Hz. Supaya benar-benar
% menyamakan metode (bukan cuma menyamakan target frekuensi), tahap penyapisan
% diganti mengikuti pendekatan itu: notch IIR 50 Hz + high-pass 0,5 Hz, sambil
% mempertahankan low-pass 51,2 Hz (bukan 63 Hz) karena alasannya berbeda dan tetap
% berlaku -- menyamakan cutoff anti-aliasing decimate() default pada jalur data uji
% Muse2 256 Hz, tidak terkait pemilihan metode notch.
%
% Notch dan high-pass BARU ini sengaja dijalankan SESUDAH resample (di kisi 128 Hz
% pasti/terukur), bukan SEBELUM resample seperti band-stop FIR lama (di laju asli
% yang cuma ~124,8 Hz, bukan 128 Hz sungguhan). Kalau notch/high-pass dijalankan
% sebelum resample dengan fn=Fs/2 memakai Fs=128 Hz tetap (seperti kode aslinya di
% skripsi teman), cutoff efektifnya bergeser ~2,5% dari yang diklaim -- persis
% masalah "menebak laju sampling" yang sudah diidentifikasi di tempat lain berkas
% ini. Menjalankannya sesudah resample menghindari masalah itu sepenuhnya karena
% fs=128 Hz di titik itu bukan asumsi, melainkan hasil resample yang sudah pasti.
%
% Tahap TAMBAL SAMPEL TERKLIP (interpolasi linear sebelum filtering) juga DIHAPUS
% pada tanggal yang sama. Window dengan sampel terklip sekarang dipakai APA ADANYA
% (belum ditambal), menyamakan dengan pipeline teman yang tidak punya penanganan
% clipping. Kebijakan sebelumnya (menambal tapi tidak membuang window) didasarkan
% pada bukti terukur bahwa tanpa tambal, spektrum terdistorsi sistematis ke frekuensi
% tinggi (delta +0,6 dB s/d gamma +4,2 dB pada percobaan dengan/tanpa tambal) --
% bukti itu masih berlaku, jadi kalau perbedaan spektral latih-vs-uji karena clipping
% ternyata bermasalah pada evaluasi akhir, ini kandidat pertama yang perlu ditinjau
% ulang. Kolom pct_clipped tetap dihitung dan disimpan sebagai metadata per window
% (dari mask sampel yang menempel di batas ADC pada sinyal mentah), jadi datanya
% tetap tersedia untuk dianalisis meski tidak lagi dipakai menambal atau menggugurkan.
% ---------------------------------------------------------------------------------
% CATATAN KESETARAAN NUMERIK DENGAN scipy (masih berlaku untuk RESAMPLE & PERSENTIL)
%
% Dua tempat MATLAB berbeda default dengan Python, ditangani eksplisit lewat fungsi
% lokal di bagian bawah berkas ini:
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
%   rfft/irfft: MATLAB tidak punya padanan langsung; disusun manual lewat
%   pencerminan konjugat di irfft_numpy().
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

% Notch IIR 50 Hz: penempatan zero-pole manual, menyamakan metode dengan
% pra-pemrosesan skripsi teman (lihat "RIWAYAT PERUBAHAN FILTER" di atas berkas).
% NOTCH_WIDTH mengatur seberapa jauh pole didekatkan ke zero -- makin kecil, makin
% sempit notch-nya (lebih tepat sasaran tapi respons transiennya lebih panjang).
NOTCH_F0        = 50.0;   % Hz, frekuensi jala-jala PLN
NOTCH_WIDTH     = 0.6;    % 0-1, jarak relatif pole dari unit circle
HIGHPASS_CUTOFF = 0.5;    % Hz, menyamakan komponen high-pass pada bandpass() teman
LOWPASS_CUTOFF  = 51.2;   % Hz, = 0,8 x 64 Hz (0,8 x Nyquist target) -- alasannya
                          % tidak terkait notch/high-pass di atas, lihat komentar
                          % di fungsi lowpass_bersama()

% ---- Pembanding notch (analisis, BUKAN bagian pipeline utama, ditambahkan 5
% September 2026) ---------------------------------------------------------------
% FIR band-stop di bawah ini HANYA dipakai di Figur 4, membandingkan terhadap notch
% IIR di atas. Ini rancangan lama yang sempat dipakai sebelum 4 September 2026 (lihat
% "RIWAYAT PERUBAHAN FILTER"), dihidupkan lagi murni untuk bahan diskusi metodologi
% dengan teman -- TIDAK memengaruhi data latih (windows.mat) sama sekali.
BANDSTOP_LO    = 49.0;   % Hz
BANDSTOP_HI    = 51.0;   % Hz
BANDSTOP_TRANS = 1.0;    % Hz, lebar transisi -- menentukan jumlah tap fir1

% Pita untuk menghitung SNR pembanding kedua notch (Figur 4). Sinyal = daya pita EEG
% yang relevan secara klinis (0,5-40 Hz, batas bawah sama dengan cutoff high-pass di
% atas); noise = sisa daya tepat di sekitar frekuensi jala-jala PLN setelah notch
% bekerja (rentang sama dengan BANDSTOP di atas, supaya definisi "sekitar 50 Hz"-nya
% konsisten dengan lebar band-stop yang dibandingkan). Definisi ini murni untuk
% membandingkan DESAIN FILTER, bukan estimasi SNR EEG-vs-artefak secara umum -- tidak
% ada sinyal EEG bersih (ground truth) yang tersedia untuk pembanding semacam itu.
SNR_BAND_SINYAL = [0.5 40];   % Hz
SNR_BAND_NOISE  = [48 52];    % Hz, = rentang BANDSTOP_LO-BANDSTOP_HI

% TIDAK ADA AMBANG CLIPPING (keputusan 2 September 2026). Window yang mengandung
% sampel terklip TETAP DIPAKAI seluruhnya. Proporsi sampel terkliipnya tetap dihitung
% dan disimpan sebagai pct_clipped -- jadi kalau nanti perlu disaring atau dianalisis,
% datanya sudah tersedia tanpa menjalankan ulang pipeline. Sampel terklip TIDAK LAGI
% ditambal sebelum filtering (dihapus 4 September 2026, lihat "RIWAYAT PERUBAHAN
% FILTER" di atas berkas) -- dipakai apa adanya.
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
fprintf('Notch %.1f Hz (IIR, width %.1f) | high-pass %.1f Hz | low-pass %.1f Hz\n', ...
    NOTCH_F0, NOTCH_WIDTH, HIGHPASS_CUTOFF, LOWPASS_CUTOFF);
fprintf('Label: BIS<%d Tidak Sadar | BIS>%d Sadar | %d-%d dibuang (zona transisi)\n', ...
    BIS_AMBANG_BAWAH, BIS_AMBANG_ATAS, BIS_AMBANG_BAWAH, BIS_AMBANG_ATAS);
fprintf('Clipping: tidak ditambal, tidak menggugurkan window, dicatat sebagai pct_clipped\n\n');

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

    % ---- Resample ke laju target. n_target dihitung dari DURASI terukur, bukan dari
    % rasio sampel -- inilah yang menjamin ujung tiap window berhimpit persis dengan
    % satu titik BIS (5 detik x 128 Hz = 640 sampel bulat). Dijalankan LANGSUNG pada
    % sinyal mentah (belum ditambal, belum disaring) -- lihat "RIWAYAT PERUBAHAN
    % FILTER" di header berkas untuk alasan urutan ini.
    n_target = round(n_eeg / implied_fs * FS_TARGET);
    assert(n_target == n_bis * BIS_INTERVAL * FS_TARGET, ...
        '%s: n_target %d != n_bis*5*128 %d', nama_case, n_target, n_bis*BIS_INTERVAL*FS_TARGET);
    eeg = resample_fft(eeg, n_target);
    if rekam_figur, fig.resample = eeg; end

    % ---- Penyaringan bersama di kisi 128 Hz: notch IIR 50 Hz + high-pass 0,5 Hz +
    % low-pass 51,2 Hz. Ketiganya dijalankan SESUDAH resample supaya fs=128 Hz di
    % titik ini pasti/terukur (bukan asumsi) -- lihat "RIWAYAT PERUBAHAN FILTER" di
    % header berkas. Low-pass 51,2 Hz alasannya berbeda dari notch/high-pass: itu
    % yang menyamakan bentuk spektral jalur data latih dan jalur data uji (Muse 2),
    % karena cutoff anti-aliasing decimate() ternormalisasi terhadap laju SUMBER, dan
    % kedua jalur bersumber dari laju berbeda (~124,8 Hz vs 256 Hz); tanpa tahap
    % bersama ini pita 52-64 Hz kedua jalur berbeda jauh.
    eeg = notch_iir(eeg, FS_TARGET, NOTCH_F0, NOTCH_WIDTH);
    eeg = highpass_bersama(eeg, FS_TARGET, HIGHPASS_CUTOFF);
    eeg = lowpass_bersama(eeg, FS_TARGET, LOWPASS_CUTOFF);
    if rekam_figur, fig.tersaring = eeg; end

    % ---- Cabang pembanding (analisis, BUKAN bagian pipeline utama) -- notch FIR
    % band-stop menggantikan notch IIR di atas, high-pass dan low-pass tetap SAMA,
    % supaya bedanya di Figur 4 murni berasal dari metode notch. Dihitung dari
    % fig.resample (sinyal yang sama persis masuk ke notch_iir di atas), hanya untuk
    % subjek FIGURE_CASE -- tidak pernah masuk ke X/y/windows.mat.
    if rekam_figur
        cmp = bandstop_fir(fig.resample, FS_TARGET, BANDSTOP_LO, BANDSTOP_HI, BANDSTOP_TRANS);
        cmp = highpass_bersama(cmp, FS_TARGET, HIGHPASS_CUTOFF);
        fig.tersaring_bandstop = lowpass_bersama(cmp, FS_TARGET, LOWPASS_CUTOFF);
    end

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
        tampilkan_figur(fig, FS_TARGET, NOTCH_F0, HIGHPASS_CUTOFF, LOWPASS_CUTOFF, ...
            BANDSTOP_LO, BANDSTOP_HI, SNR_BAND_SINYAL, SNR_BAND_NOISE, ...
            BIS_AMBANG_BAWAH, BIS_AMBANG_ATAS, BIS_INTERVAL, FIGURE_ZOOM_S, ...
            FIGURE_ZOOM_MODE, FIGURE_ZOOM_DARI);
    else
        warning('FIGURE_CASE "%s" tidak ada di %s -- figur dilewati.', FIGURE_CASE, DIR_MENTAH);
    end
end

%% ============================ FUNGSI LOKAL ============================

function y = notch_iir(x, fs, f0, notch_width)
% Notch IIR lewat penempatan zero-pole manual, menyamakan metode dengan
% pra-pemrosesan skripsi teman (CTXSEG) yang memegang tahap ini pada diagram blok
% sistem -- lihat "RIWAYAT PERUBAHAN FILTER" di header berkas.
%
% Zero ditempatkan TEPAT di unit circle pada frekuensi f0 (penolakan sempurna di
% titik itu); pole ditempatkan sedikit ke dalam (dikalikan 1-notch_width) supaya
% filter stabil sekaligus membuat notch-nya tidak sesempit satu titik matematis.
%
% NORMALISASI GAIN (penambahan terhadap desain aslinya -- lihat "RIWAYAT PERUBAHAN
% FILTER" di header berkas): poly(zeros)/poly(poles) tanpa pembagi gain punya
% penguatan >1 di luar titik notch (radius pole jauh lebih kecil dari radius zero),
% sekitar 2x di dekat DC untuk f0=50 Hz, fs=128 Hz, notch_width=0,6 -- dan karena
% filtfilt menerapkan filter dua arah, keluar jadi ~4x. Dibagi di sini dengan gain
% pada DC supaya passband-nya mendekati satu, TANPA mengubah lebar/kedalaman notch
% itu sendiri (radius dan sudut zero/pole tidak disentuh, cuma skala keseluruhan b).
    fn = fs / 2;
    freqRatio = f0 / fn;
    zeros_ = [exp(1j*pi*freqRatio), exp(-1j*pi*freqRatio)];
    poles_ = (1 - notch_width) * zeros_;
    b = poly(zeros_);
    a = poly(poles_);
    gain_dc = polyval(b, 1) / polyval(a, 1);
    b = b / gain_dc;
    y = filtfilt(b, a, x);
end


function y = highpass_bersama(x, fs, cutoff)
% High-pass, menyamakan komponen 0,5 Hz pada bandpass() pra-pemrosesan skripsi
% teman -- lihat "RIWAYAT PERUBAHAN FILTER" di header berkas.
%
% Menghilangkan drift sangat lambat (di bawah cutoff) yang tidak sepenuhnya
% dihilangkan oleh tahap Koreksi DC Offset -- DC offset hanya menghilangkan
% komponen 0 Hz murni, bukan osilasi pelan di dekat 0 Hz.
    y = highpass(x, cutoff, fs);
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


function y = bandstop_fir(x, fs, lo, hi, trans_hz)
% FIR band-stop, rancangan penyapisan jala-jala yang dipakai SEBELUM 4 September 2026
% (lihat "RIWAYAT PERUBAHAN FILTER" di header berkas). Dipertahankan di sini HANYA
% sebagai pembanding di Figur 4 -- tidak dipanggil di jalur pipeline utama, tidak
% memengaruhi windows.mat.
%
% Jumlah tap dihitung dari lebar transisi (~3,3/lebar_transisi_ternormalisasi,
% aturan Harris untuk filter Hamming default fir1), dibulatkan ke ganjil supaya
% filter berfase-linear simetris genap.
    n_tap = ceil(3.3 * fs / trans_hz);
    if mod(n_tap, 2) == 0, n_tap = n_tap + 1; end
    b = fir1(n_tap - 1, [lo hi] / (fs/2), 'stop');
    y = filtfilt(b, 1, x);
end


function snr_db = hitung_snr(P, f, band_sinyal, band_noise)
% SNR pembanding DESAIN FILTER notch (bukan estimasi SNR EEG-vs-artefak umum): daya
% pita EEG yang relevan (band_sinyal) dibagi sisa daya di sekitar frekuensi jala-jala
% PLN (band_noise) setelah notch bekerja. bandpower(...,'psd') mengintegralkan PSD
% (keluaran pwelch) memakai aturan trapesium pada rentang frekuensi yang diberikan --
% Signal Processing Toolbox.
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


function tampilkan_figur(F, fs_target, notch_f0, hp_cut, lp_cut, bs_lo, bs_hi, ...
                          snr_band_sinyal, snr_band_noise, ...
                          amb_bawah, amb_atas, bis_interval, zoom_s, zoom_mode, zoom_dari)
% Menampilkan satu subjek di tiap tahap pipeline: tiga figur, semuanya digambar dari
% data yang DITANGKAP saat pipeline berjalan (bukan dihitung ulang), jadi yang terlihat
% benar-benar sinyal yang masuk ke dataset.
%
% Catatan sumbu waktu -- ini yang paling gampang salah: tahap 1 (mentah) masih di laju
% ASLI subjek (implied_fs, ~123-125,5 Hz); tahap 2-4 (resample, tersaring, DC offset)
% sudah di 128 Hz karena resample dijalankan lebih dulu -- lihat "RIWAYAT PERUBAHAN
% FILTER" di header berkas. Keduanya digambar terhadap waktu ABSOLUT dalam detik
% supaya sejajar. Memakai 128 Hz untuk tahap mentah akan menggeser sumbunya 2,53%.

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
    % Empat panel, satu per tahap pipeline -- murni perbandingan bentuk sinyal antar
    % tahap. Efek penapisan sengaja TIDAK ditunjukkan di sini: pada skala-y sinyal
    % penuh yang dibuang penapis terlalu kecil untuk terlihat, dan bukti kerjanya
    % sudah disajikan di Figur 2 (spektrum) tempat perbedaannya memang terbaca.
    figure('Name', sprintf('%s - tahap pemrosesan (domain waktu)', F.nama), ...
           'Color', 'w', 'Position', [60 40 1000 700]);
    tl = tiledlayout(4, 1, 'TileSpacing', 'compact', 'Padding', 'compact');

    biru = [0.10 0.35 0.65];

    tahap = { ...
        w0, F.mentah(j0),    sprintf('1. Sinyal mentah  (%.2f Hz)', fs0),                    1 ; ...
        w1, F.resample(j1),  sprintf('2. Setelah resample ke %d Hz', fs_target),             0 ; ...
        w1, F.tersaring(j1), sprintf('3. Setelah penyaringan bersama (notch %.0f Hz + high-pass %.1f Hz + low-pass %.1f Hz)', ...
                                      notch_f0, hp_cut, lp_cut),                              0 ; ...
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
    %
    % Kurva "setelah resample" sengaja dipertahankan meski berimpit dengan "mentah":
    % keberimpitan itulah hasilnya, yaitu bukti bahwa perubahan laju ~125 -> 128 Hz
    % tidak mengubah isi spektral sinyal (resample dijalankan SEBELUM penyaringan --
    % lihat "RIWAYAT PERUBAHAN FILTER" di header berkas). Kurva resample juga
    % satu-satunya yang memuat pita di atas Nyquist asli subjek -- pita yang baru ada
    % setelah resample -- sehingga sekaligus menunjukkan tidak ada aliasing yang
    % tersuntik ke sana.
    figure('Name', sprintf('%s - spektrum tiap tahap', F.nama), ...
           'Color', 'w', 'Position', [120 60 1100 620]);

    [P1, f1] = pwelch(F.mentah,    hann(4096), 2048, 8192, fs0);
    [P2, f2] = pwelch(F.resample,  hann(4096), 2048, 8192, fs_target);
    [P3, f3] = pwelch(F.tersaring, hann(4096), 2048, 8192, fs_target);
    dB = @(P) 10*log10(max(P, realmin));

    for panel = 1:2
        subplot(1, 2, panel); hold on
        plot(f1, dB(P1), 'LineWidth', 1.0, 'Color', [0.60 0.60 0.60]);
        % Mentah tebal solid, resample tipis putus-putus DI ATASNYA. Keduanya
        % berimpit (belum ada penyaringan apa pun di titik ini), jadi kalau digambar
        % sama tebal dan sama-sama solid yang satu menutupi yang lain sepenuhnya dan
        % pembaca mengira ada tahap yang hilang. Dengan garis putus, hijau di
        % bawahnya tetap terlihat di sela-sela dan keberimpitannya justru terbaca.
        plot(f2, dB(P2), 'LineWidth', 1.0, 'Color', [0.15 0.50 0.25], 'LineStyle', '--');
        plot(f3, dB(P3), 'LineWidth', 1.6, 'Color', [0.10 0.35 0.65]);
        xline(hp_cut,   ':',  'Color', [0.5 0.5 0.5]);
        xline(notch_f0, ':',  sprintf('notch %.0f Hz', notch_f0), 'Color', [0.5 0.5 0.5], ...
              'LabelVerticalAlignment', 'bottom');
        xline(lp_cut,   '--', sprintf('%.1f Hz', lp_cut), 'Color', [0.75 0.10 0.10], ...
              'LabelVerticalAlignment', 'bottom');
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
            title('Perbesaran 40 Hz - Nyquist: takik notch dan lereng low-pass', ...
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

    %% ---------------- FIGUR 4: pembanding notch FIR band-stop vs IIR ----------------
    % Ditambahkan 5 September 2026, analisis/diskusi metodologi -- BUKAN bagian
    % keluaran pipeline. Notch IIR (dipakai jalur utama, lihat Figur 1-2) dibandingkan
    % terhadap notch FIR band-stop (rancangan lama sebelum 4 September 2026, lihat
    % "RIWAYAT PERUBAHAN FILTER" di header berkas). High-pass dan low-pass SAMA pada
    % kedua cabang, jadi bedanya di sini murni berasal dari metode notch-nya sendiri.
    figure('Name', sprintf('%s - pembanding notch FIR band-stop vs IIR', F.nama), ...
           'Color', 'w', 'Position', [160 80 1100 620]);

    [P_fir, f_fir] = pwelch(F.tersaring_bandstop, hann(4096), 2048, 8192, fs_target);
    [P_iir, f_iir] = pwelch(F.tersaring,          hann(4096), 2048, 8192, fs_target);
    dB2 = @(P) 10*log10(max(P, realmin));

    snr_fir = hitung_snr(P_fir, f_fir, snr_band_sinyal, snr_band_noise);
    snr_iir = hitung_snr(P_iir, f_iir, snr_band_sinyal, snr_band_noise);

    for panel = 1:2
        subplot(1, 2, panel); hold on
        plot(f_fir, dB2(P_fir), 'LineWidth', 1.4, 'Color', [0.80 0.40 0.10]);
        plot(f_iir, dB2(P_iir), 'LineWidth', 1.4, 'Color', [0.10 0.35 0.65]);
        xline(bs_lo,    ':',  'Color', [0.6 0.6 0.6]);
        xline(bs_hi,    ':',  'Color', [0.6 0.6 0.6]);
        xline(notch_f0, '--', sprintf('%.0f Hz', notch_f0), 'Color', [0.35 0.35 0.35], ...
              'LabelVerticalAlignment', 'bottom');
        grid on; box off
        xlabel('Frekuensi (Hz)'); ylabel('PSD (dB/Hz)');
        if panel == 1
            xlim([0 fs_target/2]);
            title('Seluruh pita', 'FontWeight', 'normal');
            legend({sprintf('FIR band-stop %.0f-%.0f Hz  (SNR %.1f dB)', bs_lo, bs_hi, snr_fir), ...
                    sprintf('IIR notch %.0f Hz  (SNR %.1f dB)', notch_f0, snr_iir)}, ...
                   'Location', 'southwest', 'Box', 'off');
        else
            xlim([40 fs_target/2]);
            title('Perbesaran 40 Hz - Nyquist: bentuk takik kedua metode', 'FontWeight', 'normal');
        end
    end
    sgtitle(sprintf(['%s - pembanding notch FIR band-stop vs IIR   ' ...
                     '(SNR = daya %.1f-%.1f Hz / daya %.0f-%.0f Hz)'], ...
                    F.nama, snr_band_sinyal(1), snr_band_sinyal(2), ...
                    snr_band_noise(1), snr_band_noise(2)), 'FontWeight', 'bold');

    fprintf('SNR pembanding notch (%s): FIR band-stop %.2f dB | IIR %.2f dB\n', ...
        F.nama, snr_fir, snr_iir);
end
