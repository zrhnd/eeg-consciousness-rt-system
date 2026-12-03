function latih_model_final_ctxseg_walther_wsec8(namaBerkasData)
% Model FINAL CTXSEG W_SEC=8 + Walther (data IIR butter6, tanpa resample secara bawaan): SELURUH 24 subjek
% sebagai data latih, tanpa validasi maupun uji. Epoch target diambil OTOMATIS dari hasil
% latih_kalibrasi_ctxseg_walther_wsec8.m (epochTerbaik di hasil/ctxseg/walther-replika<sufiks data>/kalibrasi/model.mat);
% pelatihan berhenti TEPAT di epoch itu. Turunan dari versi W_SEC=5 yang diarsipkan, dengan data bawaan W_SEC=8
% dan folder hasil diturunkan dari nama berkas data (tidak bercampur dengan hasil lain).
%
% Checkpoint tiap epoch dan resume otomatis (tanpa patience: tidak ada validasi). Model ini BUKAN final mutlak:
% disiapkan untuk uji GUI kolaborator, dan penyesuaian lanjutan tetap mungkin. Ambang keputusan model final
% disetel terpisah (dari gabungan 5 lipatan), bukan 0,5.
%
% namaBerkasData (opsional, default 'segmented_ctxseg_alpha01_butter6_wsec8.mat').

if nargin < 1 || isempty(namaBerkasData)
    namaBerkasData = 'segmented_ctxseg_alpha01_butter6_wsec8.mat';
end

%% ---- Konfigurasi (SAMA seperti latih_kalibrasi_ctxseg_walther.m) ----
F = 3;
C = 64;
DROPOUT = 0.4;
MINI_BATCH_SIZE = 64;
AMBANG_ANGGOTA_AMAN = MINI_BATCH_SIZE;
LEARNING_RATE = 0.1;
MOMENTUM = 0;

%% ---- Muat epoch target dari hasil kalibrasi (WAJIB sudah ada) ----
folder_kode = fileparts(mfilename('fullpath'));
[~, tagData] = fileparts(namaBerkasData);
sufiksData = erase(tagData, 'segmented_ctxseg_alpha01');
folderRoot = fullfile(folder_kode, 'hasil', ['walther-replika' sufiksData]);
folder_kalibrasi = fullfile(folderRoot, 'kalibrasi');
berkasKalibrasi = fullfile(folder_kalibrasi, 'model.mat');
if ~isfile(berkasKalibrasi)
    error('latih_model_final_ctxseg_walther_wsec8:kalibrasiWajib', ...
        ['Hasil kalibrasi belum ada -- jalankan latih_kalibrasi_ctxseg_walther_wsec8.m ' ...
         'dulu. Dicari di: %s'], berkasKalibrasi);
end
Skal = load(berkasKalibrasi, 'epochTerbaik');
MAX_EPOCH = Skal.epochTerbaik;
fprintf('Epoch target (dari kalibrasi): %d\n', MAX_EPOCH);

%% ---- Muat data segmen CTXSEG ----
S = load(fullfile(folder_kode, '..', 'data', 'processed', namaBerkasData), 'all_seg');
all_seg = S.all_seg; clear S;

labelAll = [all_seg.label];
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

%% ---- SEMUA subjek jadi data latih (tidak ada validasi/uji) ----
lensLatih = lensSampel(ismember(idxValid, idxAman));
[lensLatihUrut, urutanIdx] = sort(lensLatih);
idxLatihUrut = idxAman(urutanIdx);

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
fprintf('Total segmen latih setelah dipangkas: %d (dibuang %d, %.2f%% dari seluruh segmen aman)\n', ...
    numel(idxLatihDipangkas), totalDibuang, 100*totalDibuang/numel(idxAman));

XlatihCell = arrayfun(@(i) single(all_seg(i).eeg_scaled(:)), idxLatihDipangkas, 'UniformOutput', false)';
ylatih = [all_seg(idxLatihDipangkas).label]';
Ylatih = categorical(ylatih, [0 1], ["TidakSadar" "Sadar"]);

%% ---- Bobot kelas ----
n0 = sum(ylatih == 0); n1 = sum(ylatih == 1);
bobotKelas = [numel(ylatih) / (2 * n0); numel(ylatih) / (2 * n1)];
lossFcn = @(Yp, Yt) crossentropy(Yp, Yt, bobotKelas, WeightsFormat="C");

panjangMin = min(cellfun(@numel, XlatihCell));

%% ---- Folder hasil + checkpoint (terpisah dari kalibrasi dan 5-fold) ----
folder_hasil = fullfile(folderRoot, 'model_final');
if ~exist(folder_hasil, 'dir')
    mkdir(folder_hasil);
end
folder_checkpoint = fullfile(folder_hasil, 'checkpoint');
if ~exist(folder_checkpoint, 'dir')
    mkdir(folder_checkpoint);
end
berkasState = fullfile(folder_hasil, 'state_epoch.mat');

%% ---- Auto-deteksi resume (checkpoint tiap epoch, TANPA validasi/patience) ----
if isfile(berkasState)
    Sstate = load(berkasState, 'epochGlobal');
    berkasCheckpointTerbaru = fullfile(folder_checkpoint, sprintf('checkpoint_epoch%d.mat', Sstate.epochGlobal));
    Schk = load(berkasCheckpointTerbaru, 'net');
    net = Schk.net;
    fprintf('Melanjutkan dari checkpoint: %s\n', berkasCheckpointTerbaru);
    epochGlobalAwal = Sstate.epochGlobal;
else
    net = buat_tcn_seizure_replika(F, 1, C, DROPOUT, panjangMin);
    fprintf('Tidak ada checkpoint/state sebelumnya -- mulai dari jaringan baru.\n');
    epochGlobalAwal = 0;
end

if epochGlobalAwal >= MAX_EPOCH
    fprintf('Epoch target (%d) sudah tercapai dari checkpoint sebelumnya -- tidak ada yang perlu dilatih lagi.\n', MAX_EPOCH);
    netTerlatih = net;
    waktuLatih = 0;
else
    iterPerEpoch = ceil(numel(Ylatih) / MINI_BATCH_SIZE);
    epochGlobal = epochGlobalAwal;
    net_lokal = net;
    fprintf('\n=== Model Final CTXSEG+Walther: latih SEMUA 24 subjek (%d segmen), target epoch=%d (mulai dari %d) ===\n', ...
        numel(idxLatihDipangkas), MAX_EPOCH, epochGlobalAwal);
    t0 = tic;
    while epochGlobal < MAX_EPOCH
        opts1 = trainingOptions("sgdm", ...
            InitialLearnRate=LEARNING_RATE, ...
            Momentum=MOMENTUM, ...
            MaxEpochs=1, ...
            MiniBatchSize=MINI_BATCH_SIZE, ...
            Shuffle="never", ...
            ExecutionEnvironment="cpu", ...
            Verbose=true, ...
            VerboseFrequency=iterPerEpoch, ...
            Plots="none");
        net_lokal = trainnet(XlatihCell, Ylatih, net_lokal, lossFcn, opts1);
        epochGlobal = epochGlobal + 1;
        net = net_lokal;
        save(fullfile(folder_checkpoint, sprintf('checkpoint_epoch%d.mat', epochGlobal)), 'net', '-v7.3');
        save(berkasState, 'epochGlobal', '-v7.3');
        fprintf('[model final, tanpa validasi] epoch global %d/%d selesai\n', epochGlobal, MAX_EPOCH);
    end
    waktuLatih = toc(t0);
    netTerlatih = net;
end

fprintf('Model final selesai (%.1f menit)\n', waktuLatih / 60);

%% ---- Simpan ----
simpan_path = fullfile(folder_hasil, 'model_final.mat');
save(simpan_path, 'netTerlatih', 'waktuLatih', 'MAX_EPOCH', 'namaBerkasData', ...
    'AMBANG_ANGGOTA_AMAN', 'MINI_BATCH_SIZE', '-v7.3');
fprintf('Tersimpan: %s\n', simpan_path);

end
