function m = evaluasi_batas(batasAcuan, batasDeteksi, N, fs, nToleransi)
% EVALUASI_BATAS  Metrik batas segmen Zhou et al. (2026).
%   m = evaluasi_batas(batasAcuan, batasDeteksi, N, fs, nToleransi)
%   batasAcuan   : indeks batas ground truth (perubahan label BIS)
%   batasDeteksi : indeks batas hasil CTXSEG
%   N            : panjang sinyal (sampel)
%   nToleransi   : toleransi pencocokan untuk Similarity (sampel)
%   m.count, m.delay (detik), m.sensitivity, m.similarity

acuan  = sort(batasAcuan(:)).';
deteksi = sort(batasDeteksi(:)).';

m.count       = numel(deteksi);
m.delay       = hitung_delay(acuan, deteksi, N, fs);
m.sensitivity = hitung_sensitivity(acuan, deteksi, fs);
m.similarity  = hitung_similarity(acuan, deteksi, nToleransi);
end


function delay = hitung_delay(acuan, deteksi, N, fs)
% Rata-rata jarak dari setiap batas acuan ke batas deteksi pertama sesudahnya.
if isempty(acuan), delay = 0; return; end
tAcuan   = (acuan - 1) / fs;
tDeteksi = [(deteksi - 1) / fs, N / fs];
jarak = zeros(size(tAcuan));
for i = 1:numel(tAcuan)
    j = find(tDeteksi >= tAcuan(i), 1, 'first');
    if isempty(j), j = numel(tDeteksi); end
    jarak(i) = tDeteksi(j) - tAcuan(i);
end
delay = mean(jarak);
end


function sens = hitung_sensitivity(acuan, deteksi, fs)
% Proporsi batas acuan yang diikuti sedikitnya satu batas deteksi.
if isempty(acuan),  sens = 1; return; end
if isempty(deteksi), sens = 0; return; end
tAcuan   = (acuan - 1) / fs;
tDeteksi = (deteksi - 1) / fs;
pasangan = zeros(size(tDeteksi));
for i = 1:numel(tDeteksi)
    j = find(tAcuan > tDeteksi(i), 1, 'first') - 1;
    if isempty(j), j = numel(tAcuan); end
    pasangan(i) = j;
end
pasangan = unique(pasangan(pasangan >= 1));
sens = numel(pasangan) / numel(tAcuan);
end


function sim = hitung_similarity(acuan, deteksi, nToleransi)
% Pendekatan boundary similarity: F1 pencocokan batas dalam toleransi.
if isempty(acuan) && isempty(deteksi), sim = 1; return; end
if isempty(acuan) || isempty(deteksi), sim = 0; return; end
terpakai = false(size(deteksi));
cocok = 0;
for i = 1:numel(acuan)
    [dMin, j] = min(abs(deteksi - acuan(i)));
    if dMin <= nToleransi && ~terpakai(j)
        cocok = cocok + 1;
        terpakai(j) = true;
    end
end
presisi = cocok / numel(deteksi);
recall  = cocok / numel(acuan);
if presisi + recall > 0
    sim = 2 * presisi * recall / (presisi + recall);
else
    sim = 0;
end
end
