% HITUNG_METRIK_ALPHA  Metrik akurasi, stabilitas, dan latensi setiap alpha
% dari hasil_alpha.csv (keluaran uji_alpha.m).
folderUji = fileparts(mfilename('fullpath'));
H = readtable(fullfile(folderUji, 'hasil_alpha.csv'));
D = daftar_data_uji();
ALPHA = unique(H.alpha, 'stable');
M = table(); P = table();
for a = 1:numel(ALPHA)
    Ha = H(H.alpha == ALPHA(a), :);
    TP = sum(Ha.sadar == 1 & Ha.aktual == 1);  TN = sum(Ha.sadar == 0 & Ha.aktual == 0);
    FP = sum(Ha.sadar == 1 & Ha.aktual == 0);  FN = sum(Ha.sadar == 0 & Ha.aktual == 1);
    akurasi = (TP + TN) / (TP + TN + FP + FN);
    presisi = TP / (TP + FP);  recall = TP / (TP + FN);  spesifisitas = TN / (TN + FP);
    f1 = 2 * presisi * recall / (presisi + recall);  fpr = FP / (FP + TN);
    nPindah = zeros(numel(D), 1); nData = zeros(numel(D), 1);
    for k = 1:numel(D)
        y = Ha.sadar(Ha.data == k);
        nData(k) = numel(y);
        nPindah(k) = sum(diff(y) ~= 0);
        benar = mean(y == Ha.aktual(find(Ha.data == k, 1)));
        P = [P; table(ALPHA(a), {D(k).nama}, nData(k), 100 * benar, nPindah(k), ...
            'VariableNames', {'alpha', 'data', 'n', 'benar_persen', 'pindah'})]; %#ok<AGROW>
    end
    menit = [D.durasi]' / 60;
    M = [M; table(ALPHA(a), height(Ha), TP, TN, FP, FN, 100 * akurasi, 100 * presisi, ...
        100 * recall, 100 * spesifisitas, 100 * f1, 100 * fpr, ...
        mean(nPindah ./ menit), 100 * mean(1 - nPindah ./ (nData - 1)), median(Ha.panjang_s), ...
        mean(Ha.pra_ms), mean(Ha.seg_ms), mean(Ha.tcn_ms), mean(Ha.e2e_ms), median(Ha.e2e_ms), ...
        100 * mean(Ha.e2e_ms <= 250), ...
        'VariableNames', {'alpha', 'n', 'TP', 'TN', 'FP', 'FN', 'akurasi', 'presisi', 'recall', ...
        'spesifisitas', 'f1', 'fpr', 'pindah_per_menit', 'konsistensi', 'median_segmen_s', ...
        'pra_ms', 'seg_ms', 'tcn_ms', 'e2e_ms', 'median_e2e_ms', 'e2e_250_persen'})]; %#ok<AGROW>
end
disp(P); disp(M);
writetable(P, fullfile(folderUji, 'metrik_alpha_per_data.csv'));
writetable(M, fullfile(folderUji, 'metrik_alpha.csv'));
