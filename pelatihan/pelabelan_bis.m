function label = pelabelan_bis(bis, bisBawah, bisAtas)
% PELABELAN_BIS  Label kesadaran setiap sampel berdasarkan nilai BIS.
%   label = pelabelan_bis(bis, bisBawah, bisAtas)
%    1 : Sadar        (BIS > bisAtas)
%    0 : Tidak Sadar  (0 <= BIS < bisBawah)
%   -1 : transisi     (bisBawah <= BIS <= bisAtas)
%   -2 : BIS tidak valid (nilai negatif dari monitor)

label = -1 * ones(size(bis));
label(bis < 0)                   = -2;
label(bis >= 0 & bis < bisBawah) =  0;
label(bis > bisAtas)             =  1;
end
