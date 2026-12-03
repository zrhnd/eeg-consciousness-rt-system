function eeg_final = prapemrosesan_data_latih(eeg_raw, Fs)
% Prapemrosesan sinyal EEG data latih: filter notch IIR 50 Hz, bandpass Butterworth orde 6 pada
% 0,5 sampai 63 Hz, lalu koreksi DC offset. Kedua filter diterapkan dengan filtfilt (tanpa geseran fase).
%
% eeg_raw   : sinyal EEG mentah satu rekaman (vektor kolom).
% Fs        : laju sampling yang dipakai untuk merancang filter (128 Hz).
% eeg_final : sinyal hasil prapemrosesan.

NOTCH_F0    = 50;
NOTCH_WIDTH = 0.6;
BP_HZ       = [0.5 63];
fn = Fs / 2;

% Desain notch IIR: zero pada lingkaran satuan, pole sedikit di dalamnya
freqRatio  = NOTCH_F0 / fn;
notchZeros = [exp(1j*pi*freqRatio), exp(-1j*pi*freqRatio)];
r_pole     = 1 - (pi * NOTCH_WIDTH / Fs);
notchPoles = r_pole * notchZeros;
b_notch    = real(poly(notchZeros));
a_notch    = real(poly(notchPoles));
gain_dc    = sum(b_notch) / sum(a_notch);
b_notch    = b_notch / gain_dc;          % normalisasi penguatan

% Desain bandpass Butterworth orde 6
[b_bp, a_bp] = butter(6, BP_HZ / fn, 'bandpass');

% Penerapan filter dan koreksi DC offset
eeg_notch = filtfilt(b_notch, a_notch, eeg_raw);
eeg_filt  = filtfilt(b_bp, a_bp, eeg_notch);
eeg_final = eeg_filt - mean(eeg_filt);

end
