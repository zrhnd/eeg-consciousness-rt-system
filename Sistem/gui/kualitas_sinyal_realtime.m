function [kategori, skor] = kualitas_sinyal_realtime(sinyalMentah, fs)
% Perkirakan kualitas kontak elektroda AF7 dari sinyal EEG MENTAH (sebelum
% koreksi DC offset/filtering pra_pemrosesan_realtime.m) -- dipanggil
% GUI_Monitoring.mlapp berkala untuk mengisi indikator Lamp kualitas
% sinyal (RM#1).
%
% Dua tahap, murah dulu baru mahal: variansi sinyal cukup untuk
% menyaring kondisi baik (tidak perlu FFT sama sekali), rasio daya PSD
% di atas FREK_POTONG cuma dihitung kalau variansinya sudah mencurigakan
% -- itu satu-satunya pembeda yang tajam antara kontak longgar (kontak
% putus-nyambung, distorsi broadband) dan elektroda mengambang (jadi
% antena kecil untuk dengung jala-jala 50 Hz, >99% daya di atas 40 Hz).
%
% Ambang berikut dikalibrasi dari TIGA rekaman kalibrasi Muse2 sungguhan
% (data/Data Kalibrasi Muse/, direkam lewat GUI_Monitoring.mlapp sendiri
% -- pipeline BlueMuse -> LSL -> MATLAB yang sama persis) -- satu sesi
% per kondisi, jadi INDIKATIF/PROVISIONAL, belum tervalidasi statistik
% lintas subjek/sesi:
%   Normal (terpasang benar)      : std=34,9   rasio daya >40 Hz=2,0%
%   Longgar (kontak putus-nyambung): std=812,2  rasio daya >40 Hz=4,1%
%   Lepas (mengambang)             : std=784,6  rasio daya >40 Hz=99,3%
%
% sinyalMentah: vektor AF7 mentah (baris/kolom), belum difilter/dikoreksi
%   DC -- durasi/panjang jendela evaluasi ditentukan PEMANGGIL.
% fs: laju sampling sinyalMentah (Hz).
%
% kategori: "baik" | "longgar" | "mengambang" -- pemanggil (GUI) yang
%   memetakan ke warna Lamp (baik=hijau, longgar=kuning, mengambang=merah
%   -- mengambang paling parah karena sinyalnya murni gangguan jala-jala,
%   tidak ada EEG sama sekali, dibanding longgar yang sebagian waktu
%   masih menangkap sinyal asli).
% skor: struct berisi std dan rasioDayaTinggi (NaN kalau tidak dihitung
%   karena sudah lolos saringan std) -- untuk ditampilkan/dicatat.

AMBANG_STD = 150;          % antara 34,9 (baik) dan 784,6-812,2 (bermasalah)
AMBANG_RASIO_TINGGI = 0.5; % antara 0,041 (longgar) dan 0,993 (mengambang)
FREK_POTONG = 40;          % Hz -- lihat catatan pemilihan pita di docs/rencana-gui.md Bagian 4

sinyalMentah = double(sinyalMentah(:));
% Sampel NaN/Inf (paket hilang dari aliran) membuat pwelch gagal. Kalau tidak
% ada satu pun sampel yang valid, tidak ada EEG sama sekali -> diperlakukan
% seperti elektroda lepas; selain itu sampel rusak diisi interpolasi linear.
rusak = ~isfinite(sinyalMentah);
if all(rusak)
    kategori = "mengambang";
    skor = struct('std', NaN, 'rasioDayaTinggi', NaN);
    return
elseif any(rusak)
    sinyalMentah(rusak) = NaN;
    sinyalMentah = fillmissing(sinyalMentah, 'linear', 'EndValues', 'nearest');
end
s = std(sinyalMentah);
skor = struct('std', s, 'rasioDayaTinggi', NaN);

if s < AMBANG_STD
    kategori = "baik";
    return
end

[pxx, f] = pwelch(sinyalMentah, [], [], [], fs);
p_tinggi = bandpower(pxx, f, [FREK_POTONG f(end)], 'psd');
p_total  = bandpower(pxx, f, [f(1) f(end)], 'psd');
rasioTinggi = p_tinggi / p_total;
skor.rasioDayaTinggi = rasioTinggi;

if rasioTinggi >= AMBANG_RASIO_TINGGI
    kategori = "mengambang";
else
    kategori = "longgar";
end

end
