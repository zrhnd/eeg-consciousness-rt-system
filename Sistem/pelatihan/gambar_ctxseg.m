function gambar_ctxseg(folderData, nomorCase)
Fs = 128; MULAI = 600; DURASI = 30;
[mentah, ~] = baca_dataset(folderData, nomorCase);
bersih = pra_pemrosesan(mentah, Fs);
x = bersih(MULAI*Fs+1 : (MULAI+DURASI)*Fs);
t = (0:numel(x)-1) / Fs;
daftarW = [8 0.5];
warna = {[0.85 0.1 0.1], [0 0.45 0.74]};
figure('Position', [100 100 1100 600]);
for i = 1:2
    [batas, ~] = ctxseg(x, round(daftarW(i) * Fs), 1, 0.1);
    subplot(2, 1, i);
    plot(t, x, 'Color', [0.3 0.3 0.3]); hold on;
    xline(find(batas) / Fs, 'Color', warna{i}, 'LineWidth', 1.2); grid on; xlim([0 DURASI]);
    title(sprintf('CTXSEG w = %g detik, \\alpha = 0,1: %d batas dalam %d detik', daftarW(i), nnz(batas), DURASI));
    ylabel('\muV');
end
xlabel(sprintf('Waktu (detik, mulai menit ke-%d case%d)', MULAI / 60, nomorCase));
end
