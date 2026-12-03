function labelSegmen = pelabelan_data_latih(bis_raw, jumlahSampel, seg_info)
% Pelabelan segmen berdasarkan nilai BIS dengan skema tiga zona:
%   BIS < 65        : Tidak Sadar (0)
%   65 <= BIS <= 85 : zona transisi
%   BIS > 85        : Sadar (1)
% Nilai BIS negatif adalah sentinel kesalahan alat. Label segmen ditentukan dari kelompok yang sampelnya
% paling banyak. Segmen yang didominasi zona transisi atau sentinel diberi label -1 dan tidak dipakai
% pada pelatihan.
%
% bis_raw      : deret nilai BIS satu rekaman.
% jumlahSampel : jumlah sampel EEG rekaman tersebut.
% seg_info     : batas segmen dari segmentasi_data_latih.
% labelSegmen  : vektor label, satu nilai per segmen.

BIS_BAWAH = 65;
BIS_ATAS  = 85;

% Deret BIS disamakan panjangnya dengan EEG (nearest neighbor)
bis = interp1(linspace(0,1,length(bis_raw)), bis_raw, ...
              linspace(0,1,jumlahSampel), 'nearest', 'extrap');
bis = bis(:);

% Label tiap sampel
label = -1 * ones(size(bis));
label(bis < 0)                    = -2;  % sentinel
label(bis >= 0 & bis < BIS_BAWAH) =  0;  % Tidak Sadar
label(bis > BIS_ATAS)             =  1;  % Sadar

% Label tiap segmen
labelSegmen = zeros(numel(seg_info), 1);
for i = 1:numel(seg_info)
    lbl_seg = label(seg_info(i).start:seg_info(i).stop);
    n_s  = sum(lbl_seg == 1);
    n_ts = sum(lbl_seg == 0);
    n_tr = sum(lbl_seg == -1 | lbl_seg == -2);
    if n_ts >= n_s && n_ts >= n_tr
        labelSegmen(i) = 0;
    elseif n_s >= n_ts && n_s >= n_tr
        labelSegmen(i) = 1;
    else
        labelSegmen(i) = -1;
    end
end

end
