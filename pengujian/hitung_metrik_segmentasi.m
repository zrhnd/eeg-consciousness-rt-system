% HITUNG_METRIK_SEGMENTASI  Akurasi, stabilitas, latensi komputasi, dan latensi
% deteksi transisi setiap metode segmentasi.
folderUji = fileparts(mfilename('fullpath'));
nama = {'CTXSEG + TCN 8 s', 'Sliding window 8 s + TCN 8 s', 'Sliding window 30 s + HPELM', ...
        'CTXSEG + TCN 0,5 s', 'Sliding window 0,5 s + TCN 0,5 s'};
H = [readtable(fullfile(folderUji, 'hasil_segmentasi.csv')); readtable(fullfile(folderUji, 'hasil_hpelm.csv'))];
T = [readtable(fullfile(folderUji, 'hasil_transisi.csv')); readtable(fullfile(folderUji, 'hasil_hpelm_transisi.csv'))];
M = table();
for m = 1:numel(nama)
    Hm = H(H.metode == m, :);
    TP = sum(Hm.sadar == 1 & Hm.aktual == 1);  TN = sum(Hm.sadar == 0 & Hm.aktual == 0);
    FP = sum(Hm.sadar == 1 & Hm.aktual == 0);  FN = sum(Hm.sadar == 0 & Hm.aktual == 1);
    presisi = TP / (TP + FP);  recall = TP / (TP + FN);
    nPindah = 0; nPasang = 0;
    for k = unique(Hm.data)'
        y = Hm.sadar(Hm.data == k);
        nPindah = nPindah + sum(diff(y) ~= 0);  nPasang = nPasang + numel(y) - 1;
    end
    % latensi deteksi transisi (detik) pada rangkaian sadar -> tidak sadar -> sadar
    Tm = T(T.metode == m, :);  deteksi = []; stabil = [];
    for k = unique(Tm.data)'
        Tk = Tm(Tm.data == k, :);
        for tr = [300 0; 600 1]'
            fase = Tk.detik >= tr(1) & Tk.detik < tr(1) + 300;
            benar = fase & Tk.sadar == tr(2);
            salah = fase & Tk.sadar ~= tr(2);
            if any(benar), deteksi(end+1) = Tk.detik(find(benar, 1)) - tr(1); else, deteksi(end+1) = NaN; end %#ok<SAGROW>
            iSalah = find(salah, 1, 'last');
            if isempty(iSalah), iBenar = find(fase, 1); else, iBenar = find(fase & (1:height(Tk))' > iSalah, 1); end
            if isempty(iBenar), stabil(end+1) = NaN; else, stabil(end+1) = Tk.detik(iBenar) - tr(1); end %#ok<SAGROW>
        end
    end
    M = [M; table(nama(m), height(Hm), TP, TN, FP, FN, 100 * (TP + TN) / height(Hm), 100 * presisi, ...
        100 * recall, 100 * TN / (TN + FP), 100 * 2 * presisi * recall / (presisi + recall), 100 * FP / (FP + TN), ...
        nPindah, nPindah / 60, height(Hm) / 60, 100 * (1 - nPindah / nPasang), ...
        mean(Hm.pra_ms), mean(Hm.seg_ms), mean(Hm.tcn_ms), mean(Hm.e2e_ms), median(Hm.e2e_ms), ...
        100 * mean(Tm.sadar == Tm.aktual), mean(deteksi(1:2:end), 'omitnan'), mean(deteksi(2:2:end), 'omitnan'), ...
        mean(stabil(1:2:end), 'omitnan'), mean(stabil(2:2:end), 'omitnan'), sum(isnan(deteksi)), ...
        'VariableNames', {'metode', 'n', 'TP', 'TN', 'FP', 'FN', 'akurasi', 'presisi', 'recall', ...
        'spesifisitas', 'f1', 'fpr', 'pindah', 'pindah_per_menit', 'keputusan_per_menit', 'konsistensi', ...
        'pra_ms', 'seg_ms', 'kls_ms', 'e2e_ms', 'median_e2e_ms', 'akurasi_transisi', ...
        'deteksi_ke_tidak_sadar_s', 'deteksi_ke_sadar_s', 'stabil_ke_tidak_sadar_s', 'stabil_ke_sadar_s', ...
        'transisi_gagal'})]; %#ok<AGROW>
end
disp(M);
writetable(M, fullfile(folderUji, 'metrik_segmentasi.csv'));
