function [netTerbaik, epochGlobalAkhir, alasanBerhenti, riwayatTrainLoss, riwayatValLoss] = latih_dengan_patience_lintas_resume( ...
    net, XlatihCell, Ylatih, lossFcn, XvalidasiCell, Yvalidasi, ...
    initialLearnRate, momentum, miniBatchSize, ...
    folder_checkpoint, berkasState, validationPatience, maxEpochGlobal, ...
    epochGlobalAwal, bestValLossAwal, patienceAwal, berkasNetTerbaikAwal, ...
    riwayatTrainLossAwal, riwayatValLossAwal, opsiTambahan)
% Melatih satu jaringan dengan ValidationPatience yang BENAR-BENAR
% terlacak lintas panggilan/resume -- mengatasi keterbatasan bawaan
% MATLAB trainnet(): ValidationPatience dan OutputNetwork="best-validation-loss"
% adalah state yang HANYA hidup dalam SATU panggilan trainnet(), checkpoint
% cuma menyimpan bobot jaringan (net), bukan riwayat validasi/rekor
% terbaik. Kalau training dihentikan-lalu-dilanjutkan (checkpoint resume)
% memakai trainnet() biasa, hitungan patience DAN pelacakan model terbaik
% ikut reset ke nol di titik resume -- klaim "patience=N genuinely
% terpenuhi" jadi cuma benar untuk segmen terakhir yang tidak terputus,
% bukan keseluruhan riwayat training. Ditemukan 28 September 2026 saat
% lipatan 1 CTXSEG+Walther sudah dilanjutkan 2 kali dari checkpoint.
%
% Solusi: jalankan trainnet() SATU EPOCH per panggilan (bukan epoch
% besar sekaligus), lacak val loss/patience/model-terbaik secara MANUAL
% di variabel yang disimpan ke berkasState setelah TIAP epoch -- kalau
% proses mati di tengah jalan (macet, kehabisan memori, dsb.), resume
% berikutnya tinggal memuat berkasState untuk melanjutkan hitungan
% patience dan rekor terbaik dari titik yang PERSIS sama, bukan reset.
%
% Checkpoint DISIMPAN MANUAL (bukan lewat CheckpointPath bawaan MATLAB) --
% nama berkas otomatis MATLAB (net_checkpoint__<iterasi>__<waktu>.mat)
% tidak bisa dikustomisasi, dan karena tiap panggilan trainnet() di sini
% cuma 1 epoch, nomor iterasinya SELALU sama tiap checkpoint (bukan lagi
% unik/menaik) -- sempat memicu bug salah pilih checkpoint TERLAMA saat
% resume (29 September 2026). Nama manual di sini (`checkpoint_epoch<N>.mat`)
% pakai nomor epoch GLOBAL asli, unik dan menaik, jadi pemilihan checkpoint
% terbaru tinggal ambil angka terbesar -- tidak perlu lagi akal-akalan
% urutan nama berkas.
%
% AMAN untuk optimizer SGD momentum=0 (dipakai replika Walther) --
% TIDAK ada buffer momentum yang hilang antar panggilan trainnet()
% terpisah, beda dengan Adam yang buffer trailing average-nya memang
% tidak tersimpan di checkpoint (pernah jadi alasan pendekatan serupa
% dibatalkan untuk arsitektur lain, docs/rencana-tcn.md Bagian B15
% Tahap 3 -- Opsi B). Kalau nanti dipakai untuk optimizer ber-momentum,
% keterbatasan yang sama itu berlaku lagi dan perlu dipertimbangkan ulang.
%
% Argumen:
%   net, XlatihCell, Ylatih, lossFcn, XvalidasiCell, Yvalidasi -- sama
%     seperti argumen trainnet() biasa.
%   initialLearnRate, momentum, miniBatchSize -- hyperparameter SGDM dasar,
%     dipakai membangun trainingOptions() 1-epoch tiap panggilan di dalam.
%     Shuffle bawaan "never" (mengikuti skema pengelompokan-per-panjang
%     CTXSEG, lihat latih_ctxseg_walther_1lipatan.m; dapat ditimpa lewat
%     opsiTambahan), ExecutionEnvironment SELALU "cpu" -- tidak
%     diparameterkan karena proyek ini tidak pernah memakai nilai lain.
%   folder_checkpoint -- folder checkpoint PER EPOCH (net biasa, untuk
%     melanjutkan optimisasi -- BUKAN net terbaik).
%   berkasState -- path .mat penyimpan state lintas-resume (bestValLoss,
%     patienceSaatIni, epochGlobal, berkasNetTerbaik). Ditulis ulang
%     SETELAH TIAP epoch.
%   validationPatience, maxEpochGlobal -- kriteria berhenti, SAMA makna
%     dengan trainingOptions biasa tapi dievaluasi lintas-resume.
%   epochGlobalAwal, bestValLossAwal, patienceAwal, berkasNetTerbaikAwal --
%     state yang dibawa dari resume sebelumnya (isi 0/Inf/0/'' untuk
%     mulai dari nol).
%   opsiTambahan (opsional, struct): opsi yang menimpa bawaan trainingOptions di dalam --
%     field 'Shuffle' (bawaan "never") dan 'L2Regularization' (bawaan: tidak diatur, jadi
%     bawaan trainingOptions 1e-4). Tanpa argumen ini perilaku persis seperti sebelumnya.
%     Dipakai replika Walther fixed-length (window tumpang tindih, batch wajib diacak, L2 0).
%   riwayatTrainLossAwal, riwayatValLossAwal (opsional, default [] --
%     boleh diisi [] eksplisit maupun tidak diberikan sama sekali) --
%     riwayat loss per-epoch dari resume sebelumnya (vektor baris, indeks
%     ke-e = epoch global ke-e), supaya kurva loss tetap utuh lintas
%     training yang terputus-lanjut, bukan cuma segmen training terakhir.
%
% Keluaran:
%   netTerbaik -- jaringan dengan validation loss TERENDAH yang PERNAH
%     tercapai lintas SELURUH riwayat (bukan cuma segmen ini).
%   epochGlobalAkhir, alasanBerhenti -- untuk dicatat/dilaporkan.
%   riwayatTrainLoss -- training loss RATA-RATA per epoch (dirata-rata dari
%     loss per-iterasi/mini-batch dalam epoch itu, bukan nilai mentah --
%     menyamai cara bandingkan_hasil.m menggambar training loss varian
%     lain, supaya kurva bisa langsung dibandingkan apa adanya).
%   riwayatValLoss -- validation loss per epoch (satu titik per epoch,
%     karena ValidationFrequency=iterPerEpoch di trainingOptions di bawah).

if nargin < 18 || isempty(riwayatTrainLossAwal)
    riwayatTrainLossAwal = [];
end
if nargin < 19 || isempty(riwayatValLossAwal)
    riwayatValLossAwal = [];
end

net_lokal = net;
bestValLoss = bestValLossAwal;
patienceSaatIni = patienceAwal;
epochGlobal = epochGlobalAwal;
berkasNetTerbaik = berkasNetTerbaikAwal;
riwayatTrainLoss = riwayatTrainLossAwal;
riwayatValLoss = riwayatValLossAwal;

iterPerEpoch = ceil(numel(Ylatih) / miniBatchSize);

shuffleMode = "never";
argTambahan = {};
if nargin >= 20 && isstruct(opsiTambahan)
    if isfield(opsiTambahan, 'Shuffle')
        shuffleMode = opsiTambahan.Shuffle;
    end
    if isfield(opsiTambahan, 'L2Regularization')
        argTambahan = {"L2Regularization", opsiTambahan.L2Regularization};
    end
end

while true
    argOpts = {"InitialLearnRate", initialLearnRate, ...
        "Momentum", momentum, ...
        "MaxEpochs", 1, ...
        "MiniBatchSize", miniBatchSize, ...
        "Shuffle", shuffleMode, ...
        "ExecutionEnvironment", "cpu", ...
        "Verbose", true, ...
        "VerboseFrequency", iterPerEpoch, ...
        "Plots", "none", ...
        "ValidationData", {XvalidasiCell, Yvalidasi}, ...
        "ValidationFrequency", iterPerEpoch};
    opts1 = trainingOptions("sgdm", argOpts{:}, argTambahan{:});

    [net_lokal, info1] = trainnet(XlatihCell, Ylatih, net_lokal, lossFcn, opts1);
    epochGlobal = epochGlobal + 1;
    valLossEpochIni = info1.ValidationHistory.Loss(end);
    trainLossEpochIni = mean(info1.TrainingHistory.Loss);
    riwayatTrainLoss(end+1) = trainLossEpochIni; %#ok<AGROW>
    riwayatValLoss(end+1) = valLossEpochIni; %#ok<AGROW>

    % Checkpoint MANUAL tiap epoch (untuk melanjutkan optimisasi kalau
    % terputus) -- nama bersih & unik, lihat catatan di atas.
    net = net_lokal;
    save(fullfile(folder_checkpoint, sprintf('checkpoint_epoch%d.mat', epochGlobal)), 'net', '-v7.3');

    if valLossEpochIni < bestValLoss
        bestValLoss = valLossEpochIni;
        patienceSaatIni = 0;
        berkasNetTerbaik = fullfile(folder_checkpoint, sprintf('checkpoint_terbaik_epoch%d.mat', epochGlobal));
        save(berkasNetTerbaik, 'net', '-v7.3');
    else
        patienceSaatIni = patienceSaatIni + 1;
    end

    save(berkasState, 'bestValLoss', 'patienceSaatIni', 'epochGlobal', 'berkasNetTerbaik', ...
        'riwayatTrainLoss', 'riwayatValLoss', '-v7.3');
    fprintf('[patience lintas-resume] epoch global %d: valLoss=%.5f | terbaik=%.5f | tanpa-perbaikan=%d/%d\n', ...
        epochGlobal, valLossEpochIni, bestValLoss, patienceSaatIni, validationPatience);

    if patienceSaatIni >= validationPatience
        alasanBerhenti = 'patience_terpenuhi';
        break
    end
    if epochGlobal >= maxEpochGlobal
        alasanBerhenti = 'maxEpochGlobal_tercapai';
        break
    end
end

epochGlobalAkhir = epochGlobal;
Sbest = load(berkasNetTerbaik, 'net');
netTerbaik = Sbest.net;

end
