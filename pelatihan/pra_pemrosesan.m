function [eegBersih, tahap] = pra_pemrosesan(eegMentah, fs)
% PRA_PEMROSESAN  Membersihkan sinyal EEG dataset sebelum segmentasi.
%   [eegBersih, tahap] = pra_pemrosesan(eegMentah, fs)
%   tahap berisi sinyal sesudah notch dan sesudah bandpass (untuk visualisasi)
%   1. notch IIR 50 Hz (pole-zero, lebar 0,6 Hz) untuk interferensi listrik
%   2. bandpass Butterworth orde 6, 0,5-63 Hz (filtfilt, tanpa geser fase)
%   3. koreksi DC offset (dikurangi nilai rata-rata)

NOTCH_F0    = 50;
NOTCH_WIDTH = 0.6;
BP_HZ       = [0.5 63];
ORDE_BP     = 6;
fn = fs / 2;                                   % frekuensi Nyquist

% Rancangan notch: dua titik nol tepat di 50 Hz, kutub di dekatnya
nolNotch   = [exp(1j*pi*NOTCH_F0/fn), exp(-1j*pi*NOTCH_F0/fn)];
kutubNotch = (1 - pi*NOTCH_WIDTH/fs) * nolNotch;
bNotch = real(poly(nolNotch));
aNotch = real(poly(kutubNotch));
bNotch = bNotch / (sum(bNotch) / sum(aNotch)); % penguatan DC = 1

% Rancangan bandpass Butterworth
[bBp, aBp] = butter(ORDE_BP, BP_HZ / fn, 'bandpass');

eegNotch  = filtfilt(bNotch, aNotch, double(eegMentah(:)));   % 1. notch 50 Hz
eegBp     = filtfilt(bBp, aBp, eegNotch);                      % 2. bandpass
eegBersih = eegBp - mean(eegBp);                               % 3. DC offset
tahap = struct('notch', eegNotch, 'bandpass', eegBp);          % hasil tiap tahap
end
