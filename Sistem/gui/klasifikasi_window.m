function [label, skorSadar, waktuMs] = klasifikasi_window(windowTernormalisasi, net, ambangSadar)
% KLASIFIKASI_WINDOW  Klasifikasi satu segmen ternormalisasi dengan model TCN.
%   [label, skorSadar, waktuMs] = klasifikasi_window(window, net, ambangSadar)
%   label     : "Conscious" jika skor Sadar >= ambangSadar, selain itu "Unconscious"
%   skorSadar : skor kelas Sadar keluaran model (0-1)
%   waktuMs   : lama inferensi (milidetik)
kategori = ["Unconscious" "Conscious"];  % URUTAN sama seperti saat latih (kolom 1 = tidak sadar,
                                         % kolom 2 = sadar); hanya namanya yang diinggriskan
                                         % supaya cocok dengan perbandingan di GUI

x = single(windowTernormalisasi(:));
xCell = {x};

t0 = tic;
skorSemua = minibatchpredict(net, xCell);
if nargin < 3
    label = scores2label(skorSemua, kategori);
else
    % ambang keputusan khusus model: Sadar hanya kalau p(Sadar) >= ambangSadar
    label = categorical(kategori(1 + (skorSemua(kategori == "Conscious") >= ambangSadar)), kategori);
end
waktuMs = toc(t0) * 1000;


skorSadar = skorSemua(kategori == "Conscious");
end
