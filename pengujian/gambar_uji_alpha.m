function gambar_uji_alpha()
% GAMBAR_UJI_ALPHA  Akurasi, F1-score, perpindahan label, dan latensi tiap alpha.
M = readtable(fullfile(fileparts(mfilename('fullpath')), 'metrik_alpha.csv'));
x = categorical(compose('%g', M.alpha), compose('%g', M.alpha));
figure('Position', [100 100 1100 750]);
subplot(3, 1, 1);
plot(x, M.akurasi, '-o', x, M.f1, '-s', x, M.spesifisitas, '-^', 'LineWidth', 1.5); grid on;
ylabel('Persen'); legend('Akurasi', 'F1-score', 'Spesifisitas', 'Location', 'southwest');
title('Akurasi, F1-score, dan spesifisitas tiap nilai \alpha');
subplot(3, 1, 2);
bar(x, M.pindah_per_menit, 'FaceColor', [0.85 0.33 0.1]); grid on;
ylabel('Kali per menit'); title('Rata-rata perpindahan label prediksi tiap nilai \alpha');
subplot(3, 1, 3);
bar(x, [M.pra_ms M.seg_ms M.tcn_ms], 'stacked'); grid on;
ylabel('ms'); xlabel('Nilai \alpha');
legend('Pra-pemrosesan', 'Segmentasi', 'Klasifikasi TCN', 'Location', 'northwest');
title('Rata-rata latensi end-to-end tiap nilai \alpha');
end
