function latih_kalibrasi_ctxseg_walther_wsec8(subjekValidasi, maxEpoch, validationPatience, namaBerkasData)
% Kalibrasi CTXSEG W_SEC=8 + Walther (data IIR butter6, tanpa resample secara bawaan): 22 subjek latih +
% 2 subjek validasi, TANPA data uji. Tujuannya menemukan epoch tempat validation loss terendah tercapai
% sebelum melatih model final dari seluruh 24 subjek (latih_model_final_ctxseg_walther_wsec8.m).
%
% Turunan dari versi W_SEC=5 yang tidak disertakan di repositori ini, dengan dua perbedaan:
% (1) data bawaan segmented_ctxseg_alpha01_butter6_wsec8.mat, dan (2) folder hasil diturunkan dari nama
% berkas data (hasil/ctxseg/walther-replika<sufiks data>/kalibrasi), sehingga tidak bercampur dengan
% hasil kalibrasi W_SEC=5 ataupun hasil 5-fold. Argumen namaBerkasData lain (mis. data FIR) otomatis
% memakai folder hasil sendiri.
%
% Catatan keterbatasan: epoch yang dihasilkan berasal dari SATU run kalibrasi dengan dua subjek validasi,
% dan hasil akhir model final bergantung padanya (tanpa early stopping); titik berhenti antar-run bisa
% sangat berbeda (110-406 epoch pada 15 run PyTorch, B22). Patience dilacak lintas-resume
% (latih_dengan_patience_lintas_resume.m), checkpoint tiap epoch, resume otomatis.
%
% subjekValidasi (opsional, default ["case6" "case16"]): sama dengan kalibrasi W_SEC=5.
% maxEpoch (opsional, default 100000), validationPatience (opsional, default 50).
% namaBerkasData (opsional, default 'segmented_ctxseg_alpha01_butter6_wsec8.mat').

if nargin < 1 || isempty(subjekValidasi)
    subjekValidasi = ["case6" "case16"];
end
if nargin < 2 || isempty(maxEpoch)
    maxEpoch = 100000;
end
if nargin < 3 || isempty(validationPatience)
    validationPatience = 50;
end
if nargin < 4 || isempty(namaBerkasData)
    namaBerkasData = 'segmented_ctxseg_alpha01_butter6_wsec8.mat';
end

%% ---- Konfigurasi (dari Tabel 3 Walther et al. 2023, dataset Seizure) ----
F = 3;
C = 64;
DROPOUT = 0.4;
MINI_BATCH_SIZE = 64;
AMBANG_ANGGOTA_AMAN = MINI_BATCH_SIZE;
LEARNING_RATE = 0.1;
MOMENTUM = 0;
MAX_EPOCH = maxEpoch;
VALIDATION_PATIENCE = validationPatience;

%% ---- Muat data segmen CTXSEG ----
folder_kode = fileparts(mfilename('fullpath'));
S = load(fullfile(folder_kode, '..', 'data', 'processed', namaBerkasData), 'all_seg');
all_seg = S.all_seg; clear S;

labelAll = [all_seg.label];
caseAll  = [all_seg.case_id];
idxValid = find(labelAll == 0 | labelAll == 1);
lensSampel = arrayfun(@(s) numel(s.eeg_scaled), all_seg(idxValid));

%% ---- Saring ke kelompok panjang "besar dan aman" ----
[panjangUnik, ~, idxGrup] = unique(lensSampel);
ukuranGrup = accumarray(idxGrup, 1);
n1Grup = accumarray(idxGrup, labelAll(idxValid)' == 1);
n0Grup = accumarray(idxGrup, labelAll(idxValid)' == 0);
grupAman = find(ukuranGrup >= AMBANG_ANGGOTA_AMAN & n1Grup >= 1 & n0Grup >= 1);
panjangAman = panjangUnik(grupAman);

maskAman = ismember(lensSampel, panjangAman);
idxAman = idxValid(maskAman);
fprintf('Kelompok panjang aman (>=%d anggota, kedua kelas ada): %d kelompok\n', AMBANG_ANGGOTA_AMAN, numel(grupAman));
fprintf('Segmen tercakup: %d dari %d valid (%.2f%%)\n', numel(idxAman), numel(idxValid), 100*numel(idxAman)/numel(idxValid));

%% ---- Pembagian latih/validasi (TIDAK ADA data uji sama sekali) ----
semuaSubjek = arrayfun(@(n) sprintf('case%d', n), 1:24, 'UniformOutput', false);
subjekLatih = setdiff(semuaSubjek, cellstr(subjekValidasi), 'stable');

caseIdAngka = @(s) str2double(erase(s, "case"));
subjekValidasiAngka = arrayfun(caseIdAngka, subjekValidasi);
subjekLatihAngka = arrayfun(caseIdAngka, subjekLatih);

caseAman = caseAll(idxAman);
maskValidasi = ismember(caseAman, subjekValidasiAngka);
maskLatih = ismember(caseAman, subjekLatihAngka);

idxValidasiFinal = idxAman(maskValidasi);
idxLatihFinal = idxAman(maskLatih);

fprintf('\n=== Kalibrasi CTXSEG+Walther: validasi=%s | latih %d subjek ===\n', ...
    strjoin(subjekValidasi, ','), numel(subjekLatih));
fprintf('Jumlah segmen -- latih: %d, validasi: %d\n', numel(idxLatihFinal), numel(idxValidasiFinal));

%% ---- Pangkas tiap kelompok panjang (di himpunan LATIH) ke kelipatan MiniBatchSize ----
lensLatih = lensSampel(ismember(idxValid, idxLatihFinal));
[lensLatihUrut, urutanIdx] = sort(lensLatih);
idxLatihUrut = idxLatihFinal(urutanIdx);

[panjangLatihUnik, batasGrup] = unique(lensLatihUrut, 'last');
batasAwal = [1; batasGrup(1:end-1)+1];
idxLatihDipangkas = [];
fprintf('\n--- Pemangkasan tiap kelompok ke kelipatan %d ---\n', MINI_BATCH_SIZE);
totalDibuang = 0;
for g = 1:numel(panjangLatihUnik)
    rentang = idxLatihUrut(batasAwal(g):batasGrup(g));
    ukuranAsli = numel(rentang);
    ukuranDipangkas = floor(ukuranAsli / MINI_BATCH_SIZE) * MINI_BATCH_SIZE;
    idxLatihDipangkas = [idxLatihDipangkas, rentang(1:ukuranDipangkas)]; %#ok<AGROW>
    totalDibuang = totalDibuang + (ukuranAsli - ukuranDipangkas);
end
fprintf('Total segmen latih setelah dipangkas: %d (dibuang %d, %.2f%% dari himpunan latih)\n', ...
    numel(idxLatihDipangkas), totalDibuang, 100*totalDibuang/numel(idxLatihFinal));

%% ---- Bangun XCell/Y untuk latih, validasi ----
XlatihCell = arrayfun(@(i) single(all_seg(i).eeg_scaled(:)), idxLatihDipangkas, 'UniformOutput', false)';
ylatih = [all_seg(idxLatihDipangkas).label]';
Ylatih = categorical(ylatih, [0 1], ["TidakSadar" "Sadar"]);

lensValidasi = lensSampel(ismember(idxValid, idxValidasiFinal));
panjangValidasiTerbanyak = mode(lensValidasi);
idxValidasiDipakai = idxValidasiFinal(lensValidasi == panjangValidasiTerbanyak);
fprintf('Validasi early stopping dibatasi ke panjang %d sampel (%.3f detik): %d dari %d segmen validasi\n', ...
    panjangValidasiTerbanyak, panjangValidasiTerbanyak/128, numel(idxValidasiDipakai), numel(idxValidasiFinal));

XvalidasiCell = arrayfun(@(i) single(all_seg(i).eeg_scaled(:)), idxValidasiDipakai, 'UniformOutput', false)';
yvalidasi = [all_seg(idxValidasiDipakai).label]';
Yvalidasi = categorical(yvalidasi, [0 1], ["TidakSadar" "Sadar"]);

%% ---- Bobot kelas dari himpunan LATIH (setelah pemangkasan) ----
n0 = sum(ylatih == 0); n1 = sum(ylatih == 1);
bobotKelas = [numel(ylatih) / (2 * n0); numel(ylatih) / (2 * n1)];
lossFcn = @(Yp, Yt) crossentropy(Yp, Yt, bobotKelas, WeightsFormat="C");

panjangMin = min(cellfun(@numel, XlatihCell));

%% ---- Folder hasil + checkpoint (terpisah dari hasil 5-fold Bagian B17) ----
[~, tagData] = fileparts(namaBerkasData);
sufiksData = erase(tagData, 'segmented_ctxseg_alpha01');
folderRoot = fullfile(folder_kode, 'hasil', ['walther-replika' sufiksData]);
folder_hasil = fullfile(folderRoot, 'kalibrasi');
if ~exist(folder_hasil, 'dir')
    mkdir(folder_hasil);
end
folder_checkpoint = fullfile(folder_hasil, 'checkpoint');
if ~exist(folder_checkpoint, 'dir')
    mkdir(folder_checkpoint);
end
berkasState = fullfile(folder_hasil, 'state_patience.mat');

%% ---- Auto-deteksi resume (IDENTIK latih_ctxseg_walther_1lipatan.m) ----
if isfile(berkasState)
    Sstate = load(berkasState, 'bestValLoss', 'patienceSaatIni', 'epochGlobal', 'berkasNetTerbaik', ...
        'riwayatTrainLoss', 'riwayatValLoss');
    berkasCheckpointTerbaru = fullfile(folder_checkpoint, sprintf('checkpoint_epoch%d.mat', Sstate.epochGlobal));
    Schk = load(berkasCheckpointTerbaru, 'net');
    net = Schk.net;
    fprintf('Melanjutkan dari checkpoint: %s\n', berkasCheckpointTerbaru);
    fprintf('State lintas-resume dimuat: epochGlobal=%d, bestValLoss=%.5f, patienceSaatIni=%d/%d\n', ...
        Sstate.epochGlobal, Sstate.bestValLoss, Sstate.patienceSaatIni, VALIDATION_PATIENCE);
    epochGlobalAwal = Sstate.epochGlobal;
    bestValLossAwal = Sstate.bestValLoss;
    patienceAwal = Sstate.patienceSaatIni;
    berkasNetTerbaikAwal = Sstate.berkasNetTerbaik;
    if isfield(Sstate, 'riwayatTrainLoss')
        riwayatTrainLossAwal = Sstate.riwayatTrainLoss;
    else
        riwayatTrainLossAwal = [];
    end
    if isfield(Sstate, 'riwayatValLoss')
        riwayatValLossAwal = Sstate.riwayatValLoss;
    else
        riwayatValLossAwal = [];
    end
else
    net = buat_tcn_seizure_replika(F, 1, C, DROPOUT, panjangMin);
    fprintf('Tidak ada checkpoint/state sebelumnya -- mulai dari jaringan baru.\n');
    epochGlobalAwal = 0;
    bestValLossAwal = Inf;
    patienceAwal = 0;
    berkasNetTerbaikAwal = '';
    riwayatTrainLossAwal = [];
    riwayatValLossAwal = [];
end

fprintf('\n--- Latih (Shuffle=never, data terurut per kelompok panjang) ---\n');
t0 = tic;
[netTerbaik, epochGlobalAkhir, alasanBerhenti, riwayatTrainLoss, riwayatValLoss] = latih_dengan_patience_lintas_resume( ...
    net, XlatihCell, Ylatih, lossFcn, XvalidasiCell, Yvalidasi, ...
    LEARNING_RATE, MOMENTUM, MINI_BATCH_SIZE, ...
    folder_checkpoint, berkasState, VALIDATION_PATIENCE, MAX_EPOCH, ...
    epochGlobalAwal, bestValLossAwal, patienceAwal, berkasNetTerbaikAwal, ...
    riwayatTrainLossAwal, riwayatValLossAwal);
waktuLatih = toc(t0);
fprintf('Selesai dalam %.1f menit (%d epoch, berhenti: %s).\n', waktuLatih/60, epochGlobalAkhir, alasanBerhenti);

%% ---- Epoch terbaik: diambil dari TITIK MINIMUM riwayatValLoss, bukan titik henti ----
% riwayatValLoss terindeks LANGSUNG oleh nomor epoch (indeks ke-e = epoch
% global ke-e, lihat latih_dengan_patience_lintas_resume.m) -- argmin-nya
% adalah epoch tempat validation loss TERENDAH tercapai, BEDA dari
% epochGlobalAkhir (titik training berhenti, validationPatience epoch
% SETELAH epoch terbaik). latih_model_final_ctxseg_walther.m harus pakai
% angka INI sebagai epoch target, bukan epochGlobalAkhir -- memakai
% epochGlobalAkhir akan melatih model final "patience epoch" lebih lama
% dari titik konvergensi sesungguhnya, mengulang overfitting yang sama
% seperti yang coba dihindari early stopping.
[valLossTerbaik, epochTerbaik] = min(riwayatValLoss);

fprintf('--> Pakai epoch %d ini sebagai maxEpoch untuk latih_model_final_ctxseg_walther.m\n', epochTerbaik);

%% ---- Simpan ----
simpan_path = fullfile(folder_hasil, 'model.mat');
save(simpan_path, 'netTerbaik', 'subjekValidasi', 'subjekLatih', 'waktuLatih', ...
    'epochGlobalAkhir', 'alasanBerhenti', 'epochTerbaik', 'valLossTerbaik', ...
    'riwayatTrainLoss', 'riwayatValLoss', 'maxEpoch', 'validationPatience', ...
    'AMBANG_ANGGOTA_AMAN', 'MINI_BATCH_SIZE', 'panjangValidasiTerbanyak', 'namaBerkasData', '-v7.3');
fprintf('Tersimpan: %s\n', simpan_path);

end
