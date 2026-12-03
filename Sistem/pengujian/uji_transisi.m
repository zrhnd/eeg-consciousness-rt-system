% UJI_TRANSISI  Membentuk rangkaian simulasi transisi kesadaran:
% 5 menit sadar -> 5 menit tidak sadar -> 5 menit sadar. Setiap subjek sadar
% disambung dengan potongan rekaman pasien RS yang berbeda (menit ke-40, 45,
% 50, 55, 60). Rangkaian diuji oleh uji_segmentasi.m dan putar_ulang_hpelm.py.
folderUji = fileparts(mfilename('fullpath'));
folderData = fullfile(folderUji, 'data_transisi');
if ~isfolder(folderData), mkdir(folderData); end
D = daftar_data_uji();
RS = readmatrix(D(6).berkas);  RS(:, 1) = RS(:, 1) - RS(1, 1);
for k = 1:5
    A = readmatrix(D(k).berkas);  A(:, 1) = A(:, 1) - A(1, 1);
    p1 = A(A(:, 1) < 300, :);
    mulaiRS = (40 + 5 * (k - 1)) * 60;
    p2 = RS(RS(:, 1) >= mulaiRS & RS(:, 1) < mulaiRS + 300, :);
    p3 = A(A(:, 1) >= 300 & A(:, 1) < 600, :);
    t = [p1(:, 1) - p1(1, 1); p2(:, 1) - p2(1, 1) + 300; p3(:, 1) - p3(1, 1) + 600];
    writematrix([t, [p1(:, 2); p2(:, 2); p3(:, 2)]], fullfile(folderData, sprintf('transisi_%d.csv', k)));
end
