function [eeg, bis] = baca_dataset(folderData, nomorCase)
% BACA_DATASET  Membaca satu case dataset EEG-BIS (Liu et al., 2018).
%   [eeg, bis] = baca_dataset(folderData, nomorCase)
%   eeg : sinyal EEG mentah (vektor kolom, 128 Hz)
%   bis : nilai BIS yang sudah disamakan panjangnya dengan EEG

namaBerkas = fullfile(folderData, sprintf('case%d.mat', nomorCase));
data = load(namaBerkas, 'EEG', 'bis');

eeg     = double(data.EEG(:));
bisAsli = double(data.bis(:));

% BIS dicatat jauh lebih jarang daripada EEG, sehingga setiap sampel EEG
% diberi nilai BIS terdekat (nearest neighbor).
bis = interp1(linspace(0, 1, numel(bisAsli)), bisAsli, ...
              linspace(0, 1, numel(eeg)), 'nearest', 'extrap');
bis = bis(:);
end
