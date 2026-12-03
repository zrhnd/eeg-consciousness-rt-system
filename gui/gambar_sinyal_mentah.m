function gambar_sinyal_mentah(berkasRaw)
T = readtable(berkasRaw);
t = T.detik; x = T.af7_raw;
fsUkur = (numel(t) - 1) / (t(end) - t(1));
figure('Position', [100 100 1100 330]);
plot(t - t(1), x, 'Color', [0.2 0.4 0.7]); grid on; xlim([0 10]);
title(sprintf('raw.csv - sinyal AF7 mentah dari Muse 2: %d sampel, %.1f menit, laju terukur %.2f Hz', ...
    numel(x), (t(end) - t(1)) / 60, fsUkur));
xlabel('Waktu dalam detik'); ylabel('Amplitudo dalam \muV');
end
