function y = normalisasi_robust(x)
% NORMALISASI_ROBUST  Robust scaling: dikurangi median lalu dibagi IQR.
%   y = normalisasi_robust(x)
%   Median dan IQR dihitung dari segmen itu sendiri. Jika IQR = 0 (sinyal
%   datar), segmen hanya dikurangi median agar tidak terjadi pembagian nol.

x = double(x);
iqrX = iqr(x);
if iqrX > 0
    y = (x - median(x)) / iqrX;
else
    y = x - median(x);
end
end
