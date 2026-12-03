% UJI_SEGMENTASI  Pengujian CTXSEG (alpha = 0,1, w = 0,5 detik) dibandingkan
% dengan sliding window pada data uji Bab 6 dan pada rangkaian transisi.
%   Metode 1: CTXSEG + TCN model 8 detik (GUI, 1.025 sampel terakhir di batas)
%   Metode 2: sliding window 8 detik, langkah 1 detik + TCN model 8 detik
%   Metode 3: sliding window 30 detik, langkah 5 detik + HPELM (putar_ulang_hpelm.py)
%   Metode 4: CTXSEG + TCN model 0,5 detik (segmen diklasifikasi apa adanya)
%   Metode 5: sliding window 0,5 detik, langkah 0,8 detik + TCN model 0,5 detik
addpath(fullfile(fileparts(mfilename('fullpath')), '..', 'gui'));
folderUji = fileparts(mfilename('fullpath'));
S = load(fullfile(folderUji, '..', 'gui', 'model', 'model_final_ctxseg_walther_wsec8_iir.mat'), 'netTerlatih');
net8 = S.netTerlatih;
S = load(fullfile(folderUji, 'model', 'model_final_ctxseg_walther_wsec0p5.mat'), 'netTerlatih');
net05 = S.netTerlatih;
for k = 1:3
    klasifikasi_window(zeros(net8.Layers(1).MinLength, 1, 'single'), net8);
    klasifikasi_window(zeros(64, 1, 'single'), net05);
end
metode = [1 2 4 5];

% ---- data uji 10 menit (Tabel 6.1) dan rangkaian transisi ----
D = daftar_data_uji();
data = {}; aktual = {}; berkasHasil = {'hasil_segmentasi.csv', 'hasil_transisi.csv'};
for k = 1:numel(D)
    R = readmatrix(D(k).berkas);  t = R(:, 1) - R(1, 1);
    data{1, k} = R(t >= D(k).mulai & t < D(k).mulai + D(k).durasi, :); %#ok<SAGROW>
    aktual{1, k} = @(tt) repmat(double(strcmp(D(k).kondisi, 'Sadar')), size(tt)); %#ok<SAGROW>
end
for k = 1:5
    data{2, k} = readmatrix(fullfile(folderUji, 'data_transisi', sprintf('transisi_%d.csv', k)));
    aktual{2, k} = @(tt) double(tt < 300 | tt >= 600);
end
for u = 1:2
    semua = table();
    for k = 1:size(data, 2)
        if isempty(data{u, k}), continue, end
        t = data{u, k}(:, 1); x = data{u, k}(:, 2);
        for m = metode
            switch m
                case 1, H = putar_ulang_gui(t, x, 0.1, net8);
                case 2, H = putar_ulang_sliding(t, x, 8, 1, net8);
                case 4, H = putar_ulang_gui(t, x, 0.1, net05);
                case 5, H = putar_ulang_sliding(t, x, 0.5, 0.8, net05);
            end
            H.metode = repmat(m, height(H), 1);
            H.data = repmat(k, height(H), 1);
            H.aktual = aktual{u, k}(H.detik);
            semua = [semua; H]; %#ok<AGROW>
            fprintf('%s  metode %d  data %d  %5d klasifikasi  benar %.1f%%\n', berkasHasil{u}, m, k, ...
                height(H), 100 * mean(H.sadar == H.aktual));
        end
    end
    writetable(semua, fullfile(folderUji, berkasHasil{u}));
end
