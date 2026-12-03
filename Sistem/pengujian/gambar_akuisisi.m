function gambar_akuisisi()
% GAMBAR_AKUISISI  Jumlah sampel yang diterima setiap detik pada data uji.
D = daftar_data_uji();
figure('Position', [100 100 1100 700]);
for k = 1:numel(D)
    R = readmatrix(D(k).berkas);
    t = R(:, 1) - R(1, 1) - D(k).mulai;
    t = t(t >= 0 & t < D(k).durasi);
    n = histcounts(t, 0:1:D(k).durasi);
    subplot(numel(D), 1, k);
    plot(0.5:1:D(k).durasi, n, 'Color', [0.2 0.4 0.7]); hold on; grid on;
    yline(256, 'r--');
    ylim([0 300]); xlim([0 D(k).durasi]); ylabel('Sampel');
    title(sprintf('%s (%s): %d sampel dalam %d detik', D(k).nama, D(k).kondisi, numel(t), D(k).durasi));
end
xlabel('Waktu dalam detik');
end
