function gambar_normalisasi(folderData, nomorCase)
Fs = 128;
[mentah, bis] = baca_dataset(folderData, nomorCase);
bersih = pra_pemrosesan(mentah, Fs);
label = pelabelan_bis(bis, 65, 85);
[~, segmen] = ctxseg(bersih, 8 * Fs, 1, 0.1);
L = arrayfun(@(s) label_segmen(label(s.start:s.stop)), segmen);
pilih = {find(L == 1, 1), 'Sadar', [0 0.6 0]; find(L == 0, 1), 'Tidak Sadar', [0.8 0 0]};
figure('Position', [100 100 1100 520]);
for r = 1:2
    s = bersih(segmen(pilih{r, 1}).start:segmen(pilih{r, 1}).stop);
    z = normalisasi_robust(s);
    t = (0:numel(s)-1) / Fs;
    subplot(2, 2, 2*r-1); plot(t, s, 'Color', pilih{r, 3}); grid on; ylabel('\muV');
    title(sprintf('Segmen %s sebelum (median %.2f, IQR %.2f)', pilih{r, 2}, median(s), iqr(s)));
    subplot(2, 2, 2*r); plot(t, z, 'Color', pilih{r, 3}); grid on;
    title(sprintf('Sesudah robust scaling (median %.2f, IQR %.2f)', median(z), iqr(z)));
end
xlabel('Waktu (detik)');
end
