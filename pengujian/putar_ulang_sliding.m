function H = putar_ulang_sliding(t, x, jendelaS, langkahS, net)
% Memutar ulang rekaman dengan alur siklus GUI dan segmentasi sliding window
t = t(:).' - t(1); x = double(x(:)).';
nJendela = max(round(jendelaS * 128), net.Layers(1).MinLength);
buf = []; nTerima = 0; tMulai = 0; tKlas = -Inf; tData = 0; p = 1;
H = zeros(0, 8);
for tick = 0.2 : 0.2 : t(end) + 0.2                     % timer GUI setiap 0,2 detik
    q = p;
    while q <= numel(t) && t(q) <= tick, q = q + 1; end
    baru = x(p:q-1); p = q;
    if isempty(baru)
        if tick - tData >= 3                            % koneksi terputus, buffer diulang
            buf = []; nTerima = 0; tMulai = tick;
        end
        continue
    end
    tData = tick; nTerima = nTerima + numel(baru);
    fs = nTerima / max(tick - tMulai, 0.2);             % laju sampling terukur
    buf = [buf, baru];
    if numel(buf) > round(60 * fs)                      % konteks maksimum 60 detik
        buf = buf(end - round(60 * fs) + 1:end);
    end
    if numel(buf) / fs < max(5, jendelaS) || tick - tKlas < langkahS - 1e-9, continue, end
    tKlas = tick;
    t0 = tic; bersih = pra_pemrosesan_cepat(buf, fs); tPra = toc(t0) * 1000;
    if numel(bersih) < nJendela, continue, end
    t0 = tic; masukan = skala_robust(bersih(end - nJendela + 1:end)); tSeg = toc(t0) * 1000;
    [label, skor, tTcn] = klasifikasi_window(masukan, net, 0.5);
    H(end+1, :) = [tick, label == "Conscious", skor, tPra, tSeg, tTcn, ...
                   tPra + tSeg + tTcn, nJendela / 128];
end
H = array2table(H, 'VariableNames', {'detik', 'sadar', 'skor', 'pra_ms', ...
    'seg_ms', 'tcn_ms', 'e2e_ms', 'panjang_s'});
end

function y = skala_robust(x)
% Robust scaling: (x - median) / IQR
x = double(x(:)).'; iq = iqr(x);
if iq > 0, y = (x - median(x)) / iq; else, y = x - median(x); end
y = single(y(:));
end
