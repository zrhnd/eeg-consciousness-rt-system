function hasil = uji_pasien_anestesi(durasiMaksMenit)
% Uji klasifikasi kesadaran pada rekaman Muse 2 pasien anestesi dengan model utama.
%
% Sinyal mentah (raw.csv) dialirkan ulang meniru aplikasi GUI utama: pengambilan data tiap 0,2 detik,
% siklus klasifikasi minimal tiap 0,25 detik, buffer 60 detik, prapemrosesan, segmentasi CTXSEG jendela
% 0,5 detik, aturan 1.025 sampel, dan ambang 0,5. Prapemrosesan, segmentasi, klasifikasi, dan penilaian
% kualitas sinyal memakai fungsi GUI di folder gui/ (hanya dibaca).
% Tidak ada pelatihan, dan berkas rekaman tidak diubah.
%
% Pembersihan (sinyal diproses utuh, penyaringan dilakukan pada hasil): sebuah hasil tidak dihitung
% apabila penilaian kualitas terakhir saat hasil itu dikeluarkan berkategori "longgar" (lampu kuning)
% atau "mengambang" (lampu merah). Penilaian dilakukan sekitar tiap 1 detik dari 2 detik terakhir
% sinyal mentah, sama dengan lampu GUI. Aturan ini tidak menjamin seluruh masukan model (sekitar
% 8 detik) bebas gangguan. Metrik tanpa pembersihan ikut dihitung sebagai pembanding.
%
% Aturan acuan: sebuah hasil hanya dinilai apabila SELURUH rentang masukannya berada dalam satu periode
% kondisi. Periode transisi tidak dinilai.
%
% Keterbatasan: hasil tidak akan identik dengan klasifikasi.csv saat perekaman karena waktu datangnya
% potongan data tidak dapat ditiru persis, buffer dimulai kosong pada awal raw.csv, dan frekuensi
% sampling dihitung dari cap waktu rekaman. Satu pasien merupakan studi kasus, dan hasil-hasil yang
% berdekatan saling tumpang tindih sehingga tidak independen.
%
% durasiMaksMenit : opsional, hanya memproses sekian menit pertama (untuk uji coba singkat).
% hasil           : struct berisi tabel hasil dan metrik (hanya ada di workspace).
%
% Tidak ada berkas yang disimpan. Keluaran ditampilkan sebagai tiga gambar (grafik skor kesadaran per
% 30 menit, confusion matrix, dan tabel parameter) serta ringkasan di Command Window.

if nargin < 1 || isempty(durasiMaksMenit)
    durasiMaksMenit = Inf;
end

%% ---- Pengaturan ----
NAMA_SESI  = 'perekaman_2026-11-26_09-44-49';
TNOL_DETIK = [];   % nilai kolom "detik" yang menjadi menit 0; [] = sampel pertama raw.csv

% Jadwal kondisi pasien [menit awal, menit akhir], label 1 = Sadar, 0 = Tidak Sadar.
% Waktu di antara dua periode adalah transisi dan tidak dinilai.
PERIODE_MENIT = [0 2.5; 4.5 73.5; 75.5 Inf];
PERIODE_LABEL = [1; 0; 1];
PERIODE_NAMA  = ["Sadar awal"; "Tidak sadar"; "Sadar akhir"];

% Konstanta GUI utama
LANGKAH_AMBIL_S = 0.2;
CEK_S           = 0.25;
KONTEKS_MIN_S   = 5;
KONTEKS_MAKS_S  = 60;
MAKS_SEG_S      = 60;
AMBANG_SADAR    = 0.5;
BATAS_TERPUTUS_S = 3;
FS_MODEL        = 128;

LEBAR_PANEL_MENIT = 30;   % lebar tiap panel grafik skor kesadaran

%% ---- Jalur dan model ----
folderSkrip = fileparts(mfilename('fullpath'));            % pengujian
folderAkar  = fileparts(folderSkrip);
folderGui   = fullfile(folderAkar, 'gui');
assert(isfolder(folderGui), 'Folder fungsi GUI tidak ditemukan: %s', folderGui);
jalurLama = path;
pemulih = onCleanup(@() path(jalurLama));                  
addpath(folderGui, '-begin');

% Pastikan fungsi yang terpakai benar-benar berasal dari folder gui/.
for nama = ["pra_pemrosesan_cepat" "segmentasi_adaptif" "klasifikasi_window" "kualitas_sinyal_realtime"]
    lokasi = which(char(nama));
    assert(strcmpi(fileparts(lokasi), folderGui), ...
        'Fungsi %s terambil dari lokasi lain: %s. Pindah dari folder tersebut lalu ulangi.', nama, lokasi);
end

pathModel = fullfile(folderAkar, 'tcn', 'hasil', 'walther-replika_butter6_wsec8', ...
    'model_final', 'model_final.mat');
S = load(pathModel, 'netTerlatih');
net = S.netTerlatih;
panjangMin = net.Layers(1).MinLength;
fprintf('Model: %s (masukan minimum %d sampel)\n', pathModel, panjangMin);

%% ---- Baca rekaman ----
folderSesi = fullfile(folderAkar, 'data', 'rekaman', NAMA_SESI);
T = readtable(fullfile(folderSesi, 'raw.csv'));
detik  = cummax(double(T.detik(:)));       % cap waktu dibuat tidak mundur untuk pembagian potongan
sinyal = double(T.af7_raw(:)).';
if isempty(TNOL_DETIK)
    tNol = detik(1);
else
    tNol = TNOL_DETIK;
end
if isfinite(durasiMaksMenit)
    pakai = detik <= tNol + durasiMaksMenit * 60;
    detik = detik(pakai);
    sinyal = sinyal(pakai);
end
N = numel(detik);
fprintf('Rekaman: %d sampel, %.2f menit (menit 0 = detik %.3f)\n', N, (detik(end) - tNol) / 60, tNol);

%% ---- Aliran ulang ----
kapasitas = 50000;
R = struct('tHasil', nan(kapasitas,1), 'tAwal', nan(kapasitas,1), 'tAkhir', nan(kapasitas,1), ...
    'nMasukan', zeros(kapasitas,1), 'dibentukUlang', false(kapasitas,1), 'paksa', false(kapasitas,1), ...
    'skor', nan(kapasitas,1), 'prediksi', zeros(kapasitas,1));
nHasil = 0;
qWaktu = nan(ceil((detik(end) - detik(1))) + 10, 1);
qKategori = strings(numel(qWaktu), 1);
nQ = 0;

buffer = zeros(1, 0);
idxBersihBelum = 1;
iBerikut = 1;
tSambung = detik(1);
nDiterima = 0;
tTerakhirData = detik(1);
tTerakhirKlas = -Inf;
tTerakhirKualitas = -Inf;
tAmbil = detik(1);
laporanBerikut = 5;   % menit
mulaiHitung = tic;

while iBerikut <= N
    tAmbil = tAmbil + LANGKAH_AMBIL_S;
    iAkhir = iBerikut - 1;
    while iAkhir < N && detik(iAkhir + 1) <= tAmbil
        iAkhir = iAkhir + 1;
    end
    if iAkhir < iBerikut
        continue
    end

    % Jeda panjang: GUI menyambung ulang dan mengosongkan buffer
    if detik(iBerikut) - tTerakhirData >= BATAS_TERPUTUS_S
        buffer = zeros(1, 0);
        idxBersihBelum = 1;
        nDiterima = 0;
        tSambung = detik(iBerikut);
        fprintf('Jeda %.1f s pada menit %.2f: buffer dikosongkan.\n', ...
            detik(iBerikut) - tTerakhirData, (detik(iBerikut) - tNol) / 60);
    end

    buffer = [buffer, sinyal(iBerikut:iAkhir)]; %#ok<AGROW>
    nDiterima = nDiterima + (iAkhir - iBerikut + 1);
    waktu = detik(iAkhir);
    tTerakhirData = waktu;
    iBerikut = iAkhir + 1;
    if waktu <= tSambung
        continue
    end
    fsUkur = nDiterima / (waktu - tSambung);

    % Batasi buffer mentah
    batasSampel = round(KONTEKS_MAKS_S * fsUkur);
    if numel(buffer) > batasSampel
        nBuang = numel(buffer) - batasSampel;
        buffer = buffer(nBuang+1:end);
        idxBersihBelum = max(1, idxBersihBelum - round(nBuang / fsUkur * FS_MODEL));
    end

    % Kualitas sinyal tiap sekitar 1 detik dari 2 detik terakhir
    if waktu - tTerakhirKualitas >= 1
        nEval = min(round(2 * fsUkur), numel(buffer));
        if nEval >= round(fsUkur)
            kategori = kualitas_sinyal_realtime(buffer(end-nEval+1:end), fsUkur);
            nQ = nQ + 1;
            qWaktu(nQ) = waktu;
            qKategori(nQ) = string(kategori);
        end
        tTerakhirKualitas = waktu;
    end

    if (waktu - tSambung) >= laporanBerikut * 60
        fprintf('  %.0f menit sinyal diproses, %d hasil (%.1f menit komputasi)\n', ...
            laporanBerikut, nHasil, toc(mulaiHitung) / 60);
        laporanBerikut = laporanBerikut + 5;
    end

    % Siklus klasifikasi
    if numel(buffer) / fsUkur < KONTEKS_MIN_S || waktu - tTerakhirKlas < CEK_S
        continue
    end
    tTerakhirKlas = waktu;

    bersih = pra_pemrosesan_cepat(buffer, fsUkur);
    i0 = min(max(1, idxBersihBelum), numel(bersih));
    sisa = bersih(i0:end);
    [Xseg, tEnd, selesai] = segmentasi_adaptif(sisa, FS_MODEL);

    dipaksa = false;
    if ~any(selesai) && ~isempty(Xseg) && numel(sisa) / FS_MODEL >= MAKS_SEG_S
        selesai(1) = true;
        tEnd(1) = MAKS_SEG_S;
        Xseg{1} = Xseg{1}(1:min(numel(Xseg{1}), round(MAKS_SEG_S * FS_MODEL)));
        dipaksa = true;
    end
    idxSelesai = find(selesai);
    if isempty(idxSelesai)
        continue
    end

    for m = idxSelesai(:)'
        masukan = Xseg{m};
        akhir = i0 - 1 + round(tEnd(m) * FS_MODEL);       % indeks batas pada sinyal bersih
        dibentukUlang = false;
        if numel(masukan) < panjangMin
            awal = akhir - panjangMin + 1;
            if awal < 1
                continue
            end
            masukan = skala_robust(bersih(awal:akhir));
            dibentukUlang = true;
        end
        [label, skor] = klasifikasi_window(masukan, net, AMBANG_SADAR);

        nHasil = nHasil + 1;
        tAkhirMasukan = waktu - (numel(bersih) - akhir) / FS_MODEL;
        R.tHasil(nHasil) = waktu;
        R.tAkhir(nHasil) = tAkhirMasukan;
        R.tAwal(nHasil)  = tAkhirMasukan - numel(masukan) / FS_MODEL;
        R.nMasukan(nHasil) = numel(masukan);
        R.dibentukUlang(nHasil) = dibentukUlang;
        R.paksa(nHasil) = dipaksa;
        R.skor(nHasil) = double(skor);
        R.prediksi(nHasil) = double(label == "Conscious");
    end

    nBatas = min(round(tEnd(idxSelesai(end)) * FS_MODEL), numel(sisa));
    idxBersihBelum = i0 + nBatas;
end
assert(nHasil > 0, 'Tidak ada hasil klasifikasi.');
fprintf('Selesai: %d hasil dalam %.1f menit komputasi.\n', nHasil, toc(mulaiHitung) / 60);

for f = string(fieldnames(R))'
    R.(f) = R.(f)(1:nHasil);
end
qWaktu = qWaktu(1:nQ);
qKategori = qKategori(1:nQ);

%% ---- Beri label acuan dan tandai kualitas ----
relAwal = R.tAwal - tNol;
relAkhir = R.tAkhir - tNol;
acuan = nan(nHasil, 1);
periode = zeros(nHasil, 1);
TOLERANSI_S = 0.05;
for p = 1:size(PERIODE_MENIT, 1)
    dalam = relAwal >= PERIODE_MENIT(p,1)*60 - TOLERANSI_S & relAkhir <= PERIODE_MENIT(p,2)*60;
    acuan(dalam) = PERIODE_LABEL(p);
    periode(dalam) = p;
end
dinilai = periode > 0;

% Status kualitas tiap hasil = penilaian terakhir yang sudah ada saat hasil dikeluarkan (sama dengan
% warna lampu GUI pada saat itu). Penilaian memakai 2 detik terakhir sinyal mentah.
bersihKualitas = false(nHasil, 1);
for k = 1:nHasil
    terakhir = find(qWaktu <= R.tHasil(k), 1, 'last');
    bersihKualitas(k) = ~isempty(terakhir) && qKategori(terakhir) == "baik";
end

%% ---- Metrik per hasil klasifikasi ----
hasil = struct();
hasil.bersih = metrik_biner(acuan(dinilai & bersihKualitas), R.prediksi(dinilai & bersihKualitas), ...
    R.skor(dinilai & bersihKualitas));
hasil.semua = metrik_biner(acuan(dinilai), R.prediksi(dinilai), R.skor(dinilai));

%% ---- Ringkasan di Command Window ----
tabelHasil = table((R.tHasil - tNol)/60, relAwal, relAkhir, R.nMasukan, R.dibentukUlang, R.paksa, ...
    R.skor, R.prediksi, acuan, periode, bersihKualitas, ...
    'VariableNames', {'menit_hasil', 'masukan_awal_s', 'masukan_akhir_s', 'n_sampel', 'dibentuk_ulang', ...
    'segmen_dipaksa', 'skor_sadar', 'prediksi', 'acuan', 'periode', 'lolos_kualitas'});

nPeriode = size(PERIODE_MENIT, 1);
dataPeriode = cell(nPeriode, 7);
for p = 1:nPeriode
    nP = sum(periode == p);
    mL = periode == p & bersihKualitas;
    nL = sum(mL);
    nB = sum(R.prediksi(mL) == PERIODE_LABEL(p));
    dataPeriode(p, :) = {char(PERIODE_NAMA(p)), nP, nL, nP - nL, ...
        sprintf('%.1f%%', 100*(nP - nL)/max(nP,1)), nB, sprintf('%.2f%%', 100*nB/max(nL,1))};
end
kolomPeriode = {'Periode', 'Dinilai', 'Lolos kualitas', 'Disaring', '% disaring', 'Benar (bersih)', '% benar'};

fprintf('\nUJI KLASIFIKASI REKAMAN PASIEN ANESTESI\n');
fprintf('Menit 0 = detik %.3f pada raw.csv | durasi diproses %.2f menit\n', tNol, (detik(end)-tNol)/60);
fprintf('Total hasil %d | di luar periode atau melintasi batas %d | dinilai %d\n\n', ...
    nHasil, sum(~dinilai), sum(dinilai));
disp(cell2table(dataPeriode, 'VariableNames', ...
    {'Periode', 'Dinilai', 'Lolos', 'Disaring', 'PersenDisaring', 'Benar', 'PersenBenar'}));

varian = {hasil.bersih, hasil.semua};
namaVarian = {'Per hasil, bersih (UTAMA)', 'Per hasil, tanpa pembersihan'};
for v = 1:numel(varian)
    cetak_metrik(namaVarian{v}, varian{v});
end

% Kemiripan dengan keluaran saat perekaman
teksKemiripan = 'klasifikasi.csv tidak ditemukan.';
berkasLangsung = fullfile(folderSesi, 'klasifikasi.csv');
if isfile(berkasLangsung)
    L = readtable(berkasLangsung);
    tL = double(L.detik(:));
    predL = double(strcmp(string(L.label), "Conscious"));
    cocok = 0; sama = 0;
    for k = 1:nHasil
        [selisih, j] = min(abs(tL - R.tHasil(k)));
        if selisih <= 1
            cocok = cocok + 1;
            sama = sama + (predL(j) == R.prediksi(k));
        end
    end
    hasil.kemiripanLabel = sama / max(cocok, 1);
    teksKemiripan = sprintf(['Kemiripan dengan klasifikasi.csv saat perekaman: %d dari %d hasil ulang punya ' ...
        'pasangan dalam 1 detik, label sama %.2f%% (hasil saat perekaman: %d).'], ...
        cocok, nHasil, 100*hasil.kemiripanLabel, numel(tL));
end
fprintf('\n%s\n', teksKemiripan);

%% ---- Gambar ----
gambar_skor(relAkhir/60, R.skor, R.prediksi, bersihKualitas, PERIODE_MENIT, PERIODE_LABEL, ...
    (detik(end)-tNol)/60, LEBAR_PANEL_MENIT, AMBANG_SADAR);

figure('Name', 'Confusion matrix', 'Color', 'w', 'Position', [150 150 950 430]);
tata = tiledlayout(1, 2, 'TileSpacing', 'loose', 'Padding', 'compact');
gambar_confusion(nexttile(tata), hasil.bersih, 'Data bersih (hasil utama)');
gambar_confusion(nexttile(tata), hasil.semua, 'Tanpa pembersihan (pembanding)');

gambar_tabel(varian, namaVarian, dataPeriode, kolomPeriode, teksKemiripan);

hasil.tabel = tabelHasil;
end


function y = skala_robust(x)
% (x - median) / IQR, sama dengan yang dipakai GUI.
x = double(x(:)).';
iq = iqr(x);
if iq > 0
    y = (x - median(x)) / iq;
else
    y = x - median(x);
end
y = single(y(:));
end


function m = metrik_biner(y, prediksi, skor)
% Kelas positif = Sadar (1).
m.TP = sum(y == 1 & prediksi == 1);
m.TN = sum(y == 0 & prediksi == 0);
m.FP = sum(y == 0 & prediksi == 1);
m.FN = sum(y == 1 & prediksi == 0);
m.n = numel(y);
m.akurasi = (m.TP + m.TN) / m.n;
m.precision = m.TP / (m.TP + m.FP);
m.recall = m.TP / (m.TP + m.FN);
m.spesifisitas = m.TN / (m.TN + m.FP);
m.f1 = 2*m.TP / (2*m.TP + m.FP + m.FN);
m.balancedAccuracy = (m.recall + m.spesifisitas) / 2;
m.akurasiSelaluTidakSadar = sum(y == 0) / m.n;
nPos = sum(y == 1);
nNeg = sum(y == 0);
if nPos > 0 && nNeg > 0
    peringkat = tiedrank(skor);
    m.rocAuc = (sum(peringkat(y == 1)) - nPos*(nPos+1)/2) / (nPos*nNeg);
else
    m.rocAuc = NaN;
end
end


function cetak_metrik(judul, m)
fprintf('\n== %s ==\n', judul);
fprintf('n = %d (Sadar %d, Tidak Sadar %d)\n', m.n, m.TP + m.FN, m.TN + m.FP);
fprintf('TN = %d | FP = %d | FN = %d | TP = %d\n', m.TN, m.FP, m.FN, m.TP);
fprintf('Akurasi           : %.4f  (selalu menjawab Tidak Sadar: %.4f)\n', m.akurasi, m.akurasiSelaluTidakSadar);
fprintf('Precision Sadar   : %.4f\n', m.precision);
fprintf('Recall Sadar      : %.4f\n', m.recall);
fprintf('Spesifisitas      : %.4f\n', m.spesifisitas);
fprintf('F1 Sadar          : %.4f\n', m.f1);
fprintf('Balanced accuracy : %.4f\n', m.balancedAccuracy);
fprintf('ROC-AUC           : %.4f\n', m.rocAuc);
end


function gambar_skor(menit, skor, prediksi, lolos, periodeMenit, periodeLabel, durasiMenit, lebar, ambang)
% Skor kesadaran terhadap waktu seperti grafik Classification Result pada GUI, satu panel per "lebar"
% menit. Titik diletakkan pada waktu akhir masukan model (batas segmen).
HIJAU = [0.20 0.65 0.30];
MERAH = [0.85 0.30 0.20];
nPanel = max(1, ceil(durasiMenit / lebar));
figure('Name', 'Skor kesadaran', 'Color', 'w', 'Position', [60 60 1300 min(900, 260*nPanel + 80)]);
tata = tiledlayout(nPanel, 1, 'TileSpacing', 'compact', 'Padding', 'compact');
for h = 1:nPanel
    ax = nexttile(tata);
    hold(ax, 'on');
    kiri = (h-1)*lebar;
    kanan = h*lebar;
    % Latar: abu-abu (transisi), lalu ditimpa periode acuan
    blok(ax, kiri, min(kanan, durasiMenit), [0.88 0.88 0.88]);
    for p = 1:size(periodeMenit, 1)
        if periodeLabel(p) == 1
            warna = [0.90 0.96 0.90];
        else
            warna = [0.99 0.91 0.90];
        end
        blok(ax, max(kiri, periodeMenit(p,1)), min([kanan, periodeMenit(p,2), durasiMenit]), warna);
    end
    yline(ax, ambang, '--', 'Color', [0.35 0.35 0.35]);
    dalam = menit >= kiri & menit < kanan;
    s1 = dalam & lolos & prediksi == 1;
    s0 = dalam & lolos & prediksi == 0;
    sx = dalam & ~lolos;
    h1 = plot(ax, titik(menit(s1)), titik(skor(s1)), 'o', 'MarkerSize', 4, 'MarkerFaceColor', HIJAU, 'MarkerEdgeColor', HIJAU);
    h0 = plot(ax, titik(menit(s0)), titik(skor(s0)), 'o', 'MarkerSize', 4, 'MarkerFaceColor', MERAH, 'MarkerEdgeColor', MERAH);
    hx = plot(ax, titik(menit(sx)), titik(skor(sx)), 'o', 'MarkerSize', 4, 'MarkerFaceColor', 'w', 'MarkerEdgeColor', [0.45 0.45 0.45]);
    xlim(ax, [kiri kanan]);
    ylim(ax, [-0.03 1.03]);
    xticks(ax, kiri:2:kanan);
    ylabel(ax, 'Skor Sadar');
    title(ax, sprintf('Menit %d sampai %d', kiri, kanan));
    set(ax, 'Layer', 'top');
    box(ax, 'on');
    if h == 1
        legend(ax, [h1 h0 hx], {'Prediksi Sadar', 'Prediksi Tidak Sadar', 'Disaring (kuning atau merah)'}, ...
            'Location', 'east');
    end
end
xlabel(tata, 'Waktu (menit)');
title(tata, {'Skor kesadaran hasil klasifikasi', ...
    'Latar hijau: acuan Sadar | latar merah: acuan Tidak Sadar | latar abu-abu: transisi (tidak dinilai)'});
end


function blok(ax, x1, x2, warna)
if x2 > x1
    patch(ax, [x1 x2 x2 x1], [-0.03 -0.03 1.03 1.03], warna, 'EdgeColor', 'none');
end
end


function v = titik(v)
% plot() tetap mengembalikan objek garis (untuk legenda) walau tidak ada data.
if isempty(v), v = NaN; end
end


function gambar_confusion(ax, m, judul)
C = [m.TN m.FP; m.FN m.TP];
persen = C ./ max(sum(C, 2), 1);     % persentase terhadap jumlah tiap kelas acuan
imagesc(ax, persen, [0 1]);
colormap(ax, [linspace(1, 0.12, 256)' linspace(1, 0.38, 256)' linspace(1, 0.65, 256)']);
nama = {'TN', 'FP'; 'FN', 'TP'};
for i = 1:2
    for j = 1:2
        if persen(i,j) > 0.5, warnaTeks = 'w'; else, warnaTeks = 'k'; end
        text(ax, j, i, sprintf('%s\n%d\n(%.2f%%)', nama{i,j}, C(i,j), 100*persen(i,j)), ...
            'HorizontalAlignment', 'center', 'FontSize', 12, 'FontWeight', 'bold', 'Color', warnaTeks);
    end
end
axis(ax, 'square');
set(ax, 'XTick', 1:2, 'XTickLabel', {'Tidak Sadar', 'Sadar'}, 'YTick', 1:2, ...
    'YTickLabel', {'Tidak Sadar', 'Sadar'}, 'TickLength', [0 0]);
xlabel(ax, 'Prediksi');
ylabel(ax, 'Acuan');
title(ax, sprintf('%s, n = %d', judul, m.n));
end


function gambar_tabel(varian, namaVarian, dataPeriode, kolomPeriode, teksKemiripan)
parameter = {'Jumlah data'; 'Data Sadar'; 'Data Tidak Sadar'; 'Akurasi'; 'Precision Sadar'; ...
    'Recall Sadar'; 'Spesifisitas'; 'F1-score Sadar'; 'Balanced accuracy'; 'ROC-AUC'; ...
    'Akurasi bila selalu menjawab Tidak Sadar'};
isi = cell(numel(parameter), numel(varian) + 1);
isi(:, 1) = parameter;
for v = 1:numel(varian)
    m = varian{v};
    isi(1:3, v+1) = {sprintf('%d', m.n); sprintf('%d', m.TP + m.FN); sprintf('%d', m.TN + m.FP)};
    nilai = [m.akurasi m.precision m.recall m.spesifisitas m.f1 m.balancedAccuracy m.rocAuc ...
        m.akurasiSelaluTidakSadar];
    for k = 1:numel(nilai)
        isi{k+3, v+1} = sprintf('%.4f', nilai(k));
    end
end

f = figure('Name', 'Parameter pengujian', 'Color', 'w', 'Position', [200 120 1180 520]);
label_teks(f, [0.02 0.93 0.96 0.05], 'Parameter pengujian');
uitable(f, 'Data', isi, 'ColumnName', [{'Parameter'} namaVarian], 'RowName', {}, ...
    'Units', 'normalized', 'Position', [0.02 0.43 0.96 0.50], ...
    'ColumnWidth', {320, 360, 360});
label_teks(f, [0.02 0.34 0.96 0.05], 'Penyaringan dan ketepatan tiap periode (per hasil klasifikasi)');
uitable(f, 'Data', dataPeriode, 'ColumnName', kolomPeriode, 'RowName', {}, ...
    'Units', 'normalized', 'Position', [0.02 0.12 0.96 0.22], ...
    'ColumnWidth', {160, 110, 120, 110, 110, 130, 110});
label_teks(f, [0.02 0.02 0.96 0.07], teksKemiripan);
end


function label_teks(f, posisi, teks)
uicontrol(f, 'Style', 'text', 'Units', 'normalized', 'Position', posisi, 'String', teks, ...
    'FontWeight', 'bold', 'BackgroundColor', 'w', 'HorizontalAlignment', 'left');
end
