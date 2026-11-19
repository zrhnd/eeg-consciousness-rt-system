function eegBersih = pra_pemrosesan_cepat(eegMentah, fsAsli)

FS_TARGET   = 128;
NOTCH_F0    = 50;
NOTCH_WIDTH = 0.6;
BP_HZ       = [0.5 63];
ORDE_BP     = 6;

eeg = isiTakFinit(double(eegMentah(:)).');

if abs(fsAsli - FS_TARGET) > 1e-6
    n_target = round(numel(eeg) / fsAsli * FS_TARGET);
    eeg = resample_fft_cepat(eeg, n_target);
end

% Koefisien kedua filter tidak pernah berubah, jadi dirancang SEKALI lalu
% disimpan: fungsi ini dipanggil tiap siklus 0,25 s di GUI live.
persistent b_notch a_notch b_bp a_bp
fn = FS_TARGET / 2;
if isempty(b_notch)
    freqRatio  = NOTCH_F0 / fn;
    notchZeros = [exp(1j*pi*freqRatio), exp(-1j*pi*freqRatio)];
    r_pole     = 1 - (pi * NOTCH_WIDTH / FS_TARGET);
    notchPoles = r_pole * notchZeros;
    b_notch = real(poly(notchZeros));
    a_notch = real(poly(notchPoles));
    b_notch = b_notch / (sum(b_notch) / sum(a_notch));
    [b_bp, a_bp] = butter(ORDE_BP, BP_HZ / fn, 'bandpass');
end

% ===== Tahap 1: notch 50 Hz pole-zero (sama dengan acuan) =====
eeg = filtfilt(b_notch, a_notch, eeg);

% ===== Tahap 2: bandpass Butterworth orde 6 (pengganti bandpass bawaan) =====
eeg = filtfilt(b_bp, a_bp, eeg);

% ===== Tahap 3: koreksi DC offset =====
eegBersih = eeg - mean(eeg);
end


function y = resample_fft_cepat(x, num)
% Salinan resample_fft_rt() di pra_pemrosesan_realtime.m.
    x = x(:).';
    n_x = numel(x);
    if num == n_x, y = x; return; end

    s_fac = n_x / num;
    m  = min(num, n_x);
    m2 = floor(m/2) + 1;

    Xf = fft(x);
    Xf = Xf(1:floor(n_x/2)+1);
    Xf = Xf(1:m2);

    if mod(m, 2) == 0
        if num < n_x
            Xf(m/2 + 1) = Xf(m/2 + 1) * 2;
        else
            Xf(m/2 + 1) = Xf(m/2 + 1) * 0.5;
        end
    end

    y = irfft_cepat(Xf / s_fac, num);
end


function y = irfft_cepat(Xpos, n)
% Salinan irfft_numpy_rt() di pra_pemrosesan_realtime.m.
    separuh = floor(n/2) + 1;
    Xp = zeros(1, separuh);
    k  = min(numel(Xpos), separuh);
    Xp(1:k) = Xpos(1:k);

    Y = zeros(1, n);
    Y(1:separuh) = Xp;
    if mod(n, 2) == 0
        Y(separuh+1:n) = conj(Xp(separuh-1:-1:2));
    else
        Y(separuh+1:n) = conj(Xp(separuh:-1:2));
    end

    y = real(ifft(Y));
end


function x = isiTakFinit(x)
% Sampel NaN/Inf dari aliran (paket Muse/BlueMuse yang hilang) diisi
% interpolasi linear dari tetangga finitnya. filtfilt menolak masukan
% tak-finit ("Expected input signal to be finite") sehingga satu sampel
% rusak saja menghentikan timer GUI selama sampel itu masih di buffer.
    rusak = ~isfinite(x);
    if ~any(rusak), return; end
    if all(rusak), x(:) = 0; return; end
    x(rusak) = NaN;
    x = fillmissing(x, 'linear', 'EndValues', 'nearest');
end
