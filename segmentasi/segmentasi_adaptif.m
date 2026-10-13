function [X, tEnd, selesai, uji, ujiAkhir] = segmentasi_adaptif(eegBersih, fs)
% Segmentasi CTXSEG persis implementasi asli github.com/johnsonjzhou/ctxseg
% (src/ctxseg/segment.py + seg_ttest.h), dengan ukuran jendela eksperimen
% paper: w = 0,5 detik (win_size = 0.5 * SFREQ), stride s = 1.
%
% Bedanya dengan segmentasi_realtime.m (w = 5 detik, salinan
% Segmentasi_ctxseg.m) -- berkas itu TIDAK diubah:
%   1. w = 0,5 detik, bukan 5 detik. Panjang segmen minimum CTXSEG memang
%      w + s, jadi dengan w = 5 detik hampir semua segmen jadi ~5 detik.
%      Dengan w = 0,5 detik panjangnya ditentukan isi sinyal.
%   2. Jendela Hamming PERIODIK, seperti scipy get_window('hamming', w).
%   3. Batas di t + w (sampel SESUDAH jendela uji, indeks 0) dan referensi
%      baru di b + 1, seperti seg_ttest.h.
%
% Batasnya identik dengan C:\Skripsi\data\Segmentasi_adaptive.m (diuji pada
% case1-3 penuh: 5315 / 6700 / 20532 batas, semuanya sama).
%
% Keluaran sama dengan segmentasi_realtime.m, supaya GUI cukup mengganti nama
% fungsi. Segmen yang lebih pendek dari MIN_LEN tetap dikembalikan -- yang
% memutuskan cara mengklasifikasinya adalah pemanggil.

W_SEC = 0.5;
ALPHA = 0.1;   % ALPHA_BEST skripsi
S     = 1;
W     = round(W_SEC * fs);   % 64 sampel @128 Hz

X = cell(0, 1);
tEnd = zeros(0, 1);
selesai = false(0, 1);
uji = zeros(0, 3);
ujiAkhir = [NaN NaN NaN];

eeg = double(eegBersih(:)).';
if numel(eeg) < W + S + 1   % belum ada satu pun uji yang sah
    return
end

[boundaries, seg_info, ujiBatas, ujiAkhir] = ctxseg_github(eeg, W, S, ALPHA);

for i = 1:numel(seg_info)
    i1 = seg_info(i).start;
    i2 = seg_info(i).stop;
    eeg_seg = eeg(i1:i2);

    % ====== ROBUST SCALING: (x - median) / IQR ======
    med_seg = median(eeg_seg);
    iqr_seg = iqr(eeg_seg);
    if iqr_seg > 0
        eeg_scaled = (eeg_seg - med_seg) / iqr_seg;
    else
        eeg_scaled = eeg_seg - med_seg;
    end

    X{end+1, 1} = single(eeg_scaled(:)); %#ok<AGROW>
    tEnd(end+1, 1) = i2 / fs; %#ok<AGROW>
    selesai(end+1, 1) = boundaries(i2); %#ok<AGROW>

    k = find(ujiBatas(:, 1) == i2, 1);
    if isempty(k)
        uji(end+1, :) = [NaN NaN NaN]; %#ok<AGROW>
    else
        uji(end+1, :) = ujiBatas(k, 2:4); %#ok<AGROW>
    end
end
end


function [boundaries, seg_info, ujiBatas, ujiAkhir] = ctxseg_github(x, w, s, alpha)
% Port seg_ttest.h (mesin bawaan 'c'). Indeks t, r, b di sini berbasis 0
% seperti aslinya; diubah ke indeks MATLAB hanya saat mengambil sampel.
    N = numel(x);
    boundaries = false(1, N);
    ujiBatas = zeros(0, 4);   % [posisi batas (indeks 1), p, rataRef, rataTest]
    ujiAkhir = [NaN NaN NaN];
    win  = hamming(w, 'periodic').';
    nfft = floor(w/2) + 1;
    dof  = floor(w/2);
    t_thresh = tinv(1 - alpha/2, dof);
    lfftm = @(p) subsref(log(abs(fft(x(p+1 : p+w) .* win)) + 1e-12), ...
                         substruct('()', {1:nfft}));
    tAkhir = NaN; mRef = NaN; mTest = NaN;   % uji terakhir, untuk tampilan
    r = 0;
    wr = lfftm(r);
    for t = s : (N - w - 1)              % for (t = S; t < N - W; t++)
        if t < r + s                     % sesudah batas, tunggu sampai t = r + s
            continue
        end
        wt = lfftm(t);
        d  = wr - wt;
        t_stat = mean(d) / (std(d, 0) / sqrt(nfft));
        tAkhir = t_stat; mRef = mean(wr); mTest = mean(wt);
        if abs(t_stat) > t_thresh
            b = t + w;
            boundaries(b + 1) = true;
            ujiBatas(end+1, :) = [b + 1, 2 * (1 - tcdf(abs(t_stat), dof)), mRef, mTest]; %#ok<AGROW>
            r = b + 1;
            if r + w > N
                break                    % jendela referensi baru belum lengkap
            end
            wr = lfftm(r);
        end
    end
    if ~isnan(tAkhir)
        ujiAkhir = [2 * (1 - tcdf(abs(tAkhir), dof)), mRef, mTest];
    end

    bnd = find(boundaries);
    seg_info = struct('start', {}, 'stop', {}, 'length', {});
    mulai = 1;
    for i = 1:numel(bnd)
        seg_info(i).start  = mulai;
        seg_info(i).stop   = bnd(i);
        seg_info(i).length = bnd(i) - mulai + 1;
        mulai = bnd(i) + 1;
    end
    if mulai <= N
        seg_info(end+1).start = mulai;
        seg_info(end).stop    = N;
        seg_info(end).length  = N - mulai + 1;
    end
end
