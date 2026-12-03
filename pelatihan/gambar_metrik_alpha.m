function gambar_metrik_alpha(tabelAlpha)
metrik = {'Delay', 'Sensitivity', 'Similarity'};
satuan = {'Delay (detik)', 'Sensitivity', 'Similarity'};
daftarW = unique(tabelAlpha.w_detik, 'stable');
alpha = tabelAlpha.alpha(tabelAlpha.w_detik == daftarW(1));
namaAlpha = categorical(string(alpha), string(alpha));
figure('Position', [100 100 1100 750]);
for j = 1:3
    for i = 1:numel(daftarW)
        subplot(3, 2, (j-1)*2 + i);
        nilai = tabelAlpha.(metrik{j})(tabelAlpha.w_detik == daftarW(i));
        bar(namaAlpha, nilai, 'FaceColor', [0.2 0.4 0.7]); grid on;
        title(sprintf('%s, w = %g detik', metrik{j}, daftarW(i))); ylabel(satuan{j});
        if j == 3, xlabel('\alpha'); end
    end
end
end
