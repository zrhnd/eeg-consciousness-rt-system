function mulai(pilihan)
% MULAI  Titik masuk sistem klasifikasi kesadaran berbasis CTXSEG dan TCN.
%   mulai            menampilkan menu pilihan
%   mulai('gui')     GUI real-time (Muse 2 -> BlueMuse -> LSL -> MATLAB)
%   mulai('replay')  GUI replay untuk pengujian dengan rekaman Muse 2
%   mulai('latih')   jalur pelatihan dengan dataset EEG-BIS 24 case
%
%   Seluruh berkas yang dibutuhkan berada di dalam folder ini:
%   data\dataset (case*.mat), data\rekaman (rekaman Muse 2),
%   external\liblsl-Matlab, gui\model, dan pengujian\model.
akar = fileparts(mfilename('fullpath'));
addpath(genpath(fullfile(akar, 'external', 'liblsl-Matlab')));

if nargin < 1
    daftar = {'GUI real-time (Muse 2)', 'GUI replay (pengujian)', 'Pelatihan (dataset 24 case)'};
    [i, ok] = listdlg('ListString', daftar, 'SelectionMode', 'single', ...
        'Name', 'Sistem Klasifikasi Kesadaran', 'PromptString', 'Pilih yang ingin dijalankan:', ...
        'ListSize', [320 80]);
    if ~ok, return; end
    kode = {'gui', 'replay', 'latih'};
    pilihan = kode{i};
end

switch lower(pilihan)
    case 'gui'
        addpath(fullfile(akar, 'gui'));
        GUI_Monitoring_2024badaptive;
    case 'replay'
        addpath(fullfile(akar, 'gui'), fullfile(akar, 'pengujian'));
        GUI_Monitoring_Replay2024b;
    case 'latih'
        run(fullfile(akar, 'pelatihan', 'main_pelatihan.m'));
    otherwise
        error('Pilihan tidak dikenal: %s (gunakan ''gui'', ''replay'', atau ''latih'')', pilihan);
end
end
