function [label, skorSadar, waktuMs] = klasifikasi_window(windowTernormalisasi, net)
% Klasifikasi SATU window (sudah dinormalisasi, 3840 sampel) pakai model
% TCN final -- ini bagian TCN dari sistem (kontribusi utama skripsi ini),
% BUKAN pra-pemrosesan/segmentasi.
%
% windowTernormalisasi: vektor 3840 sampel (baris/kolom), keluaran
%                        segmentasi_realtime.m.
% net: dlnetwork terlatih (variabel netTerlatih dari model_final.mat).
%
% Keluaran:
%   label: categorical scalar, "Sadar" atau "TidakSadar".
%   skorSadar: skor/probabilitas kelas Sadar (0-1).
%   waktuMs: latensi klasifikasi dalam milidetik, diukur tic/toc di
%            sekitar panggilan model -- untuk mengukur rumusan masalah #3
%            (waktu komputasi real-time).

kategori = ["TidakSadar" "Sadar"];  % urutan SAMA seperti saat latih (lihat latih_1lipatan.m)

x = single(windowTernormalisasi(:));
xCell = {x};

t0 = tic;
skorSemua = minibatchpredict(net, xCell);
label = scores2label(skorSemua, kategori);
waktuMs = toc(t0) * 1000;

% Ambil kolom skor "Sadar" dengan mencocokkan NAMA, bukan asumsi indeks
% ke-2 -- aman dari urutan kategori seandainya berubah di masa depan.
skorSadar = skorSemua(kategori == "Sadar");
end
