function gambar_downsampling(berkasRaw)
T = readtable(berkasRaw);
t = T.detik; x = T.af7_raw;
fsUkur = (numel(t) - 1) / (t(end) - t(1));
seg = x(1:round(60 * fsUkur));
y = pra_pemrosesan_cepat(seg, fsUkur);
figure('Position', [100 100 1100 520]);
subplot(2, 1, 1);
m = round(2 * fsUkur);
stem((0:m-1) / fsUkur, seg(1:m), '.', 'Color', [0.2 0.4 0.7]); grid on;
title(sprintf('Sebelum downsampling: %.0f Hz, %d sampel per 60 detik', fsUkur, numel(seg)));
ylabel('\muV');
subplot(2, 1, 2);
stem((0:255) / 128, y(1:256), '.', 'Color', [0.85 0.33 0.1]); grid on;
title(sprintf('Sesudah downsampling dan filtering: 128 Hz, %d sampel per 60 detik', numel(y)));
xlabel('Waktu dalam detik'); ylabel('\muV');
end
