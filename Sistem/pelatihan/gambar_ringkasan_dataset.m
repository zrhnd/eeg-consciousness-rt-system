function gambar_ringkasan_dataset(folderData, jumlahCase)
Fs = 128;
R = cell(jumlahCase, 10);
for k = 1:jumlahCase
    [eeg, bis] = baca_dataset(folderData, k);
    data = load(fullfile(folderData, sprintf('case%d.mat', k)), 'bis');
    bisAsli = double(data.bis(:));
    label = pelabelan_bis(bis, 65, 85);
    valid = bisAsli(bisAsli >= 0);
    R(k, :) = {sprintf('case%d', k), numel(eeg), round(numel(eeg) / Fs / 60, 1), numel(bisAsli), ...
        min(valid), max(valid), sum(label == 1), sum(label == 0), sum(label == -1), sum(label == -2)};
end
f = uifigure('Position', [60 60 1100 760], 'Color', 'w');
uilabel(f, 'Position', [20 715 1060 30], 'FontSize', 16, 'FontWeight', 'bold', ...
    'Text', sprintf('Ringkasan dataset EEG-BIS: %d case, Fs = %d Hz', jumlahCase, Fs));
uitable(f, 'Position', [20 20 1060 690], 'FontSize', 12, 'Data', R, 'RowName', {}, ...
    'ColumnName', {'Case', 'Sampel EEG', 'Durasi (menit)', 'Nilai BIS', 'BIS min', 'BIS max', ...
                   'Sadar', 'Tidak Sadar', 'Transisi', 'Error'});
end
