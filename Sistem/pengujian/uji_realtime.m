function M = uji_realtime()
% UJI_REALTIME  Pengujian hasil klasifikasi GUI real-time pada sesi pasien RS.
%   Keputusan GUI_Monitoring_2024badaptive (klasifikasi.csv) dibandingkan
%   dengan label acuan pasien (Sadar sebelum menit 5 dan sesudah menit 74,5,
%   Tidak Sadar di antaranya), sebelum dan sesudah koreksi noise 8 detik,
%   lalu dibandingkan dengan hasil GUI replay pada rekaman yang sama dengan
%   pilihan Follow Real-Time Session untuk CTXSEG dan sliding window 8 detik.
%   Waktu dihitung sejak sampel pertama raw.csv. Sadar adalah kelas positif.
akar = fileparts(mfilename('fullpath'));
sesi = fullfile(akar, '..', 'data', 'rekaman', 'perekaman_2026-11-26_09-44-49');
replay = fullfile(akar, 'hasil_gui_replay');
ACUAN_MENIT = [5 74.5];

% -- Keputusan GUI real-time; waktu awal = cap waktu sampel pertama raw.csv --
fid = fopen(fullfile(sesi, 'raw.csv'));  fgetl(fid);  t0 = sscanf(fgetl(fid), '%f,', 1);  fclose(fid);
K = readtable(fullfile(sesi, 'klasifikasi.csv'));
t = K.detik - t0;
y = double(strcmp(K.label, 'Conscious'));
a = acuan(t, ACUAN_MENIT);
[yk, dk] = koreksi_noise(t, y, 8);

% -- Metrik real-time dan GUI replay pada rekaman pasien yang sama --
M = [metrik('GUI real-time', t, y, a, false(size(y)), ACUAN_MENIT); ...
     metrik('GUI real-time + koreksi noise', t, yk, a, dk, ACUAN_MENIT)];
sumber = {'ctxseg_pasien_rs.csv', 'GUI replay CTXSEG'; 'sliding8_pasien_rs.csv', 'GUI replay sliding window 8 s'};
for s = 1:2
    R = readtable(fullfile(replay, sumber{s, 1}));
    M = [M; metrik(sumber{s, 2}, R.detik, R.sadar, R.acuan, false(height(R), 1), ACUAN_MENIT); ...
            metrik([sumber{s, 2} ' + koreksi noise'], R.detik, R.sadar_koreksi, R.acuan, logical(R.dikoreksi), ACUAN_MENIT)]; %#ok<AGROW>
end
disp(M);
writetable(M, fullfile(akar, 'hasil_realtime.csv'));

% -- Kecocokan GUI replay CTXSEG dengan GUI real-time --
% Keputusan pertama yang sinyal sebelum batasnya berada sebelum perekaman tidak
% dapat diulang, sehingga keputusan replay dipasangkan dengan keputusan
% real-time terakhir pada urutan yang sama
R = readtable(fullfile(replay, 'ctxseg_pasien_rs.csv'));
j = height(K) - height(R) + (1:height(R))';
assert(max(abs(t(j) - R.detik)) < 1e-6, 'waktu keputusan replay berbeda dengan real-time');
fprintf('Keputusan real-time yang diulang GUI replay: %d dari %d, label sama %.2f%%\n', ...
    height(R), height(K), 100 * mean(R.sadar == y(j)));
d = abs(R.skor - K.skor_sadar(j));
fprintf('Selisih skor Sadar: maksimum %.4f, maksimum setelah menit pertama %.6f\n', max(d), max(d(R.detik >= 60)));

% -- Gambar: skor setiap keputusan real-time dengan latar label acuan --
judul = {'GUI real-time', 'GUI real-time + koreksi noise'};
label = {y, yk};
figure('Position', [100 100 1100 520]);
menit = t / 60;  akhir = menit(end);
for v = 1:2
    z = label{v};  skor = K.skor_sadar;
    if v == 2                                         % sama dengan tampilan GUI replay
        skor(dk & z == 1) = 0.51;  skor(dk & z == 0) = 0.49;
    end
    subplot(2, 1, v); hold on;
    patch([0 ACUAN_MENIT(1) ACUAN_MENIT(1) 0], [0 0 1 1], [0.85 0.95 0.85], 'EdgeColor', 'none');
    patch([ACUAN_MENIT ACUAN_MENIT([2 1])], [0 0 1 1], [0.98 0.86 0.86], 'EdgeColor', 'none');
    patch([ACUAN_MENIT(2) akhir akhir ACUAN_MENIT(2)], [0 0 1 1], [0.85 0.95 0.85], 'EdgeColor', 'none');
    plot(menit(z == 1), skor(z == 1), '.', 'Color', [0.2 0.65 0.3], 'MarkerSize', 5);
    plot(menit(z == 0), skor(z == 0), '.', 'Color', [0.85 0.3 0.2], 'MarkerSize', 5);
    yline(0.5, '--', 'Color', [0.5 0.5 0.5]);
    xlim([0 akhir]); ylim([0 1]); grid on; ylabel('Skor Sadar');
    title(sprintf('%s: %d keputusan, %d tidak sesuai acuan, %d perpindahan label', judul{v}, ...
        numel(z), sum(z ~= a), sum(diff(z) ~= 0)));
end
xlabel('Waktu sejak perekaman dimulai dalam menit');
exportgraphics(gcf, fullfile(akar, '..', 'hasil', 'gambar_bab6', 'Gambar_6.x_Sesi_real-time_koreksi_noise.png'), 'Resolution', 150);
end

function a = acuan(t, acuanMenit)
% 1 = Sadar, 0 = Tidak Sadar di antara kedua batas acuan
a = double(t < acuanMenit(1) * 60 | t >= acuanMenit(2) * 60);
end

function T = metrik(nama, t, z, a, dikoreksi, acuanMenit)
% Metrik klasifikasi (Sadar kelas positif), kesesuaian setiap fase, dan stabilitas
TP = sum(z == 1 & a == 1);  TN = sum(z == 0 & a == 0);
FP = sum(z == 1 & a == 0);  FN = sum(z == 0 & a == 1);
presisi = TP / (TP + FP);  recall = TP / (TP + FN);
fase = [0 acuanMenit(1); acuanMenit; acuanMenit(2) Inf] * 60;
sesuai = arrayfun(@(f) 100 * mean(z(t >= fase(f, 1) & t < fase(f, 2)) == a(t >= fase(f, 1) & t < fase(f, 2))), 1:3);
nPindah = sum(diff(z) ~= 0);
T = table({nama}, numel(z), TP, TN, FP, FN, 100 * (TP + TN) / numel(z), 100 * presisi, 100 * recall, ...
    100 * TN / (TN + FP), 100 * 2 * presisi * recall / (presisi + recall), 100 * FP / (FP + TN), ...
    sesuai(1), sesuai(2), sesuai(3), nPindah, nPindah / (t(end) / 60), 100 * (1 - nPindah / (numel(z) - 1)), ...
    sum(dikoreksi), 'VariableNames', {'metode', 'n', 'TP', 'TN', 'FP', 'FN', 'akurasi', 'presisi', ...
    'recall', 'spesifisitas', 'f1', 'fpr', 'sadar_awal', 'tidak_sadar', 'sadar_akhir', 'pindah', ...
    'pindah_per_menit', 'konsistensi', 'dikoreksi'});
end
