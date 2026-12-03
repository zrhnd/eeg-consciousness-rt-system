function seg = bentuk_segmen(eeg, bis, label, infoSegmen, W, fs, nomorCase)
% BENTUK_SEGMEN  Memotong sinyal sesuai batas CTXSEG, memberi label setiap
% segmen, lalu menormalisasinya dengan robust scaling.
%   seg = bentuk_segmen(eeg, bis, label, infoSegmen, W, fs, nomorCase)
%   eeg, bis, label : sinyal satu case (hasil pra-pemrosesan dan pelabelan)
%   infoSegmen      : keluaran kedua ctxseg()
%   W               : panjang eeg_win (sampel), dipotong atau ditambah nol
%   seg             : struct array, satu elemen per segmen

seg = struct('case_id', {}, 'seg_idx', {}, 'eeg_seg', {}, 'eeg_win', {}, ...
             'len_detik', {}, 'bis_median', {}, 'label', {}, 'start', {}, 'stop', {});
for i = 1:numel(infoSegmen)
    i1 = infoSegmen(i).start;
    i2 = infoSegmen(i).stop;
    eegSeg  = eeg(i1:i2);
    eegNorm = normalisasi_robust(eegSeg);

    % Panjang disamakan W sampel: dipotong jika lebih, ditambah nol jika kurang
    eegWin = zeros(1, W);
    n = min(numel(eegNorm), W);
    eegWin(1:n) = eegNorm(1:n);

    seg(i).case_id    = nomorCase;
    seg(i).seg_idx    = i;
    seg(i).eeg_seg    = eegSeg(:);          % sebelum normalisasi
    seg(i).eeg_win    = eegWin(:);          % sesudah normalisasi
    seg(i).len_detik  = numel(eegSeg) / fs;
    seg(i).bis_median = median(bis(i1:i2));
    seg(i).label      = label_segmen(label(i1:i2));
    seg(i).start      = i1;
    seg(i).stop       = i2;
end
end
