function gambar_sesi(berkasKlasifikasi)
K = readtable(berkasKlasifikasi);
menit = (K.detik - K.detik(1)) / 60;
sadar = strcmp(K.label, 'Conscious');
lat = K.latensi_endtoend_ms;
figure('Position', [100 100 1100 600]);
subplot(2, 1, 1); hold on;
scatter(menit(sadar), K.skor_sadar(sadar), 6, [0 0.6 0], 'filled');
scatter(menit(~sadar), K.skor_sadar(~sadar), 6, [0.8 0 0], 'filled');
yline(0.5, 'k--', 'ambang 0,5'); grid on; ylim([0 1]);
xlabel('Waktu sejak perekaman dimulai dalam menit'); ylabel('Skor Sadar');
legend('Sadar', 'Tidak Sadar', 'Location', 'southwest');
title(sprintf('klasifikasi.csv - %d hasil klasifikasi selama %.1f menit', height(K), menit(end)));
subplot(2, 1, 2);
histogram(lat(lat <= prctile(lat, 99)), 'BinWidth', 20, 'FaceColor', [0.2 0.4 0.7]); grid on;
xlabel('Latensi end-to-end dalam ms'); ylabel('Jumlah');
title(sprintf('Latensi end-to-end: median %.1f ms, rata-rata %.1f ms', median(lat), mean(lat)));
end
