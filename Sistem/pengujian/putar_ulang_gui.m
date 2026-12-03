function H = putar_ulang_gui(t, x, alpha, net)
% Memutar ulang rekaman dengan alur siklus GUI dan segmentasi CTXSEG
t = t(:).' - t(1); x = double(x(:)).';
minLen = net.Layers(1).MinLength;
buf = []; idxBelum = 1; nTerima = 0; tMulai = 0; tKlas = -Inf; tData = 0; p = 1;
H = zeros(0, 8);
for tick = 0.2 : 0.2 : t(end) + 0.2                     % timer GUI setiap 0,2 detik
    q = p;
    while q <= numel(t) && t(q) <= tick, q = q + 1; end
    baru = x(p:q-1); p = q;
    if isempty(baru)
        if tick - tData >= 3                            % koneksi terputus, buffer diulang
            buf = []; idxBelum = 1; nTerima = 0; tMulai = tick;
        end
        continue
    end
    tData = tick; nTerima = nTerima + numel(baru);
    fs = nTerima / max(tick - tMulai, 0.2);             % laju sampling terukur
    buf = [buf, baru];
    if numel(buf) > round(60 * fs)                      % konteks maksimum 60 detik
        nBuang = numel(buf) - round(60 * fs);
        buf = buf(nBuang+1:end);
        idxBelum = max(1, idxBelum - round(nBuang / fs * 128));
    end
    if numel(buf) / fs < 5 || tick - tKlas < 0.25, continue, end
    tKlas = tick;
    t0 = tic; bersih = pra_pemrosesan_cepat(buf, fs); tPra = toc(t0) * 1000;
    i0 = min(idxBelum, numel(bersih)); sisa = bersih(i0:end);
    t0 = tic; [Xseg, tEnd, selesai] = segmentasi_adaptif_uji(sisa, 128, alpha); tSeg = toc(t0) * 1000;
    if ~any(selesai) && ~isempty(Xseg) && numel(sisa) / 128 >= 60
        selesai(1) = true; tEnd(1) = 60;                % segmen dipaksa selesai pada 60 detik
        Xseg{1} = Xseg{1}(1:min(end, 60 * 128));
    end
    for m = find(selesai(:))'
        masukan = Xseg{m};
        if numel(masukan) < minLen                      % 1.025 sampel terakhir di batas segmen
            akhir = i0 - 1 + round(tEnd(m) * 128);
            if akhir < minLen, continue, end
            masukan = skala_robust(bersih(akhir - minLen + 1:akhir));
        end
        [label, skor, tTcn] = klasifikasi_window(masukan, net, 0.5);
        H(end+1, :) = [tick, label == "Conscious", skor, tPra, tSeg, tTcn, ...
                       tPra + tSeg + tTcn, numel(Xseg{m}) / 128];
    end
    if any(selesai)
        idxBelum = i0 + min(round(tEnd(find(selesai, 1, 'last')) * 128), numel(sisa));
    end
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
