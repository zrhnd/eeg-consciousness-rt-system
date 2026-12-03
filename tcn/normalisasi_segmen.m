function eeg_scaled = normalisasi_segmen(eeg_seg)
% Normalisasi robust scaling pada satu segmen: dikurangi median, lalu dibagi interquartile range (IQR).
% Jika IQR bernilai nol, segmen hanya dikurangi median.

med_seg = median(eeg_seg);
iqr_seg = iqr(eeg_seg);
if iqr_seg > 0
    eeg_scaled = (eeg_seg - med_seg) / iqr_seg;
else
    eeg_scaled = eeg_seg - med_seg;
end

end
