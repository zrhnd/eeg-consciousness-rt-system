function [X, tEnd] = segmentasi_realtime(eegBersih, fs)
% Potong sinyal BERSIH (sudah lewat pra_pemrosesan_realtime.m, laju fs)
% jadi window 30 detik bergeser 5 detik, masing-masing dinormalisasi
% robust -- TIDAK ada label di sini (segmentasi murni). Ini pengganti
% SEMENTARA posisi CTXSEG (segmentasi adaptif milik teman satu kelompok
% riset) sampai bentuk serah-terima resminya disepakati -- kalau nanti
% sudah siap, fungsi inilah yang diganti, pra_pemrosesan_realtime.m dan
% klasifikasi_window.m tidak perlu disentuh.
%
% eegBersih: vektor sinyal bersih 128 Hz (baris/kolom, akan diratakan).
% fs: laju sampling eegBersih (Hz) -- 128 kalau berasal dari
%     pra_pemrosesan_realtime.m.
%
% Keluaran:
%   X: matriks (nWindow x 3840), tiap baris satu window ternormalisasi,
%      siap dipakai klasifikasi_window.m.
%   tEnd: waktu (detik sejak awal sinyal) ujung tiap window.

WINDOW_S = 30; STEP_S = 5;
win_n  = round(WINDOW_S * fs);
step_n = round(STEP_S * fs);

eegBersih = double(eegBersih(:)).';
n = numel(eegBersih);
n_kandidat = floor((n - win_n) / step_n) + 1;
if n_kandidat < 1
    X = zeros(0, win_n, 'single');
    tEnd = zeros(0, 1);
    return
end

X = zeros(n_kandidat, win_n, 'single');
tEnd = zeros(n_kandidat, 1);

for w = 1:n_kandidat
    i0 = (w-1) * step_n + 1;
    i1 = i0 + win_n - 1;
    seg = eegBersih(i0:i1);

    % Normalisasi robust: (x - median) / IQR, konvensi numpy -- sama
    % seperti segmentasi_label() di matlab/prapemrosesan.m.
    med = median(seg);
    iqrSeg = iqr_numpy_rt(seg);
    if iqrSeg > 0
        seg = (seg - med) / iqrSeg;
    else
        seg = seg - med;
    end

    X(w, :) = single(seg);
    tEnd(w) = i1 / fs;
end
end


function d = iqr_numpy_rt(x)
% Salinan persis iqr_numpy() di matlab/prapemrosesan.m -- konvensi numpy
% (method='linear'), BUKAN prctile()/iqr() bawaan MATLAB.
    xs = sort(x(:));
    d  = persentil_rt(xs, 75) - persentil_rt(xs, 25);
end


function v = persentil_rt(xs, p)
% Salinan persis persentil_dari_terurut() di matlab/prapemrosesan.m.
    n = numel(xs);
    if n == 1, v = xs(1); return; end
    pos  = (p/100) * (n - 1);
    lo   = floor(pos);
    frac = pos - lo;
    if lo >= n - 1
        v = xs(n);
    else
        v = xs(lo+1) + frac * (xs(lo+2) - xs(lo+1));
    end
end
