function labelSegmen = label_segmen(labelSampel)
% LABEL_SEGMEN  Label satu segmen = label sampel yang paling banyak (mayoritas).
%   labelSegmen = label_segmen(labelSampel)
%   Hasil: 1 (Sadar), 0 (Tidak Sadar), atau -1 (transisi, tidak dipakai).

nSadar    = sum(labelSampel == 1);
nTidak    = sum(labelSampel == 0);
nTransisi = sum(labelSampel == -1);

if nTidak >= nSadar && nTidak >= nTransisi
    labelSegmen = 0;
elseif nSadar >= nTidak && nSadar >= nTransisi
    labelSegmen = 1;
else
    labelSegmen = -1;
end
end
