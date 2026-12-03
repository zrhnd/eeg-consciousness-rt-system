function gambar_koreksi_noise_rs()
% GAMBAR_KOREKSI_NOISE_RS  Hasil klasifikasi seluruh rekaman pasien RS dari
% GUI_Monitoring_Replay2024b untuk CTXSEG dan sliding window 8 detik, sebelum
% dan sesudah koreksi noise. Latar hijau: acuan Sadar, latar merah: acuan Tidak Sadar.
folder = fullfile(fileparts(mfilename('fullpath')), 'hasil_gui_replay');
ACUAN_MENIT = [5 74.5];
nama = {'CTXSEG', 'Sliding window 8 s', 'CTXSEG + koreksi noise', 'Sliding window 8 s + koreksi noise'};
berkas = {'ctxseg_pasien_rs.csv', 'sliding8_pasien_rs.csv'};
urut = [1 3 2 4];
figure('Position', [100 100 1100 800]);
for i = 1:4
    m = urut(i);
    R = readtable(fullfile(folder, berkas{mod(m - 1, 2) + 1}));
    koreksi = m > 2 & logical(R.dikoreksi);
    if m > 2, R.sadar = R.sadar_koreksi; end
    R.skor(koreksi & R.sadar == 1) = 0.51;      % sama dengan tampilan GUI replay
    R.skor(koreksi & R.sadar == 0) = 0.49;
    menit = R.detik / 60;  akhir = menit(end);
    subplot(4, 1, i); hold on;
    patch([0 ACUAN_MENIT(1) ACUAN_MENIT(1) 0], [0 0 1 1], [0.85 0.95 0.85], 'EdgeColor', 'none');
    patch([ACUAN_MENIT ACUAN_MENIT([2 1])], [0 0 1 1], [0.98 0.86 0.86], 'EdgeColor', 'none');
    patch([ACUAN_MENIT(2) akhir akhir ACUAN_MENIT(2)], [0 0 1 1], [0.85 0.95 0.85], 'EdgeColor', 'none');
    sadar = R.sadar == 1;
    plot(menit(sadar), R.skor(sadar), '.', 'Color', [0.2 0.65 0.3], 'MarkerSize', 5);
    plot(menit(~sadar), R.skor(~sadar), '.', 'Color', [0.85 0.3 0.2], 'MarkerSize', 5);
    yline(0.5, '--', 'Color', [0.5 0.5 0.5]);
    xlim([0 akhir]); ylim([0 1]); grid on; ylabel('Skor Sadar');
    title(sprintf('%s: %d keputusan, %d tidak sesuai acuan, %d perpindahan label', nama{m}, ...
        height(R), sum(R.sadar ~= R.acuan), sum(diff(R.sadar) ~= 0)));
end
xlabel('Waktu sejak perekaman dimulai dalam menit');
exportgraphics(gcf, fullfile(fileparts(mfilename('fullpath')), '..', 'hasil', 'gambar_bab6', 'Gambar_6.11_Pasien_RS_koreksi_noise.png'), 'Resolution', 150);
end
