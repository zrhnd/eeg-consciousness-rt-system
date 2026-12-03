%% MAIN_PELATIHAN  Jalur pelatihan sampai data siap TCN.
%  Pembacaan dataset -> pra-pemrosesan -> pelabelan BIS -> segmentasi CTXSEG
%  (pemilihan alpha) -> pelabelan segmen + normalisasi robust -> simpan.
%  Seluruh fungsi yang dipanggil berada di folder yang sama dengan skrip ini.
%  Keluaran: ..\hasil\segmented_ctxseg.mat (masukan pelatihan model TCN)
clc; clear; close all;

FOLDER_INI   = fileparts(mfilename('fullpath'));
addpath(FOLDER_INI);
FOLDER_DATA  = fullfile(FOLDER_INI, '..', 'data', 'dataset');
FOLDER_HASIL = fullfile(FOLDER_INI, '..', 'hasil');

%% ==================== KONFIGURASI ====================
Fs          = 128;                 % frekuensi sampling dataset (Hz)
JUMLAH_CASE = 24;
BIS_BAWAH   = 65;                  % BIS < 65  -> Tidak Sadar
BIS_ATAS    = 85;                  % BIS > 85  -> Sadar
W_SEC_LIST  = [8 0.5];             % lebar jendela yang dievaluasi (detik)
W_SEC       = 8;                   % lebar jendela untuk data latih TCN (detik)
W           = W_SEC * Fs;          % 1.024 sampel
S           = 1;                   % pergeseran jendela uji (sampel)
ALPHA_LIST  = [0.15 0.10 0.05 0.025 0.01 0.001];
N_TOLERANSI = round(1.0 * Fs);     % toleransi Similarity (1 detik)

%% ========== 1. PEMBACAAN DATASET, PRA-PEMROSESAN, PELABELAN ==========
fprintf('1. Pembacaan dataset, pra-pemrosesan, dan pelabelan BIS\n');
results = struct('valid', {}, 'case_id', {}, 'eeg_final', {}, 'bis', {}, ...
                 'label', {}, 'boundaries', {}, 'seg_info', {});
for k = 1:JUMLAH_CASE
    if ~isfile(fullfile(FOLDER_DATA, sprintf('case%d.mat', k)))
        results(k).valid = false;
        continue
    end
    [eegMentah, bis] = baca_dataset(FOLDER_DATA, k);
    results(k).valid     = true;
    results(k).case_id   = k;
    results(k).eeg_final = pra_pemrosesan(eegMentah, Fs);
    results(k).bis       = bis;
    results(k).label     = pelabelan_bis(bis, BIS_BAWAH, BIS_ATAS);
    fprintf('   case%-2d  %5.1f menit\n', k, numel(eegMentah) / Fs / 60);
end
% Gambar hasil langkah 1
gambar_pembacaan_dataset(FOLDER_DATA, 1);
gambar_ringkasan_dataset(FOLDER_DATA, JUMLAH_CASE);
gambar_detik_pertama(FOLDER_DATA, 1);
gambar_pra_pemrosesan(FOLDER_DATA, 1);

%% ========== 2. SEGMENTASI CTXSEG UNTUK SETIAP w DAN KANDIDAT ALPHA ==========
nW         = numel(W_SEC_LIST);
nAlpha     = numel(ALPHA_LIST);
infoAlpha  = cell(nAlpha, JUMLAH_CASE);     % segmen tiap alpha dan case (w data latih)
batasAlpha = cell(nAlpha, JUMLAH_CASE);     % posisi batas tiap alpha dan case (w data latih)
res_alpha  = struct();                      % res_alpha(iw, a): hasil per w dan alpha
for iw = 1:nW
    wSampel = round(W_SEC_LIST(iw) * Fs);
    fprintf('\n2. Segmentasi CTXSEG (w = %g s = %d sampel, s = %d)\n', W_SEC_LIST(iw), wSampel, S);
    for a = 1:nAlpha
        alpha  = ALPHA_LIST(a);
        metrik = zeros(0, 3);               % [delay sensitivity similarity]
        labelSeg = [];  panjangSeg = [];
        for k = 1:JUMLAH_CASE
            if ~results(k).valid, continue; end
            eeg   = results(k).eeg_final(:).';
            label = results(k).label(:).';

            [batas, infoSegmen] = ctxseg(eeg, wSampel, S, alpha);
            if W_SEC_LIST(iw) == W_SEC
                infoAlpha{a, k}  = infoSegmen;
                batasAlpha{a, k} = find(batas);
            end

            % Batas acuan = setiap perubahan label BIS per sampel
            batasAcuan = find(diff(label) ~= 0);
            m = evaluasi_batas(batasAcuan, find(batas), numel(eeg), Fs, N_TOLERANSI);
            metrik(end+1, :) = [m.delay m.sensitivity m.similarity]; %#ok<SAGROW>

            labelCase = zeros(1, numel(infoSegmen));
            for i = 1:numel(infoSegmen)
                labelCase(i) = label_segmen(label(infoSegmen(i).start:infoSegmen(i).stop));
            end
            labelSeg   = [labelSeg, labelCase]; %#ok<AGROW>
            panjangSeg = [panjangSeg, [infoSegmen.length] / Fs]; %#ok<AGROW>
        end

        res_alpha(iw, a).w_sec       = W_SEC_LIST(iw);
        res_alpha(iw, a).alpha       = alpha;
        res_alpha(iw, a).total_seg   = numel(labelSeg);
        res_alpha(iw, a).n_sadar     = sum(labelSeg == 1);
        res_alpha(iw, a).n_tidak     = sum(labelSeg == 0);
        res_alpha(iw, a).n_transisi  = sum(labelSeg == -1);
        res_alpha(iw, a).n_valid     = sum(labelSeg ~= -1);
        res_alpha(iw, a).seg_lengths = panjangSeg;
        res_alpha(iw, a).med_length  = median(panjangSeg);
        res_alpha(iw, a).std_length  = std(panjangSeg);
        res_alpha(iw, a).delay_mean  = mean(metrik(:, 1));
        res_alpha(iw, a).sens_mean   = mean(metrik(:, 2));
        res_alpha(iw, a).sim_mean    = mean(metrik(:, 3));
    end
end

%% ========== 3. PERBANDINGAN DAN PEMILIHAN ALPHA ==========
% Tabel perbandingan: w, alpha, Delay, Sensitivity, Similarity (rata-rata 24 case)
r = res_alpha.';                            % urut: semua alpha w = 8 s, lalu w = 0,5 s
tabelAlpha = table([r.w_sec]', [r.alpha]', [r.delay_mean]', [r.sens_mean]', [r.sim_mean]', ...
    'VariableNames', {'w_detik', 'alpha', 'Delay', 'Sensitivity', 'Similarity'});
fprintf('\n3. Perbandingan kandidat alpha\n');
disp(tabelAlpha)
% Alpha untuk data latih: Delay terendah pada w = W_SEC
r8 = res_alpha(W_SEC_LIST == W_SEC, :);
[~, iTerbaik] = min([r8.delay_mean]);
ALPHA = ALPHA_LIST(iTerbaik);
fprintf('   Alpha terpilih untuk data latih (w = %g s) = %.3f\n', W_SEC, ALPHA);
% Gambar hasil langkah 2 dan 3
gambar_ctxseg(FOLDER_DATA, 1);
gambar_metrik_alpha(tabelAlpha);

%% ========== 4. PELABELAN SEGMEN DAN NORMALISASI ROBUST SCALING ==========
fprintf('\n4. Pelabelan segmen dan normalisasi (alpha = %.3f)\n', ALPHA);
all_segments = [];
for k = 1:JUMLAH_CASE
    if ~results(k).valid, continue; end
    infoSegmen = infoAlpha{iTerbaik, k};
    eeg = results(k).eeg_final(:).';

    results(k).seg_info   = infoSegmen;
    results(k).boundaries = false(1, numel(eeg));
    results(k).boundaries(batasAlpha{iTerbaik, k}) = true;

    all_segments = [all_segments, bentuk_segmen(eeg, results(k).bis(:).', ...
        results(k).label(:).', infoSegmen, W, Fs, k)]; %#ok<AGROW>
end

% Gambar hasil langkah 4
gambar_label_segmen(FOLDER_DATA, 1);
gambar_normalisasi(FOLDER_DATA, 1);

% Segmen transisi (label -1) tidak dipakai untuk pelatihan
seg_valid = all_segments([all_segments.label] ~= -1);
X        = [seg_valid.eeg_win].';               % [jumlah segmen x W]
y        = [seg_valid.label].';
case_ids = [seg_valid.case_id].';
fprintf('   Segmen valid = %d (Sadar %d, Tidak Sadar %d)\n', ...
    numel(y), sum(y == 1), sum(y == 0));

%% ========== 5. SIMPAN ==========
if ~isfolder(FOLDER_HASIL), mkdir(FOLDER_HASIL); end
berkasHasil = fullfile(FOLDER_HASIL, 'segmented_ctxseg.mat');
save(berkasHasil, 'X', 'y', 'case_ids', 'all_segments', 'seg_valid', ...
     'results', 'res_alpha', 'tabelAlpha', 'W', 'S', 'ALPHA', 'ALPHA_LIST', ...
     'W_SEC', 'W_SEC_LIST', 'Fs', '-v7.3');
fprintf('\n5. Tersimpan: %s\n', berkasHasil);
