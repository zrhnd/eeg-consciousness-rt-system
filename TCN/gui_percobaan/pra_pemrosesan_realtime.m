function eegBersih = pra_pemrosesan_realtime(eegMentah, fsAsli)
% Pra-pemrosesan SATU rekaman EEG mentah jadi sinyal bersih 128 Hz --
% replikasi jalur FIR_BP matlab/prapemrosesan.m (notch band-stop FIR +
% bandpass satu tahap, sama seperti windows_fir_bp.mat yang melatih
% model final), ditulis ulang sebagai fungsi berdiri sendiri supaya bisa
% dipanggil di luar prapemrosesan.m (mis. GUI/skrip pengujian).
%
% eegMentah: vektor EEG satu kanal (AF7), laju ASLI (belum 128 Hz).
% fsAsli: laju sampling ASLI eegMentah (Hz). Untuk data BIS (pengujian
%         ini), dihitung DI LUAR fungsi ini dari numel(EEG)/(numel(bis)*5)
%         (lihat matlab/prapemrosesan.m); untuk jalur live nanti berasal
%         dari metadata stream LSL -- makanya jadi parameter, bukan
%         dihitung di dalam fungsi ini.
%
% Urutan: resample ke 128 Hz (FFT, padanan scipy.signal.resample -- BUKAN
% resample() bawaan MATLAB, supaya identik dengan data latih) -> notch FIR
% band-stop 49-51 Hz -> bandpass 0,5-63 Hz satu tahap -> koreksi DC offset.
% Segmentasi (pemotongan jadi window) SENGAJA TIDAK di sini -- lihat
% segmentasi_realtime.m.

FS_TARGET = 128;
BANDSTOP_LO = 49.0; BANDSTOP_HI = 51.0; BANDSTOP_TRANS = 1.0;
PASCA_LO = 0.5; PASCA_HI = 63.0;

eegMentah = double(eegMentah(:)).';

n_target = round(numel(eegMentah) / fsAsli * FS_TARGET);
eeg = resample_fft_rt(eegMentah, n_target);

eeg = bandstop_fir_rt(eeg, FS_TARGET, BANDSTOP_LO, BANDSTOP_HI, BANDSTOP_TRANS);
eeg = bandpass(eeg, [PASCA_LO PASCA_HI], FS_TARGET);

eegBersih = eeg - mean(eeg);
end


function y = resample_fft_rt(x, num)
% Padanan scipy.signal.resample(x, num) berbasis FFT -- salinan persis
% resample_fft() di matlab/prapemrosesan.m, supaya hasilnya identik
% dengan data yang melatih model.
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

    y = irfft_numpy_rt(Xf / s_fac, num);
end


function y = irfft_numpy_rt(Xpos, n)
% Padanan numpy.fft.irfft(Xpos, n) -- salinan persis irfft_numpy() di
% matlab/prapemrosesan.m.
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


function y = bandstop_fir_rt(x, fs, lo, hi, trans_hz)
% Salinan persis bandstop_fir() di matlab/prapemrosesan.m -- orde FIR
% dari lebar transisi (aturan Harris), dibulatkan ganjil.
    n_tap = ceil(3.3 * fs / trans_hz);
    if mod(n_tap, 2) == 0, n_tap = n_tap + 1; end
    b = fir1(n_tap - 1, [lo hi] / (fs/2), 'stop');
    y = filtfilt(b, 1, x);
end
