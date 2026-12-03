function gambar_latensi_sesi(berkasKlasifikasi)
% GAMBAR_LATENSI_SESI  Latensi tiap tahap pemrosesan pada sesi GUI waktu nyata.
K = readtable(berkasKlasifikasi);
L = [K.latensi_pra_ms, K.latensi_segmentasi_ms, K.latensi_klasifikasi_ms, K.latensi_endtoend_ms];
nama = {'Pra-pemrosesan', 'Segmentasi', 'Klasifikasi TCN', 'End-to-end'};
menit = (K.detik - K.detik(1)) / 60;
figure('Position', [100 100 1100 650]);
subplot(2, 1, 1);
plot(menit, L(:, 4), '.', 'Color', [0.2 0.4 0.7], 'MarkerSize', 4); hold on; grid on;
yline(250, 'r--', 'batas 250 ms');
xlabel('Waktu sejak perekaman dimulai dalam menit'); ylabel('ms');
title(sprintf('Latensi end-to-end setiap klasifikasi: %d klasifikasi', height(K)));
subplot(2, 1, 2);
b = bar(categorical(nama, nama), [median(L); mean(L)]'); grid on;
b(1).FaceColor = [0.2 0.4 0.7]; b(2).FaceColor = [0.85 0.33 0.1];
ylim([0 1.2 * max(mean(L))]); ylabel('ms'); legend('Median', 'Rata-rata', 'Location', 'northwest');
title('Median dan rata-rata latensi setiap tahap');
end
