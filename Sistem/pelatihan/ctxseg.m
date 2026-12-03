function [batas, segmen] = ctxseg(x, w, s, alpha)
% CTXSEG  Segmentasi adaptif (Zhou et al., 2026, Algorithm 1).
%   [batas, segmen] = ctxseg(x, w, s, alpha)
%   Spektrum log|FFT| jendela referensi dibandingkan dengan jendela uji
%   memakai paired t-test. Jika p < alpha, batas segmen ditetapkan dan
%   jendela referensi dipindah ke sampel sesudah batas; jika tidak, jendela
%   uji digeser s sampel.
%   x      : sinyal EEG bersih          w : lebar jendela (sampel)
%   s      : pergeseran (sampel)        alpha : taraf signifikansi
%   batas  : vektor logika, true pada posisi batas segmen
%   segmen : struct start/stop/length setiap segmen

x = x(:).';
N = numel(x);
jendela   = hamming(w).';
nSpektrum = floor(w/2) + 1;              % setengah spektrum FFT
dof       = floor(w/2);                  % derajat kebebasan uji-t
tKritis   = tinv(1 - alpha/2, dof);      % |t| > tKritis setara dengan p < alpha
spektrum  = @(p) log_spektrum(x(p : p+w-1), jendela, nSpektrum);

batas = false(1, N);
r  = 1;                                  % awal jendela referensi
wr = spektrum(r);
for t = 1+s : s : N-w+1                  % awal jendela uji
    if t < r + s, continue; end          % jendela uji dimulai s sampel sesudah referensi
    wt = spektrum(t);
    d  = wr - wt;                        % selisih berpasangan tiap bin frekuensi
    sd = std(d);
    if sd == 0, continue; end
    tStat = mean(d) / (sd / sqrt(nSpektrum));
    if abs(tStat) > tKritis              % karakteristik berbeda -> batas segmen
        b = t + w - 1;                   % akhir jendela uji
        batas(b) = true;
        r = b + 1;                       % jendela referensi baru
        if r + w - 1 > N, break; end
        wr = spektrum(r);
    end
end

% Bentuk segmen dari seluruh batas yang ditemukan
posisiBatas = find(batas);
segmen = struct('start', {}, 'stop', {}, 'length', {});
mulai = 1;
for i = 1:numel(posisiBatas)
    segmen(i).start  = mulai;
    segmen(i).stop   = posisiBatas(i);
    segmen(i).length = posisiBatas(i) - mulai + 1;
    mulai = posisiBatas(i) + 1;
end
if mulai <= N
    segmen(end+1).start = mulai;
    segmen(end).stop    = N;
    segmen(end).length  = N - mulai + 1;
end
end


function sp = log_spektrum(potongan, jendela, n)
% Jendela Hamming -> FFT -> log magnitudo, diambil setengah spektrum.
sp = log(abs(fft(potongan .* jendela)) + 1e-12);
sp = sp(1:n);
end
