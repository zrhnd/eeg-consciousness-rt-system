function latih_ctxseg_walther_1lipatan(idxUji, maxEpoch, validationPatience, namaBerkasData)
% Latih dan uji model TCN (hyperparameter kolom Seizure Tabel 3 Walther et al., 2023) pada data segmen
% adaptif CTXSEG, untuk satu lipatan pada 5-fold cross validation berbasis subjek.
%
% Arsitektur: 1 blok TCN dengan dilatasi 1, 2, 4, 8, 16; 64 filter; dropout 0,4. Optimizer SGD tanpa
% momentum, learning rate 0,1, ukuran mini-batch 64, cross entropy berbobot kelas.
%
% Hanya kelompok panjang segmen yang beranggota minimal 64 dan memuat kedua kelas yang dipakai. Data
% latih tiap kelompok dipangkas ke kelipatan 64, dan validasi memakai kelompok panjang terbanyak.
%
% Checkpoint disimpan tiap epoch. Memanggil lagi dengan idxUji yang sama melanjutkan pelatihan,
% termasuk hitungan patience dan loss validasi terbaik (latih_dengan_patience_lintas_resume.m).
% Hasil disimpan di tcn/hasil/. Hasil lipatan yang sudah ada pada folder itu dapat tertimpa.
%
% Metrik uji dihitung oleh evaluasi_lipatan.m pada folder yang sama.
%
% idxUji             : indeks lipatan uji (1-5).
% maxEpoch           : opsional, batas epoch lintas resume (bawaan 100000, sehingga pelatihan berhenti
%                      berdasarkan patience).
% validationPatience : opsional (bawaan 50).
% namaBerkasData     : opsional (bawaan 'segmented_ctxseg_alpha01_butter6_wsec8.mat').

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
F = 3;               % TIDAK disebutkan eksplisit di paper -- diasumsikan f proyek ini
C = 64;               % hidden size
DROPOUT = 0.4;
MINI_BATCH_SIZE = 64;
AMBANG_ANGGOTA_AMAN = MINI_BATCH_SIZE;   % = MiniBatchSize, sama prinsipnya dengan latih_ctxseg_1lipatan.m
LEARNING_RATE = 0.1;
MOMENTUM = 0;         % paper: momentum tidak dipakai untuk dataset Seizure
MAX_EPOCH = maxEpoch;
VALIDATION_PATIENCE = validationPatience;

%% ---- Muat data segmen CTXSEG ----
folder_kode = fileparts(mfilename('fullpath'));
addpath(folder_kode);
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

%% ---- Pembagian 5 lipatan subjek -- PERSIS sama dengan latih_1lipatan.m ----
lipatan = {
    ["case12" "case7" "case23" "case9" "case22"]
    ["case15" "case20" "case6" "case13" "case4"]
    ["case11" "case3" "case16" "case24" "case5"]
    ["case8" "case17" "case19" "case14" "case2"]
    ["case1" "case21" "case18" "case10"]
};

idxValidasiLipatan = mod(idxUji, 5) + 1;
idxLatihLipatan = setdiff(1:5, [idxUji idxValidasiLipatan]);

subjekUji = lipatan{idxUji};
subjekValidasi = lipatan{idxValidasiLipatan};
subjekLatih = [lipatan{idxLatihLipatan}];

caseIdAngka = @(s) str2double(erase(s, "case"));
subjekUjiAngka = arrayfun(caseIdAngka, subjekUji);
subjekValidasiAngka = arrayfun(caseIdAngka, subjekValidasi);
subjekLatihAngka = arrayfun(caseIdAngka, subjekLatih);

caseAman = caseAll(idxAman);
maskUji = ismember(caseAman, subjekUjiAngka);
maskValidasi = ismember(caseAman, subjekValidasiAngka);
maskLatih = ismember(caseAman, subjekLatihAngka);

idxUjiFinal = idxAman(maskUji);
idxValidasiFinal = idxAman(maskValidasi);
idxLatihFinal = idxAman(maskLatih);

fprintf('\n=== Lipatan %d: uji=%s | validasi=%s | latih %d subjek ===\n', ...
    idxUji, strjoin(subjekUji, ','), strjoin(subjekValidasi, ','), numel(subjekLatih));
fprintf('Jumlah segmen -- latih: %d, validasi: %d, uji: %d\n', ...
    numel(idxLatihFinal), numel(idxValidasiFinal), numel(idxUjiFinal));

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

%% ---- Bangun XCell/Y untuk latih, validasi, uji ----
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

XujiCell = arrayfun(@(i) single(all_seg(i).eeg_scaled(:)), idxUjiFinal, 'UniformOutput', false)';
yuji = [all_seg(idxUjiFinal).label]';
Yuji = categorical(yuji, [0 1], ["TidakSadar" "Sadar"]);
caseUji = caseAll(idxUjiFinal);

%% ---- Bobot kelas dari himpunan LATIH (setelah pemangkasan) ----
n0 = sum(ylatih == 0); n1 = sum(ylatih == 1);
bobotKelas = [numel(ylatih) / (2 * n0); numel(ylatih) / (2 * n1)];
lossFcn = @(Yp, Yt) crossentropy(Yp, Yt, bobotKelas, WeightsFormat="C");

panjangMin = min(cellfun(@numel, XlatihCell));

% Folder hasil + checkpoint ditentukan SEBELUM trainingOptions -- MATLAB
% mensyaratkan CheckpointPath sudah ada sebagai folder saat trainnet
% dipanggil.
[~, tagData] = fileparts(namaBerkasData);
sufiksData = erase(tagData, 'segmented_ctxseg_alpha01');
folder_hasil = fullfile(folder_kode, 'hasil', ['walther-replika' sufiksData]);
if ~exist(folder_hasil, 'dir')
    mkdir(folder_hasil);
end
folder_checkpoint = fullfile(folder_hasil, sprintf('checkpoint_lipatan%d', idxUji));
if ~exist(folder_checkpoint, 'dir')
    mkdir(folder_checkpoint);
end
berkasState = fullfile(folder_hasil, sprintf('state_patience_lipatan%d.mat', idxUji));
% Checkpoint tiap 1 epoch + pelacakan patience/model-terbaik LINTAS-RESUME
% manual (bukan mengandalkan ValidationPatience/OutputNetwork bawaan
% trainingOptions, yang cuma hidup dalam SATU panggilan trainnet() --
% ditemukan 28 September 2026 setelah lipatan 1 dilanjutkan 2 kali dari
% checkpoint dan hitungan patience-nya ikut reset tiap resume, membuat
% klaim "patience=50 genuinely terpenuhi" cuma benar untuk segmen
% terakhir, bukan keseluruhan riwayat. Lihat
% latih_dengan_patience_lintas_resume.m untuk mekanisme lengkapnya.
%
% AUTO-DETEKSI RESUME (28 September 2026): kalau checkpoint DAN berkas
% state dari panggilan sebelumnya masih ada, lanjutkan dari situ --
% BUKAN mulai dari jaringan baru. Ini menyatukan fresh-start dan resume
% jadi SATU skrip (lanjutkan_ctxseg_walther_1lipatan.m yang terpisah
% sebelumnya rawan bug "folder checkpoint mana yang benar" tiap kali
% dilanjutkan lebih dari sekali -- lihat riwayat insiden hari yang sama).
% berkasState adalah sumber kebenaran TUNGGAL untuk nomor epoch terakhir
% -- nama checkpoint (checkpoint_epoch<N>.mat) dibangun LANGSUNG dari
% epochGlobal yang tersimpan di situ, bukan menebak dari isi folder
% (menghindari kelas bug "checkpoint mana yang terbaru" yang sempat
% muncul 29 September 2026 saat masih memakai nama otomatis MATLAB).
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
    % Kompatibilitas mundur: berkasState dari training SEBELUM riwayat
    % loss ditambahkan (30 September 2026) tidak punya kedua field ini --
    % mulai riwayat kosong daripada gagal memuat, epoch-epoch lama yang
    % tidak tercatat tetap hilang (tidak bisa dipulihkan retroaktif).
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
[netTerlatih, epochGlobalAkhir, alasanBerhenti, riwayatTrainLoss, riwayatValLoss] = latih_dengan_patience_lintas_resume( ...
    net, XlatihCell, Ylatih, lossFcn, XvalidasiCell, Yvalidasi, ...
    LEARNING_RATE, MOMENTUM, MINI_BATCH_SIZE, ...
    folder_checkpoint, berkasState, VALIDATION_PATIENCE, MAX_EPOCH, ...
    epochGlobalAwal, bestValLossAwal, patienceAwal, berkasNetTerbaikAwal, ...
    riwayatTrainLossAwal, riwayatValLossAwal);
waktuLatih = toc(t0);
fprintf('Selesai dalam %.1f menit (%d epoch, berhenti: %s).\n', waktuLatih/60, epochGlobalAkhir, alasanBerhenti);

%% ---- Evaluasi uji: PER KELOMPOK PANJANG terpisah (hindari campur batch) ----
lensUji = cellfun(@numel, XujiCell);
panjangUjiUnik = unique(lensUji);
predUji = categorical(strings(numel(XujiCell),1), categories(Yuji));
for p = panjangUjiUnik'
    idxP = find(lensUji == p);
    skorP = minibatchpredict(netTerlatih, XujiCell(idxP), MiniBatchSize=numel(idxP));
    predUji(idxP) = scores2label(skorP, categories(Yuji));
end

metrik = evaluasi_lipatan(Yuji, predUji);
fprintf('\nLipatan %d selesai: accuracy=%.3f balanced_acc=%.3f F1_Sadar=%.3f\n', ...
    idxUji, metrik.accuracy, metrik.balanced_accuracy, metrik.f1(2));

%% ---- Simpan ----
simpan_path = fullfile(folder_hasil, sprintf('lipatan%d.mat', idxUji));
save(simpan_path, 'netTerlatih', 'epochGlobalAkhir', 'alasanBerhenti', 'metrik', 'predUji', 'Yuji', 'caseUji', ...
    'subjekUji', 'subjekValidasi', 'subjekLatih', 'waktuLatih', 'maxEpoch', 'validationPatience', ...
    'AMBANG_ANGGOTA_AMAN', 'MINI_BATCH_SIZE', 'panjangValidasiTerbanyak', 'namaBerkasData', ...
    'riwayatTrainLoss', 'riwayatValLoss', '-v7.3');
fprintf('Tersimpan: %s\n', simpan_path);

end
