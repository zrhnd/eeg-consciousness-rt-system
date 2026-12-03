function net = buat_tcn_seizure_replika(filterSize, numBlocks, numFilters, dropoutFactor, panjangMinInput, gunakanResidual, dilationMax)
% Replika arsitektur TCN dataset Seizure, Walther et al. (2023), Tabel 3,
% REVISI setelah verifikasi ulang teks asli (Bagian 2.4.2 dan Figure 7).
%
% KOREKSI dari versi sebelumnya: versi lama memasang "Dilation rate: 16"
% sebagai dilatasi TETAP di kedua conv dalam 1 blok residual gaya Bai,
% menghasilkan lubang jejak input parah (verifikasi komputasi: cuma 7,69%
% posisi input dalam rentang nominal yang benar-benar tersambung ke
% output, 21 September 2026). Setelah membaca ulang teks asli:
%
% "The dilation rate delta_i increases exponentially with each hidden
%  layer added to the network, starting with a dilation rate of 1. The
%  number of TCN layers can therefore be derived by calculating the
%  logarithm of the maximum dilation rate log2(dilation_max)."
%
% dan definisi chi pada rumus reseptive field (Persamaan 9,
% P = 1 + (lambda-1)*chi*sum(delta_i)) sebagai "the number of TCN
% blocks", serta contoh Figure 7 (chi=1, dilatasi berderet [1,2,4],
% delta_max=4): "Dilation rate" pada Tabel 3 adalah delta_max, PUNCAK
% dilatasi yang dicapai DI DALAM satu blok, bukan nilai tunggal yang
% dipasang ke semua layer. "Network depth" pada Tabel 3 adalah chi,
% jumlah blok tersebut DIULANG (bukan jumlah conv dalam 1 blok).
%
% Untuk baris Seizure: Network depth (chi) = 1, delta_max = 16, artinya
% SATU blok berisi log2(16)+1 = 5 hidden layer dengan dilatasi berderet
% [1, 2, 4, 8, 16], BUKAN 1 blok berisi 2 conv dilatasi tetap 16.
% Verifikasi komputasi ulang (uji jejak input, 22 September 2026):
% struktur ini 100% tersambung (63/63 posisi dalam rentang nominal),
% cocok persis dengan rumus P = 1+(3-1)*1*(1+2+4+8+16) = 63.
%
% CATATAN PENTING UNTUK LAPORAN SKRIPSI, dua hal berikut TIDAK dijelaskan
% eksplisit di paper dan karena itu adalah ASUMSI REPLIKASI, bukan fakta
% dari sumber:
% 1. Filter length (lambda/f): paper tidak mencantumkan nilai eksplisit
%    untuk TCN di Tabel 2/3. f=3 pada pemanggilan fungsi ini adalah nilai
%    proyek sendiri, bukan angka dari Walther et al.
% 2. Ada/tidaknya residual connection dan letak dropout: Bagian 2.4.2
%    hanya menyebut DUA "key concepts" (causal convolution, dilated
%    convolution), tanpa menyebut residual connection secara eksplisit
%    untuk TCN mereka (residual disebut eksplisit hanya untuk blok
%    Transformer mereka di bagian lain). Figure 7 menggambarkan hidden
%    layer satu-satu (bukan berpasangan ala Bai), yang lebih condong ke
%    tumpukan polos tanpa shortcut. Dropout ratio (0,4 untuk Seizure)
%    tercantum sebagai hyperparameter global di Tabel 3, tapi letak
%    penerapannya per-layer tidak dirinci.
% 3. TANPA layerNormalizationLayer, KEPUTUSAN SADAR (bukan kealpaan) --
%    sama seperti poin 2, "dua key concepts" Bagian 2.4.2 tidak menyebut
%    normalisasi sama sekali, jadi tidak ditambahkan supaya arsitektur ini
%    tetap mencerminkan HANYA yang eksplisit tertulis di paper. Ini
%    berbeda sengaja dari buat_tcn.m milik proyek ini sendiri (yang
%    mempertahankan layerNormalizationLayer dengan alasan kuat: 38% window
%    data latih mengandung clipping) -- perbedaan ini konsisten dengan
%    tujuan berkas ini sebagai REPLIKA EKSTERNAL untuk pembanding, bukan
%    arsitektur yang dioptimalkan untuk dataset proyek ini.
% Karena itu fungsi ini menyediakan DUA opsi lewat argumen gunakanResidual:
%   false (default) = opsi paling setia ke teks: tumpukan polos conv
%                      dilated-causal berurutan, tanpa shortcut, dropout
%                      dipasang setelah tiap conv (asumsi paling umum).
%   true             = opsi alternatif: satu shortcut residual yang
%                      membungkus SELURUH blok (dari input blok ke
%                      output hidden layer terakhir), karena paper tetap
%                      mengutip Bai et al. (2018) sebagai basis TCN.
% Pilih salah satu secara sadar dan tulis pilihannya sebagai keputusan
% metodologis eksplisit di laporan, bukan default diam-diam.

if nargin < 7 || isempty(dilationMax)
    dilationMax = 16;  % delta pada Tabel 3 Walther et al. (2023), kolom Seizure
end
if nargin < 6 || isempty(gunakanResidual)
    gunakanResidual = false;
end
if nargin < 5 || isempty(panjangMinInput)
    panjangMinInput = 1;
end

if mod(log2(dilationMax), 1) ~= 0
    error('buat_tcn_seizure_replika:dilationMaxTidakValid', ...
        'dilationMax harus berupa pangkat 2 (paper mensyaratkan log2(dilation_max) bulat), diberikan: %d.', dilationMax);
end

% Deret dilatasi naik eksponensial dari 1 sampai dilationMax, sesuai
% Bagian 2.4.2 dan Figure 7 ("starting with a dilation rate of 1").
deretDilatasi = 2.^(0:log2(dilationMax));

net = dlnetwork;
inputLayer = sequenceInputLayer(1, MinLength=panjangMinInput, Name="input");
net = addLayers(net, inputLayer);
outputName = "input";

for blok = 1:numBlocks  % chi = "network depth" pada Tabel 3 (Seizure: 1)
    namaAwalBlok = outputName;

    for L = 1:numel(deretDilatasi)
        d = deretDilatasi(L);
        layers = [
            convolution1dLayer(filterSize, numFilters, DilationFactor=d, Padding="causal", Name="conv_b"+blok+"_L"+L)
            reluLayer(Name="relu_b"+blok+"_L"+L)
            dropoutLayer(dropoutFactor, Name="drop_b"+blok+"_L"+L)];
        net = addLayers(net, layers);
        net = connectLayers(net, outputName, "conv_b"+blok+"_L"+L);
        outputName = "drop_b"+blok+"_L"+L;
    end

    if gunakanResidual
        if blok == 1
            % Channel input blok pertama (1, dari sinyal mentah) beda
            % dengan channel output (numFilters) -> perlu conv 1x1 skip.
            skip = convolution1dLayer(1, numFilters, Name="convSkip_b"+blok);
            net = addLayers(net, skip);
            net = connectLayers(net, namaAwalBlok, "convSkip_b"+blok);
            net = addLayers(net, additionLayer(2, Name="add_b"+blok));
            net = connectLayers(net, "convSkip_b"+blok, "add_b"+blok+"/in2");
            net = connectLayers(net, outputName, "add_b"+blok+"/in1");
        else
            % Blok kedua dst: channel input == channel output == numFilters
            net = addLayers(net, additionLayer(2, Name="add_b"+blok));
            net = connectLayers(net, namaAwalBlok, "add_b"+blok+"/in2");
            net = connectLayers(net, outputName, "add_b"+blok+"/in1");
        end
        outputName = "add_b" + blok;
    end
end

headLayers = [
    globalAveragePooling1dLayer(Name="gap")
    fullyConnectedLayer(2, Name="fc")
    softmaxLayer(Name="softmax")];
net = addLayers(net, headLayers);
net = connectLayers(net, outputName, "gap");

net = initialize(net);

end