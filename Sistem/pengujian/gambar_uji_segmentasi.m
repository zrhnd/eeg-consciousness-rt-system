function gambar_uji_segmentasi(rangkaian)
% GAMBAR_UJI_SEGMENTASI  Perbandingan CTXSEG dan sliding window: metrik akurasi,
% stabilitas, dan urutan prediksi pada satu rangkaian transisi.
if nargin < 1, rangkaian = 1; end
folderUji = fileparts(mfilename('fullpath'));
M = readtable(fullfile(folderUji, 'metrik_segmentasi.csv'));
T = [readtable(fullfile(folderUji, 'hasil_transisi.csv')); readtable(fullfile(folderUji, 'hasil_hpelm_transisi.csv'))];
nama = {'CTXSEG + TCN 8 s', 'SW 8 s + TCN 8 s', 'SW 30 s + HPELM', 'CTXSEG + TCN 0,5 s', 'SW 0,5 s + TCN 0,5 s'};
urut = [4 5 1 2 3];                                   % model 0,5 s, model 8 s, HPELM
warna = [0.85 0.33 0.1; 0.2 0.4 0.7; 0.47 0.67 0.19; 0.64 0.08 0.18; 0.3 0.75 0.93];
x = categorical(nama(urut), nama(urut));

figure('Position', [100 100 1100 750]);
subplot(2, 2, [1 2]);
bar(x, [M.akurasi(urut) M.spesifisitas(urut) M.f1(urut) M.akurasi_transisi(urut)]);
grid on; ylim([0 115]); ylabel('Persen');
legend('Accuracy', 'Specificity', 'F1-score', 'Accuracy rangkaian transisi', 'Location', 'northoutside', 'Orientation', 'horizontal');
title('Metrik akurasi setiap metode');
subplot(2, 2, 3);
bar(x, M.pindah_per_menit(urut), 'FaceColor', [0.85 0.33 0.1]); grid on;
ylabel('Kali per menit'); title('Perpindahan label prediksi per menit');
subplot(2, 2, 4);
bar(x, [M.deteksi_ke_tidak_sadar_s(urut) M.stabil_ke_tidak_sadar_s(urut)]); grid on;
ylabel('Detik'); legend('Deteksi pertama', 'Stabil', 'Location', 'northwest');
title('Latensi deteksi transisi Sadar ke Tidak Sadar');
exportgraphics(gcf, fullfile(fileparts(mfilename('fullpath')), '..', 'hasil', 'gambar_bab6', 'Gambar_6.11_Perbandingan_segmentasi.png'), 'Resolution', 150);

figure('Position', [100 100 1100 800]);
for i = 1:numel(urut)
    m = urut(i);
    Tk = T(T.metode == m & T.data == rangkaian, :);
    subplot(numel(urut), 1, i); hold on; grid on;
    area([0 300 300 600 600 900], [1 1 0 0 1 1], 'FaceColor', [0.9 0.9 0.9], 'EdgeColor', 'none');
    stairs(Tk.detik, Tk.sadar, 'Color', warna(i, :), 'LineWidth', 1.2);
    ylim([-0.2 1.2]); xlim([0 900]); yticks([0 1]); yticklabels({'Tidak Sadar', 'Sadar'});
    title(sprintf('%s: %d keputusan', nama{m}, height(Tk)));
end
xlabel('Waktu dalam detik');
exportgraphics(gcf, fullfile(fileparts(mfilename('fullpath')), '..', 'hasil', 'gambar_bab6', 'Gambar_6.12_Prediksi_transisi.png'), 'Resolution', 150);
end
