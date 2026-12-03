% UJI_RS_PENUH  Pemutaran ulang seluruh rekaman pasien RS (84,8 menit) dengan
% CTXSEG (alpha = 0,1, w = 0,5 detik) dan sliding window 8 detik, keduanya
% dengan TCN 8 detik. Acuan: Sadar sebelum menit ke-5 (akhir induksi) dan
% sesudah menit ke-74,5 (pasien sadar kembali), Tidak Sadar di antaranya.
addpath(fullfile(fileparts(mfilename('fullpath')), '..', 'gui'));
folderUji = fileparts(mfilename('fullpath'));
ACUAN_S = [5 74.5] * 60;                     % batas Sadar -> Tidak Sadar -> Sadar
S = load(fullfile(folderUji, '..', 'gui', 'model', 'model_final_ctxseg_walther_wsec8_iir.mat'), 'netTerlatih');
net = S.netTerlatih;
for k = 1:3, klasifikasi_window(zeros(net.Layers(1).MinLength, 1, 'single'), net); end
D = daftar_data_uji();
R = readmatrix(D(6).berkas);
semua = table();
for m = 1:2
    if m == 1
        H = putar_ulang_gui(R(:, 1), R(:, 2), 0.1, net);
    else
        H = putar_ulang_sliding(R(:, 1), R(:, 2), 8, 1, net);
    end
    H.metode = repmat(m, height(H), 1);
    H.data = repmat(6, height(H), 1);
    H.aktual = double(H.detik < ACUAN_S(1) | H.detik >= ACUAN_S(2));
    semua = [semua; H]; %#ok<AGROW>
    fprintf('metode %d  pasien RS penuh  %5d klasifikasi  benar %.1f%%\n', m, height(H), ...
        100 * mean(H.sadar == H.aktual));
end
writetable(semua, fullfile(folderUji, 'hasil_rs_penuh.csv'));
