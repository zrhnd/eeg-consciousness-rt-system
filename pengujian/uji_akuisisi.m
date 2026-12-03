% UJI_AKUISISI  Pengujian kesesuaian akuisisi data Muse 2 (Tabel 6.1).
FS = 256;
D = daftar_data_uji();
rekaman = {D.nama};
for k = 1:numel(D)
    R = readmatrix(D(k).berkas);
    t = R(:, 1) - R(1, 1);
    jendela = t >= D(k).mulai & t < D(k).mulai + D(k).durasi;
    hasil(k, :) = [D(k).durasi, sum(jendela)]; %#ok<SAGROW>
    if k == numel(D)                      % seluruh rekaman pasien RS
        rekaman{end+1} = 'Pasien RS (seluruh rekaman)'; %#ok<SAGROW>
        hasil(k+1, :) = [t(end), numel(t)];
    end
end
teoritis = round(FS * hasil(:, 1));
selisih = hasil(:, 2) - teoritis;
galat = selisih ./ teoritis * 100;
T = table(rekaman(:), hasil(:, 1), hasil(:, 2), teoritis, selisih, galat, 100 + galat, ...
    'VariableNames', {'rekaman', 'durasi_s', 'jumlah_rekam', 'jumlah_teoritis', ...
    'selisih', 'error_persen', 'persentase_rekam'});
disp(T)
fprintf('Rata-rata |error| %.4f %%, rata-rata persentase perekaman %.4f %%\n', ...
    mean(abs(galat)), mean(100 + galat));
writetable(T, fullfile(fileparts(mfilename('fullpath')), 'hasil_akuisisi.csv'));
