% HITUNG_METRIK_GUI_REPLAY  Metrik hasil GUI_Monitoring_Replay2024b
% (hasil_gui_replay\<metode>_<data>.csv) untuk CTXSEG dan sliding window
% 8 detik (langkah 8 detik), sebelum dan sesudah koreksi noise 8 detik,
% untuk setiap data (metrik_gui_replay_per_data.csv) dan seluruh data
% (metrik_gui_replay.csv). Rekaman pasien RS diputar dengan pilihan Follow
% Real-Time Session. Sadar adalah kelas positif.
folder = fullfile(fileparts(mfilename('fullpath')), 'hasil_gui_replay');
tag = {'subjek1', 'subjek2', 'subjek3', 'subjek4', 'subjek5', 'pasien_rs'};
namaData = {'Subjek 1', 'Subjek 2', 'Subjek 3', 'Subjek 4', 'Subjek 5', 'Pasien RS'};
metode = {'ctxseg', 'sliding8'};
nama = {'CTXSEG', 'Sliding window 8 s', 'CTXSEG + koreksi noise', 'Sliding window 8 s + koreksi noise'};
ACUAN_S = [5 74.5] * 60;
M = table();  D = table();
for v = 1:4
    m = mod(v - 1, 2) + 1;  koreksi = v > 2;
    y = [];  a = [];  nPindah = 0;  nPasang = 0;  nKoreksi = 0;  menit = 0;
    for k = 1:6
        H = readtable(fullfile(folder, sprintf('%s_%s.csv', metode{m}, tag{k})));
        if koreksi, yk = H.sadar_koreksi; else, yk = H.sadar; end
        y = [y; yk];  a = [a; H.acuan]; %#ok<AGROW>
        nPindah = nPindah + sum(diff(yk) ~= 0);  nPasang = nPasang + numel(yk) - 1;
        nKoreksi = nKoreksi + koreksi * sum(H.dikoreksi);
        if k < 6, menitData = 10; else, menitData = H.detik(end) / 60; end
        menit = menit + menitData;
        pindah = sum(diff(yk) ~= 0);                     % metrik setiap data
        D = [D; table(nama(v), namaData(k), numel(yk), 100 * mean(yk == H.acuan), pindah, pindah / menitData, ...
            100 * (1 - pindah / (numel(yk) - 1)), koreksi * sum(H.dikoreksi), 'VariableNames', ...
            {'metode', 'data', 'n', 'akurasi', 'pindah', 'pindah_per_menit', 'konsistensi', 'dikoreksi'})]; %#ok<AGROW>
        if k == 6                                        % fase rekaman pasien RS
            fase = [0 ACUAN_S(1); ACUAN_S; ACUAN_S(2) Inf];
            rs = arrayfun(@(f) 100 * mean(yk(H.detik >= fase(f, 1) & H.detik < fase(f, 2)) == ...
                H.acuan(H.detik >= fase(f, 1) & H.detik < fase(f, 2))), 1:3);
            rsPindah = sum(diff(yk) ~= 0);
        end
    end
    TP = sum(y == 1 & a == 1);  TN = sum(y == 0 & a == 0);
    FP = sum(y == 1 & a == 0);  FN = sum(y == 0 & a == 1);
    presisi = TP / (TP + FP);  recall = TP / (TP + FN);
    M = [M; table(nama(v), numel(y), TP, TN, FP, FN, 100 * (TP + TN) / numel(y), 100 * presisi, ...
        100 * recall, 100 * TN / (TN + FP), 100 * 2 * presisi * recall / (presisi + recall), ...
        100 * FP / (FP + TN), nPindah, nPindah / menit, 100 * (1 - nPindah / nPasang), nKoreksi, ...
        rs(1), rs(2), rs(3), rsPindah, ...
        'VariableNames', {'metode', 'n', 'TP', 'TN', 'FP', 'FN', 'akurasi', 'presisi', 'recall', ...
        'spesifisitas', 'f1', 'fpr', 'pindah', 'pindah_per_menit', 'konsistensi', 'dikoreksi', ...
        'rs_sadar_awal', 'rs_tidak_sadar', 'rs_sadar_akhir', 'rs_pindah'})]; %#ok<AGROW>
end
disp(D);  disp(M);
writetable(D, fullfile(folder, 'metrik_gui_replay_per_data.csv'));
writetable(M, fullfile(folder, 'metrik_gui_replay.csv'));
