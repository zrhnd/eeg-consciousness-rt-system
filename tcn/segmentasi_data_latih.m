function seg_info = segmentasi_data_latih(eeg, Fs)
% Segmentasi adaptif CTXSEG pada satu rekaman data latih. Jendela uji-t sepanjang 8 detik (1.024 sampel
% pada 128 Hz, menyamai jumlah sampel window pada Walther et al., 2023), langkah 1 sampel, alpha 0,1.
% Algoritmenya berasal dari penelitian segmentasi adaptif pada kelompok riset yang sama
% (Segmentasi_ctxseg.m, riwayat repositori ini, commit 3662b14).
%
% eeg      : sinyal hasil prapemrosesan.
% Fs       : laju sampling (128 Hz).
% seg_info : struct berisi start, stop, dan length tiap segmen (dalam sampel).

ALPHA = 0.1;
W     = 8 * Fs;   % panjang jendela uji-t, bukan panjang segmen keluaran
S     = 1;

x = eeg(:)';
N = length(x);
boundaries = false(1, N);
ham = hamming(W)';
half = floor(W/2) + 1;
dof = floor(W / 2);
t_thresh = tinv(1 - ALPHA/2, dof);
lfftm = @(pos) log(abs(fft(x(pos:pos+W-1) .* ham)) + 1e-12);

% Jendela referensi pertama
r  = 1;
wr = lfftm(r);
wr = wr(1:half);

% Geser jendela uji dan tentukan batas segmen
for t_pos = (1 + S) : S : (N - W + 1)
    wt = lfftm(t_pos);
    wt = wt(1:half);
    d  = wr - wt;
    dm = mean(d);
    sd = std(d, 0);
    if sd == 0, continue; end
    t_stat = dm / (sd / sqrt(half));
    is_valid = (r + S) <= t_pos;
    if is_valid && abs(t_stat) > t_thresh
        b = t_pos + W - 1;
        if b <= N
            boundaries(b) = true;
        end
        r = b + 1;
        if r + W - 1 <= N
            wr = lfftm(r);
            wr = wr(1:half);
        else
            break
        end
    end
end

% Bentuk daftar segmen dari batas yang diperoleh
bnd_pos = find(boundaries);
seg_info = struct('start',{},'stop',{},'length',{});
seg_start = 1;
for i = 1:length(bnd_pos)
    seg_info(i).start  = seg_start;
    seg_info(i).stop   = bnd_pos(i);
    seg_info(i).length = bnd_pos(i) - seg_start + 1;
    seg_start = bnd_pos(i) + 1;
end
if seg_start <= N
    seg_info(end+1).start  = seg_start;
    seg_info(end).stop     = N;
    seg_info(end).length   = N - seg_start + 1;
end

end
