function gambar_detik_pertama(folderData, nomorCase)
Fs = 128;
[eeg, bis] = baca_dataset(folderData, nomorCase);
label = pelabelan_bis(bis, 65, 85);
nama = containers.Map({-2, -1, 0, 1}, {'Error', 'Transisi', 'Tidak Sadar', 'Sadar'});
idx = [1:5, Fs-4:Fs+1];
C = cell(numel(idx) + 1, 5);
r = 0;
for i = idx
    if i == Fs-4, r = r + 1; C(r, :) = {'...', '...', '...', '...', '...'}; end
    r = r + 1;
    C(r, :) = {sprintf('%d', i), sprintf('%.4f', (i-1) / Fs), sprintf('%.3f', eeg(i)), ...
               sprintf('%d', bis(i)), nama(label(i))};
end
f = uifigure('Position', [100 100 820 410], 'Color', 'w');
uilabel(f, 'Position', [20 368 780 30], 'FontSize', 16, 'FontWeight', 'bold', ...
    'Text', sprintf('Isi berkas case%d.mat: 1 detik pertama (%d sampel)', nomorCase, Fs));
tb = uitable(f, 'Position', [20 20 780 340], 'FontSize', 13, 'Data', C, 'RowName', {}, ...
    'ColumnName', {'No', 'Waktu (detik)', 'EEG (µV)', 'BIS', 'Label'});
addStyle(tb, uistyle('BackgroundColor', [1 0.95 0.75], 'FontWeight', 'bold'), 'row', [r-1 r]);
end
