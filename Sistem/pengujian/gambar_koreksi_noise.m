function gambar_koreksi_noise()
% GAMBAR_KOREKSI_NOISE  Contoh hasil GUI_Monitoring_Replay2024b pada 60 detik
% pertama Subjek 5 untuk CTXSEG dan sliding window 8 detik, sebelum dan
% sesudah koreksi noise.
folder = fullfile(fileparts(mfilename('fullpath')), 'hasil_gui_replay');
nama = {'CTXSEG', 'Sliding window 8 s', 'CTXSEG + koreksi noise', 'Sliding window 8 s + koreksi noise'};
berkas = {'ctxseg_subjek5.csv', 'sliding8_subjek5.csv'};
D = daftar_data_uji();
R = readmatrix(D(5).berkas);  t = R(:, 1) - R(1, 1);  j = t < 60;
figure('Position', [100 100 1100 750]);
subplot(5, 1, 1);
plot(t(j), R(j, 2), 'Color', [0.2 0.4 0.7]); grid on; xlim([0 60]);
ylabel('\muV'); title('Sinyal AF7 mentah Subjek 5, kelas aktual Sadar');
for m = 1:4
    U = readtable(fullfile(folder, berkas{mod(m - 1, 2) + 1}));
    U = U(U.detik < 60, :);
    koreksi = m > 2 & logical(U.dikoreksi);
    if m > 2, U.sadar = U.sadar_koreksi; end
    subplot(5, 1, m + 1); hold on; grid on;
    stairs(U.detik, U.sadar, 'Color', [0.3 0.3 0.3], 'LineWidth', 1.2);
    plot(U.detik(U.sadar == 0), zeros(sum(U.sadar == 0), 1), 'r.', 'MarkerSize', 10);
    if any(koreksi)
        plot(U.detik(koreksi), U.sadar(koreksi), 'o', 'Color', [0.85 0.33 0.1], 'MarkerSize', 6);
    end
    ylim([-0.3 1.3]); xlim([0 60]); yticks([0 1]); yticklabels({'Tidak Sadar', 'Sadar'});
    title(sprintf('%s: %d keputusan, %d Tidak Sadar, %d dikoreksi', nama{m}, height(U), ...
        sum(U.sadar == 0), sum(koreksi)));
end
xlabel('Waktu dalam detik');
exportgraphics(gcf, fullfile(fileparts(mfilename('fullpath')), '..', 'hasil', 'gambar_bab6', 'Gambar_6.12_Contoh_koreksi_noise.png'), 'Resolution', 150);
end
