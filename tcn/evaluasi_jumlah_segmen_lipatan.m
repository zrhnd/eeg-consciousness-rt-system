function ringkasan = evaluasi_jumlah_segmen_lipatan(folderHasil, jumlahLipatan)
% Hitung ulang jumlah segmen Sadar/Tidak Sadar per lipatan dari berkas
% hasil pelatihan (lipatan1.mat, lipatan2.mat, ...) yang disimpan skrip
% latih_*_1lipatan.m. Setiap lipatan hanya menjadi himpunan UJI tepat
% sekali di antara kelima berkas itu, jadi menjumlah Yuji/caseUji
% lintas seluruh berkas merekonstruksi persis jumlah segmen per lipatan
% yang benar-benar dipakai proses pembagian data -- sudah melewati
% penyaringan kelompok panjang segmen yang dilakukan skrip pelatihan,
% bukan jumlah mentah keluaran segmentasi.
%
% folderHasil (opsional): path folder berisi lipatanN.mat, relatif
%   terhadap tcn/hasil/ atau path absolut. Default
%   'walther-replika_butter6_wsec8'.
% jumlahLipatan (opsional): banyaknya lipatan. Default 5.
%
% ringkasan: tabel dengan kolom Lipatan, Subjek, TidakSadar, Sadar,
%   Total, ProporsiSadarPersen, ditambah satu baris terakhir "Total".

if nargin < 1 || isempty(folderHasil)
    folderHasil = 'walther-replika_butter6_wsec8';
end
if nargin < 2 || isempty(jumlahLipatan)
    jumlahLipatan = 5;
end

if ~isfolder(folderHasil)
    folder_matlab = fileparts(mfilename('fullpath'));
    folderHasil = fullfile(folder_matlab, 'hasil', folderHasil);
end

Lipatan = (1:jumlahLipatan)';
Subjek = strings(jumlahLipatan, 1);
TidakSadar = zeros(jumlahLipatan, 1);
Sadar = zeros(jumlahLipatan, 1);

for k = 1:jumlahLipatan
    berkas = fullfile(folderHasil, sprintf('lipatan%d.mat', k));
    S = load(berkas, 'Yuji', 'subjekUji');

    Sadar(k) = sum(S.Yuji == 'Sadar');
    TidakSadar(k) = sum(S.Yuji == 'TidakSadar');
    Subjek(k) = strjoin(cellstr(S.subjekUji), ', ');
end

Total = TidakSadar + Sadar;
ProporsiSadarPersen = 100 * Sadar ./ Total;

ringkasan = table(Lipatan, Subjek, TidakSadar, Sadar, Total, ProporsiSadarPersen);

barisTotal = {NaN, "Total", sum(TidakSadar), sum(Sadar), sum(Total), ...
    100 * sum(Sadar) / sum(Total)};
ringkasan = [ringkasan; barisTotal];

fprintf('\n%-8s %-40s %12s %8s %8s %10s\n', 'Lipatan', 'Subjek', 'TidakSadar', 'Sadar', 'Total', 'Sadar(%)');
for i = 1:height(ringkasan)
    if i <= jumlahLipatan
        labelLipatan = sprintf('%d', ringkasan.Lipatan(i));
    else
        labelLipatan = '';
    end
    fprintf('%-8s %-40s %12d %8d %8d %9.2f%%\n', labelLipatan, ringkasan.Subjek(i), ...
        ringkasan.TidakSadar(i), ringkasan.Sadar(i), ringkasan.Total(i), ringkasan.ProporsiSadarPersen(i));
end

end
