function gambar_label_segmen(folderData, nomorCase)
Fs = 128;
[mentah, bis] = baca_dataset(folderData, nomorCase);
bersih = pra_pemrosesan(mentah, Fs);
label = pelabelan_bis(bis, 65, 85);
[~, segmen] = ctxseg(bersih, 8 * Fs, 1, 0.1);
L = arrayfun(@(s) label_segmen(label(s.start:s.stop)), segmen);
tengah = ([segmen.start] + [segmen.stop]) / 2 / Fs / 60;
figure('Position', [100 100 1100 520]);
subplot(2, 1, 1);
plot((0:numel(bis)-1) / Fs / 60, bis, 'k'); hold on;
yline(85, 'g--'); yline(65, 'r--'); grid on; ylabel('BIS');
title(sprintf('case%d - BIS per sampel dengan ambang 65 dan 85', nomorCase));
subplot(2, 1, 2); hold on;
scatter(tengah(L == 1), ones(1, nnz(L == 1)), 8, [0 0.6 0], 'filled');
scatter(tengah(L == -1), 0.5 * ones(1, nnz(L == -1)), 8, [0.6 0.6 0.6], 'filled');
scatter(tengah(L == 0), zeros(1, nnz(L == 0)), 8, [0.8 0 0], 'filled');
yticks([0 0.5 1]); yticklabels({'Tidak Sadar', 'Transisi (dibuang)', 'Sadar'});
ylim([-0.3 1.3]); grid on; xlabel('Waktu (menit)');
title(sprintf('Label mayoritas per segmen CTXSEG: %d Sadar, %d Tidak Sadar, %d Transisi', nnz(L == 1), nnz(L == 0), nnz(L == -1)));
end
