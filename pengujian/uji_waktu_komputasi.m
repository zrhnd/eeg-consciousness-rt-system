function hasil = uji_waktu_komputasi(namaSesi)
% Ringkasan waktu komputasi klasifikasi kesadaran dari catatan aplikasi GUI utama saat perekaman.
%
% Sumber data adalah klasifikasi.csv, yang ditulis aplikasi GUI utama untuk setiap hasil klasifikasi.
% Skrip ini tidak mengukur ulang dan tidak memanggil model; waktu yang diringkas adalah waktu pada
% laptop dan sesi perekaman tersebut.
%
% Arti kolom waktu (milidetik), sesuai titik pengukuran pada aplikasi GUI:
%   latensi_pra_ms          prapemrosesan seluruh sinyal di buffer
%   latensi_segmentasi_ms   segmentasi CTXSEG, termasuk pembaruan tampilan statistik GUI
%   latensi_klasifikasi_ms  pemanggilan model sampai label diperoleh
%   latensi_endtoend_ms     jumlah ketiga tahap di atas
% Tidak termasuk: pengiriman data dari Muse 2, penilaian kualitas sinyal, penggambaran grafik skor,
% jeda antarsiklus, dan waktu menunggu batas segmen. Hasil yang berasal dari satu siklus yang sama
% mencatat waktu prapemrosesan dan segmentasi yang sama.
%
% namaSesi : opsional, nama folder sesi di data/rekaman.
% hasil    : struct berisi data, ringkasan tiap tahap, dan perbandingan dengan batas waktu.
%
% Tidak ada berkas yang disimpan. Keluaran ditampilkan sebagai tiga gambar (waktu komputasi total
% sepanjang sesi, histogramnya, dan dua tabel ringkasan) serta ringkasan di Command Window.

if nargin < 1 || isempty(namaSesi)
    namaSesi = 'perekaman_2026-11-26_09-44-49';
end

%% ---- Pengaturan ----
KOLOM = {'latensi_pra_ms', 'latensi_segmentasi_ms', 'latensi_klasifikasi_ms', 'latensi_endtoend_ms'};
TAHAP = {'Prapemrosesan', 'Segmentasi', 'Klasifikasi', 'Total'};

% Batas waktu 500 ms mengacu pada ukuran jendela CTXSEG pada GUI (0,5 detik), sedikit lebih pendek
% daripada panjang segmen minimumnya (66 sampel pada 128 Hz). Durasi tiap segmen tidak tercatat di
% klasifikasi.csv, sehingga pembandingnya satu batas tetap.
BATAS_MS   = 500;
NAMA_BATAS = {'Batas waktu'};

%% ---- Baca data ----
folderSkrip = fileparts(mfilename('fullpath'));            % pengujian
folderAkar  = fileparts(folderSkrip);
folderSesi  = fullfile(folderAkar, 'data', 'rekaman', namaSesi);
berkas = fullfile(folderSesi, 'klasifikasi.csv');
assert(isfile(berkas), 'Berkas tidak ditemukan: %s', berkas);

T = readtable(berkas);
assert(all(ismember([{'detik'} KOLOM], T.Properties.VariableNames)), ...
    'Kolom waktu tidak lengkap pada %s', berkas);
waktu = T{:, KOLOM};
assert(~isempty(waktu) && all(isfinite(waktu(:))) && all(waktu(:) >= 0), ...
    'Terdapat nilai waktu yang kosong atau tidak valid.');
n = size(waktu, 1);
nSiklus = numel(unique(T.detik));
total = waktu(:, 4);

% Menit 0 = sampel pertama raw.csv; bila raw.csv tidak ada, memakai hasil klasifikasi pertama.
berkasMentah = fullfile(folderSesi, 'raw.csv');
if isfile(berkasMentah)
    fid = fopen(berkasMentah, 'r');
    fgetl(fid);                                  % baris judul
    barisPertama = fgetl(fid);
    fclose(fid);
    tNol = sscanf(barisPertama, '%f', 1);
    labelMenit = 'Waktu sejak awal rekaman (menit)';
else
    tNol = T.detik(1);
    labelMenit = 'Waktu sejak klasifikasi pertama (menit)';
end
menit = (T.detik - tNol) / 60;

%% ---- Ringkasan tiap tahap ----
nKolom = numel(KOLOM);
statistik = zeros(nKolom, 5);   % rata-rata, SD, median, min, maks
for k = 1:nKolom
    x = waktu(:, k);
    statistik(k, :) = [mean(x), std(x), median(x), min(x), max(x)];
end

nTidakLebih = arrayfun(@(b) sum(total <= b), BATAS_MS(:));
nLebih = n - nTidakLebih;

hasil = struct();
hasil.n = n;
hasil.nSiklus = nSiklus;
hasil.data = T;
hasil.ringkasan = array2table(statistik, 'RowNames', TAHAP, ...
    'VariableNames', {'RataRata', 'SimpanganBaku', 'Median', 'Minimum', 'Maksimum'});
hasil.perbandingan = table(NAMA_BATAS(:), BATAS_MS(:), nTidakLebih, 100*nTidakLebih/n, nLebih, 100*nLebih/n, ...
    'VariableNames', {'Pembanding', 'BatasMs', 'TidakMelebihi', 'PersenTidakMelebihi', 'Melebihi', 'PersenMelebihi'});

%% ---- Command Window ----
fprintf('\nUJI WAKTU KOMPUTASI: %s\n', namaSesi);
fprintf('%d hasil klasifikasi dari %d siklus; menit %.2f sampai %.2f\n', n, nSiklus, min(menit), max(menit));
fprintf('\nWaktu komputasi tiap tahap (ms)\n');
disp(hasil.ringkasan);
fprintf('Perbandingan waktu komputasi total dengan batas waktu\n');
disp(hasil.perbandingan);

%% ---- Gambar 1: waktu komputasi total sepanjang sesi ----
BIRU = [0.13 0.40 0.67];
GARIS = [0.85 0.30 0.20];
tandaY = [10 20 50 100 250 500 1000 2000 5000 10000];

figure('Name', 'Waktu komputasi sepanjang sesi', 'Color', 'w', 'Position', [80 120 1200 450]);
ax = axes;
plot(ax, menit, total, '.', 'Color', BIRU, 'MarkerSize', 7);
set(ax, 'YScale', 'log', 'YTick', tandaY, 'YTickLabel', arrayfun(@(v) angka(v, 0), tandaY, 'UniformOutput', false));
ylim(ax, [min(10, min(total)) max(10000, max(total)*1.2)]);
xlim(ax, [0 max(menit)*1.01]);
hold(ax, 'on');
for b = 1:numel(BATAS_MS)
    yline(ax, BATAS_MS(b), '--', sprintf('%s (%s ms)', NAMA_BATAS{b}, angka(BATAS_MS(b), 0)), ...
        'Color', GARIS(b, :), 'LineWidth', 1.1, 'LabelHorizontalAlignment', 'left');
end
grid(ax, 'on');
xlabel(ax, labelMenit);
ylabel(ax, 'Waktu komputasi total (ms, skala logaritmik)');
title(ax, sprintf('Waktu komputasi total tiap hasil klasifikasi, n = %d', n));

%% ---- Gambar 2: sebaran waktu komputasi total ----
figure('Name', 'Sebaran waktu komputasi', 'Color', 'w', 'Position', [120 160 1000 450]);
ax = axes;
tepi = logspace(log10(max(min(total), 1)), log10(max(total)), 50);
histogram(ax, total, tepi, 'FaceColor', BIRU, 'EdgeColor', 'w');
set(ax, 'XScale', 'log', 'XTick', tandaY, 'XTickLabel', arrayfun(@(v) angka(v, 0), tandaY, 'UniformOutput', false));
hold(ax, 'on');
xline(ax, statistik(4, 3), '-', sprintf('Median %s ms', angka(statistik(4, 3), 2)), 'LineWidth', 1.1);
xline(ax, BATAS_MS, '--', sprintf('Batas %s ms', angka(BATAS_MS, 0)), 'Color', GARIS, 'LineWidth', 1.1);
grid(ax, 'on');
xlabel(ax, 'Waktu komputasi total (ms, skala logaritmik)');
ylabel(ax, 'Jumlah hasil klasifikasi');
title(ax, sprintf('Sebaran waktu komputasi total, n = %d', n));

%% ---- Gambar 3: tabel ringkasan (koma sebagai tanda desimal) ----
isiTahap = [TAHAP(:), arrayfun(@(v) angka(v, 2), statistik, 'UniformOutput', false)];
isiBatas = cell(numel(BATAS_MS), 6);
for b = 1:numel(BATAS_MS)
    isiBatas(b, :) = {NAMA_BATAS{b}, angka(BATAS_MS(b), 0), angka(nTidakLebih(b), 0), ...
        angka(100*nTidakLebih(b)/n, 2), angka(nLebih(b), 0), angka(100*nLebih(b)/n, 2)};
end

f = figure('Name', 'Tabel waktu komputasi', 'Color', 'w', 'Position', [160 200 1100 360]);
judul_tabel(f, [0.02 0.90 0.96 0.07], sprintf('Waktu komputasi tiap tahap (ms), n = %d hasil klasifikasi', n));
uitable(f, 'Data', isiTahap, 'RowName', {}, 'Units', 'normalized', 'Position', [0.02 0.52 0.96 0.38], ...
    'ColumnName', {'Tahap', 'Rata-rata', 'Simpangan baku', 'Median', 'Minimum', 'Maksimum'}, ...
    'ColumnWidth', {200, 160, 170, 160, 160, 160});
judul_tabel(f, [0.02 0.38 0.96 0.07], 'Perbandingan waktu komputasi total dengan batas waktu');
uitable(f, 'Data', isiBatas, 'RowName', {}, 'Units', 'normalized', 'Position', [0.02 0.04 0.96 0.34], ...
    'ColumnName', {'Pembanding', 'Batas (ms)', 'Tidak melebihi', '% tidak melebihi', 'Melebihi', '% melebihi'}, ...
    'ColumnWidth', {280, 130, 150, 160, 130, 130});
end


function teks = angka(v, desimal)
% Format Indonesia: titik sebagai pemisah ribuan dan koma sebagai tanda desimal.
teks = sprintf('%.*f', desimal, v);
bagian = strsplit(teks, '.');
bagian{1} = regexprep(bagian{1}, '(\d)(?=(\d{3})+$)', '$1.');
teks = strjoin(bagian, ',');
end


function judul_tabel(f, posisi, teks)
uicontrol(f, 'Style', 'text', 'Units', 'normalized', 'Position', posisi, 'String', teks, ...
    'FontWeight', 'bold', 'BackgroundColor', 'w', 'HorizontalAlignment', 'left');
end
