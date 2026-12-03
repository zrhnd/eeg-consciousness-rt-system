function gambar_pembacaan_dataset(folderData, nomorCase)
Fs = 128;
[eeg, bis] = baca_dataset(folderData, nomorCase);
data = load(fullfile(folderData, sprintf('case%d.mat', nomorCase)), 'bis');
bisAsli = double(data.bis(:));
figure('Position', [100 100 1100 600]);
subplot(2, 1, 1);
n = 30 * Fs;
plot((0:n-1) / Fs, eeg(1:n), 'Color', [0.2 0.4 0.7]); grid on;
title(sprintf('case%d.mat - sinyal EEG mentah (30 detik pertama dari %d sampel, Fs = 128 Hz)', nomorCase, numel(eeg)));
xlabel('Waktu (detik)'); ylabel('Amplitudo (\muV)');
subplot(2, 1, 2);
tAsli = (0:numel(bisAsli)-1) * (numel(eeg) / numel(bisAsli)) / Fs / 60;
plot((0:numel(eeg)-1) / Fs / 60, bis, 'b', 'LineWidth', 1.2); hold on;
plot(tAsli, bisAsli, 'r.', 'MarkerSize', 7); grid on;
yline(85, '--', '85', 'Color', [0 0.5 0]);
yline(65, '--', '65', 'Color', [0.8 0 0]);
legend(sprintf('BIS tersinkron (%d nilai)', numel(bis)), sprintf('BIS asli (%d nilai)', numel(bisAsli)), 'Location', 'southeast');
title('Nilai BIS asli dan hasil sinkronisasi ke panjang EEG');
xlabel('Waktu (menit)'); ylabel('BIS');
end
