function gambar_confusion_matrix(folderHasil)
% Hasil pengujian model utama pada data uji EEG-BIS (5-fold cross validation berbasis subjek):
% satu gambar berisi confusion matrix tiap iterasi (tiga di atas, dua di bawah) dan ringkasan metrik
% kelas Sadar pada Command Window.
%
% Data dibaca dari lipatan1.mat sampai lipatan5.mat yang disimpan latih_ctxseg_walther_1lipatan.m.
% Tidak ada pelatihan dan tidak ada berkas yang disimpan.
%
% folderHasil : opsional, bawaan tcn/hasil/walther-replika_butter6_wsec8.

if nargin < 1 || isempty(folderHasil)
    folderHasil = fullfile(fileparts(mfilename('fullpath')), 'hasil', 'walther-replika_butter6_wsec8');
end

fig = figure('Name', 'Confusion matrix model utama', 'Color', 'w', 'Position', [100 80 1200 760]);
nilai = zeros(5, 4);   % accuracy, balanced accuracy, precision Sadar, recall Sadar
f1 = zeros(5, 1);
for k = 1:5
    S = load(fullfile(folderHasil, sprintf('lipatan%d.mat', k)), 'Yuji', 'predUji');

    kolom = mod(k - 1, 3) + 1;
    baris = ceil(k / 3);
    geser = (baris == 2) / 6;                       % baris bawah (dua matriks) diratakan ke tengah
    posisi = [geser + (kolom - 1) / 3 + 0.01, 1 - baris / 2 + 0.02, 1 / 3 - 0.02, 0.46];
    panel = uipanel(fig, 'Position', posisi, 'BorderType', 'none', 'BackgroundColor', 'w');
    confusionchart(panel, S.Yuji, S.predUji, 'Title', sprintf('Confusion Matrix Iterasi %d', k), ...
        'FontSize', 12);

    m = evaluasi_lipatan(S.Yuji, S.predUji);
    iSadar = strcmp(string(m.kelas), "Sadar");
    assert(sum(iSadar) == 1, 'Kelas "Sadar" tidak ditemukan pada lipatan %d.', k);
    nilai(k, :) = [m.accuracy, m.balanced_accuracy, m.precision(iSadar), m.recall(iSadar)];
    f1(k) = m.f1(iSadar);
end

tabel = array2table([(1:5)' nilai f1], 'VariableNames', ...
    {'Iterasi', 'Accuracy', 'BalancedAccuracy', 'PrecisionSadar', 'RecallSadar', 'F1Sadar'});
disp(tabel);
rata = mean([nilai f1], 1);
fprintf('Rata-rata: accuracy %.3f | balanced accuracy %.3f | precision %.3f | recall %.3f | F1 %.3f\n', rata);
end
