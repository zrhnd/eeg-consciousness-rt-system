function buat_data_latih(namaBerkasKeluaran)
% Membuat data latih model utama dari rekaman mentah 24 subjek (data/dataset/case1.mat sampai case24.mat).
% Urutan proses tiap subjek: prapemrosesan, segmentasi adaptif CTXSEG, pelabelan tiga zona BIS, dan
% normalisasi robust scaling per segmen.
%
% Sinyal mentah difilter dengan menganggap laju sampling 128 Hz tanpa resample.
%
% namaBerkasKeluaran (opsional, default 'segmented_ctxseg_alpha01_butter6_wsec8.mat'): nama berkas hasil
% di data/processed/. Berkas yang sudah ada tidak ditimpa.

if nargin < 1 || isempty(namaBerkasKeluaran)
    namaBerkasKeluaran = 'segmented_ctxseg_alpha01_butter6_wsec8.mat';
end

Fs          = 128;
JUMLAH_CASE = 24;

folder_kode = fileparts(mfilename('fullpath'));
folder_mentah = fullfile(folder_kode, '..', 'data', 'dataset');
jalurKeluaran = fullfile(folder_kode, '..', 'data', 'processed', namaBerkasKeluaran);
if isfile(jalurKeluaran)
    error('buat_data_latih:berkasSudahAda', ...
        'Berkas sudah ada dan tidak ditimpa: %s. Isi namaBerkasKeluaran dengan nama lain.', jalurKeluaran);
end

all_seg = [];
seg_cnt = 0;
case_summary = struct('case_id', {}, 'durasi_menit', {}, 'n_segmen', {}, 'waktu_ctxseg_detik', {});

for k = 1:JUMLAH_CASE
    nama_file = fullfile(folder_mentah, sprintf('case%d.mat', k));
    if ~isfile(nama_file)
        error('buat_data_latih:rekamanTidakAda', 'Berkas rekaman tidak ditemukan: %s', nama_file);
    end
    data    = load(nama_file);
    eeg_raw = double(data.EEG(:));
    bis_raw = double(data.bis(:));

    % 1. Prapemrosesan
    eeg_final = prapemrosesan_data_latih(eeg_raw, Fs);

    % 2. Segmentasi adaptif CTXSEG
    t0 = tic;
    seg_info = segmentasi_data_latih(eeg_final, Fs);
    t_seg = toc(t0);

    % 3. Pelabelan tiap segmen
    labelSegmen = pelabelan_data_latih(bis_raw, numel(eeg_raw), seg_info);

    n_seg = numel(seg_info);
    case_summary(end+1) = struct('case_id', k, 'durasi_menit', numel(eeg_raw) / Fs / 60, ...
        'n_segmen', n_seg, 'waktu_ctxseg_detik', t_seg); %#ok<AGROW>
    fprintf('case%-2d : %d segmen (%.1f detik)\n', k, n_seg, t_seg);

    % 4. Normalisasi tiap segmen, panjang asli dipertahankan
    for i = 1:n_seg
        i1 = seg_info(i).start;
        i2 = seg_info(i).stop;
        eeg_seg = eeg_final(i1:i2);
        eeg_scaled = normalisasi_segmen(eeg_seg);

        seg_cnt = seg_cnt + 1;
        all_seg(seg_cnt).case_id    = k; %#ok<AGROW>
        all_seg(seg_cnt).seg_idx    = i;
        all_seg(seg_cnt).eeg_seg    = eeg_seg(:);      % hasil prapemrosesan
        all_seg(seg_cnt).eeg_scaled = eeg_scaled(:);   % hasil normalisasi, masukan model
        all_seg(seg_cnt).len_detik  = length(eeg_seg) / Fs;
        all_seg(seg_cnt).label      = labelSegmen(i);
        all_seg(seg_cnt).start      = i1;
        all_seg(seg_cnt).stop       = i2;
    end
end

labelAll = [all_seg.label];
fprintf('Total segmen: %d | Sadar: %d | Tidak Sadar: %d | transisi atau sentinel: %d\n', ...
    seg_cnt, sum(labelAll == 1), sum(labelAll == 0), sum(labelAll == -1));

% Parameter ikut disimpan sebagai keterangan berkas (nilainya sama dengan di tiap fungsi proses)
ALPHA = 0.1;
W = 8 * Fs;
S = 1;
BIS_BAWAH = 65;
BIS_ATAS = 85;
folder_keluaran = fileparts(jalurKeluaran);
if ~isfolder(folder_keluaran)
    mkdir(folder_keluaran);
end
save(jalurKeluaran, 'all_seg', 'case_summary', 'ALPHA', 'W', 'S', 'Fs', 'BIS_BAWAH', 'BIS_ATAS', '-v7.3');
fprintf('Tersimpan: %s\n', jalurKeluaran);

end
