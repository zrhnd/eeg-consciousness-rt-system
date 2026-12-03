% UJI_KOREKSI_NOISE_RS  CTXSEG dan sliding window 8 detik (TCN 8 detik) pada
% lima subjek sadar (10 menit) dan seluruh rekaman pasien RS (84,8 menit),
% sebelum dan sesudah koreksi noise 8 detik.
folderUji = fileparts(mfilename('fullpath'));
BATAS_S = 8;  ACUAN_S = [5 74.5] * 60;
nama = {'CTXSEG', 'Sliding window 8 s', 'CTXSEG + koreksi noise', 'Sliding window 8 s + koreksi noise'};
S = readtable(fullfile(folderUji, 'hasil_segmentasi.csv'));
H = [S(ismember(S.metode, [1 2]) & S.data <= 5, :); readtable(fullfile(folderUji, 'hasil_rs_penuh.csv'))];
H.koreksi = false(height(H), 1);
Hk = H;  Hk.metode = Hk.metode + 2;
for m = 3:4
    for k = 1:6
        i = Hk.metode == m & Hk.data == k;
        [Hk.sadar(i), Hk.koreksi(i)] = koreksi_noise(Hk.detik(i), Hk.sadar(i), BATAS_S);
    end
end
H = [H; Hk];
writetable(H, fullfile(folderUji, 'hasil_koreksi_noise_rs.csv'));

M = table();  P = table();
for m = 1:4
    Hm = H(H.metode == m, :);
    TP = sum(Hm.sadar == 1 & Hm.aktual == 1);  TN = sum(Hm.sadar == 0 & Hm.aktual == 0);
    FP = sum(Hm.sadar == 1 & Hm.aktual == 0);  FN = sum(Hm.sadar == 0 & Hm.aktual == 1);
    presisi = TP / (TP + FP);  recall = TP / (TP + FN);
    nPindah = 0;  nPasang = 0;
    for k = 1:6
        Hd = Hm(Hm.data == k, :);  y = Hd.sadar;
        nPindah = nPindah + sum(diff(y) ~= 0);  nPasang = nPasang + numel(y) - 1;
        P = [P; table(nama(m), k, height(Hd), 100 * mean(Hd.sadar == Hd.aktual), sum(diff(y) ~= 0), ...
            sum(Hd.koreksi), 'VariableNames', {'metode', 'data', 'n', 'benar_persen', 'pindah', 'dikoreksi'})]; %#ok<AGROW>
    end
    % fase rekaman RS dan respons terhadap dua transisi sesungguhnya
    R = Hm(Hm.data == 6, :);
    fase = [0 ACUAN_S(1); ACUAN_S; ACUAN_S(2) Inf];
    benarFase = arrayfun(@(f) 100 * mean(R.sadar(R.detik >= fase(f, 1) & R.detik < fase(f, 2)) == ...
        R.aktual(R.detik >= fase(f, 1) & R.detik < fase(f, 2))), 1:3);
    deteksi = zeros(1, 2);  stabil = zeros(1, 2);
    for j = 1:2
        target = double(j == 2);                 % ke Tidak Sadar lalu ke Sadar
        f = R.detik >= ACUAN_S(j) & R.detik < fase(j + 1, 2);
        deteksi(j) = R.detik(find(f & R.sadar == target, 1)) - ACUAN_S(j);
        iSalah = find(f & R.sadar ~= target, 1, 'last');
        iStabil = find(f & (1:height(R))' > iSalah, 1);
        if isempty(iSalah), stabil(j) = deteksi(j);
        elseif isempty(iStabil), stabil(j) = NaN;          % tidak pernah stabil hingga akhir fase
        else, stabil(j) = R.detik(iStabil) - ACUAN_S(j); end
    end
    menit = (5 * 600 + R.detik(end)) / 60;
    M = [M; table(nama(m), height(Hm), TP, TN, FP, FN, 100 * (TP + TN) / height(Hm), 100 * presisi, ...
        100 * recall, 100 * TN / (TN + FP), 100 * 2 * presisi * recall / (presisi + recall), 100 * FP / (FP + TN), ...
        nPindah, nPindah / menit, 100 * (1 - nPindah / nPasang), sum(Hm.koreksi), ...
        benarFase(1), benarFase(2), benarFase(3), sum(diff(R.sadar) ~= 0), deteksi(1), stabil(1), deteksi(2), stabil(2), ...
        'VariableNames', {'metode', 'n', 'TP', 'TN', 'FP', 'FN', 'akurasi', 'presisi', 'recall', 'spesifisitas', ...
        'f1', 'fpr', 'pindah', 'pindah_per_menit', 'konsistensi', 'dikoreksi', 'rs_sadar_awal', ...
        'rs_tidak_sadar', 'rs_sadar_akhir', 'rs_pindah', 'deteksi_induksi_s', 'stabil_induksi_s', ...
        'deteksi_bangun_s', 'stabil_bangun_s'})]; %#ok<AGROW>
end
disp(P); disp(M);
writetable(P, fullfile(folderUji, 'metrik_koreksi_noise_rs_per_data.csv'));
writetable(M, fullfile(folderUji, 'metrik_koreksi_noise_rs.csv'));
