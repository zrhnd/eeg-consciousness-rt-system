function gambar_pra_pemrosesan(folderData, nomorCase)
Fs = 128; MULAI = 600; DURASI = 10;
[mentah, ~] = baca_dataset(folderData, nomorCase);
[bersih, tahap] = pra_pemrosesan(mentah, Fs);
sinyal = {double(mentah(:)), tahap.notch, tahap.bandpass, bersih};
nama = {'Sinyal mentah', 'Sesudah notch 50 Hz', ...
        'Sesudah bandpass Butterworth 0,5-63 Hz', 'Sesudah koreksi DC offset'};
idx = MULAI*Fs+1 : (MULAI+DURASI)*Fs;
t = (idx - 1) / Fs;
batasY = 1.1 * max(abs(sinyal{1}(idx)));
abu = [0.55 0.55 0.55];
figure('Position', [100 100 1200 900]);
for k = 1:4
    x = sinyal{k};
    [p, f] = pwelch(x, hamming(1024), 512, 1024, Fs);
    subplot(4, 2, 2*k-1); hold on;
    if k > 1, plot(t, sinyal{k-1}(idx), 'Color', abu); end
    plot(t, x(idx), 'Color', [0.2 0.4 0.7]); grid on;
    xlim(t([1 end])); ylim(batasY * [-1 1]); ylabel('\muV');
    title(sprintf('Tahap %d: %s', k, nama{k}));
    subplot(4, 2, 2*k); hold on;
    if k > 1, plot(f, 10*log10(pSebelum), 'Color', abu); end
    plot(f, 10*log10(p), 'Color', [0.85 0.33 0.1]); grid on; ylabel('dB/Hz');
    xline(50, 'r--'); xline(0.5, 'k:'); xline(63, 'k:');
    title(sprintf('PSD tahap %d', k));
    if k == 2, legend('Tahap sebelumnya', 'Tahap ini', 'Location', 'southwest'); end
    pSebelum = p;
end
subplot(4, 2, 7); xlabel('Waktu dalam detik');
subplot(4, 2, 8); xlabel('Frekuensi dalam Hz');
end
