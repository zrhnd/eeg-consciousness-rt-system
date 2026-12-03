% UJI_KOREKSI_NOISE  CTXSEG (alpha = 0,1, w = 0,5 detik) dan sliding window
% 8 detik, keduanya dengan TCN 8 detik, sebelum dan sesudah koreksi noise.
% Memakai hasil pemutaran ulang uji_segmentasi.m (metode 1 dan 2).
folderUji = fileparts(mfilename('fullpath'));
BATAS_S = 8;
nama = {'CTXSEG', 'Sliding window 8 s', 'CTXSEG + koreksi noise', 'Sliding window 8 s + koreksi noise'};
U = readtable(fullfile(folderUji, 'hasil_segmentasi.csv'));
T = readtable(fullfile(folderUji, 'hasil_transisi.csv'));
U = U(ismember(U.metode, [1 2]), :);  T = T(ismember(T.metode, [1 2]), :);
% versi dengan koreksi noise: metode 3 = CTXSEG, 4 = sliding window
[Uk, Tk] = deal(U, T);  Uk.metode = Uk.metode + 2;  Tk.metode = Tk.metode + 2;
Uk.koreksi = false(height(Uk), 1);  Tk.koreksi = false(height(Tk), 1);
for m = 3:4
    for k = unique(Uk.data)'
        i = Uk.metode == m & Uk.data == k;
        [Uk.sadar(i), Uk.koreksi(i)] = koreksi_noise(Uk.detik(i), Uk.sadar(i), BATAS_S);
    end
    for k = unique(Tk.data)'
        i = Tk.metode == m & Tk.data == k;
        [Tk.sadar(i), Tk.koreksi(i)] = koreksi_noise(Tk.detik(i), Tk.sadar(i), BATAS_S);
    end
end
U.koreksi = false(height(U), 1);  T.koreksi = false(height(T), 1);
U = [U; Uk];  T = [T; Tk];
writetable(U, fullfile(folderUji, 'hasil_koreksi_noise.csv'));
writetable(T, fullfile(folderUji, 'hasil_koreksi_noise_transisi.csv'));

M = table();
for m = 1:4
    Um = U(U.metode == m, :);  Tm = T(T.metode == m, :);
    TP = sum(Um.sadar == 1 & Um.aktual == 1);  TN = sum(Um.sadar == 0 & Um.aktual == 0);
    FP = sum(Um.sadar == 1 & Um.aktual == 0);  FN = sum(Um.sadar == 0 & Um.aktual == 1);
    presisi = TP / (TP + FP);  recall = TP / (TP + FN);
    [pU, nU] = hitung_pindah(Um);  [pT, nT] = hitung_pindah(Tm);
    deteksi = []; stabil = [];
    for k = unique(Tm.data)'
        Tq = Tm(Tm.data == k, :);
        for tr = [300 0; 600 1]'
            fase = Tq.detik >= tr(1) & Tq.detik < tr(1) + 300;
            benar = fase & Tq.sadar == tr(2);
            deteksi(end+1) = Tq.detik(find(benar, 1)) - tr(1); %#ok<SAGROW>
            iSalah = find(fase & Tq.sadar ~= tr(2), 1, 'last');
            if isempty(iSalah), iB = find(fase, 1); else, iB = find(fase & (1:height(Tq))' > iSalah, 1); end
            stabil(end+1) = Tq.detik(iB) - tr(1); %#ok<SAGROW>
        end
    end
    M = [M; table(nama(m), height(Um), TP, TN, FP, FN, 100 * (TP + TN) / height(Um), 100 * presisi, ...
        100 * recall, 100 * TN / (TN + FP), 100 * 2 * presisi * recall / (presisi + recall), ...
        100 * FP / (FP + TN), pU, pU / 60, 100 * (1 - pU / nU), sum(Um.koreksi), ...
        100 * mean(Tm.sadar == Tm.aktual), pT, pT / 75, mean(deteksi(1:2:end)), mean(deteksi(2:2:end)), ...
        mean(stabil(1:2:end)), mean(stabil(2:2:end)), ...
        'VariableNames', {'metode', 'n', 'TP', 'TN', 'FP', 'FN', 'akurasi', 'presisi', 'recall', ...
        'spesifisitas', 'f1', 'fpr', 'pindah', 'pindah_per_menit', 'konsistensi', 'dikoreksi', ...
        'akurasi_transisi', 'pindah_transisi', 'pindah_per_menit_transisi', 'deteksi_ke_tidak_sadar_s', ...
        'deteksi_ke_sadar_s', 'stabil_ke_tidak_sadar_s', 'stabil_ke_sadar_s'})]; %#ok<AGROW>
end
disp(M);
writetable(M, fullfile(folderUji, 'metrik_koreksi_noise.csv'));


function [nPindah, nPasang] = hitung_pindah(H)
% Jumlah perpindahan label dan jumlah pasangan keputusan berurutan per data
nPindah = 0; nPasang = 0;
for k = unique(H.data)'
    y = H.sadar(H.data == k);
    nPindah = nPindah + sum(diff(y) ~= 0);  nPasang = nPasang + numel(y) - 1;
end
end
