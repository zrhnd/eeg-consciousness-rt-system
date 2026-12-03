% UJI_ALPHA  Pengujian pengaruh alpha CTXSEG terhadap akurasi, stabilitas
% prediksi, dan latensi. Setiap data uji diputar ulang dengan alur GUI.
addpath(fullfile(fileparts(mfilename('fullpath')), '..', 'gui'));
ALPHA = [0.15 0.1 0.05 0.025 0.01 0.001];
folderUji = fileparts(mfilename('fullpath'));
S = load(fullfile(folderUji, '..', 'gui', 'model', 'model_final_ctxseg_walther_wsec8_iir.mat'), 'netTerlatih');
net = S.netTerlatih;
for k = 1:3, klasifikasi_window(zeros(net.Layers(1).MinLength, 1, 'single'), net); end
D = daftar_data_uji();
data = cell(numel(D), 1);
for k = 1:numel(D)
    R = readmatrix(D(k).berkas);
    t = R(:, 1) - R(1, 1);
    j = t >= D(k).mulai & t < D(k).mulai + D(k).durasi;
    data{k} = R(j, :);
end
semua = table();
for a = 1:numel(ALPHA)
    for k = 1:numel(D)
        H = putar_ulang_gui(data{k}(:, 1), data{k}(:, 2), ALPHA(a), net);
        H.alpha = repmat(ALPHA(a), height(H), 1);
        H.data = repmat(k, height(H), 1);
        H.aktual = repmat(double(strcmp(D(k).kondisi, 'Sadar')), height(H), 1);
        semua = [semua; H]; %#ok<AGROW>
        fprintf('alpha %.3f  %-10s  %5d klasifikasi  benar %.1f%%\n', ALPHA(a), D(k).nama, ...
            height(H), 100 * mean(H.sadar == H.aktual));
    end
end
writetable(semua, fullfile(folderUji, 'hasil_alpha.csv'));
