clc; clear; close all;

%% ==================== KONFIGURASI ====================
DATA_FOLDER = 'C:\Skripsi\data';
Fs          = 128;
JUMLAH_CASE = 24;
BIS_BAWAH   = 65;
BIS_ATAS    = 85;

% Konfigurasi Notch 50 Hz
NOTCH_F0    = 50;
NOTCH_WIDTH = 0.6;

% Konfigurasi Bandpass 0.5 - 63 Hz
BP_HZ       = [0.5 63];
ORDE_BP     = 6;              % orde Butterworth bandpass

fprintf('=============================================\n');
fprintf('  PREPROCESSING DATASET EEG-BIS\n');
fprintf('  Notch %d Hz (IIR, Width = %.1f)\n', NOTCH_F0, NOTCH_WIDTH);
fprintf('  Bandpass %.1f - %d Hz\n', BP_HZ(1), BP_HZ(2));
fprintf('  Perbandingan: bandpass() MATLAB vs Butterworth orde %d\n', ORDE_BP);
fprintf('=============================================\n\n');

%% ==================== DESAIN FILTER ====================
fn = Fs / 2;   % Nyquist = 64 Hz

% 1. Notch Filter 50 Hz (Manual Pole-Zero)
freqRatio  = NOTCH_F0 / fn;
notchZeros = [exp(1j*pi*freqRatio), exp(-1j*pi*freqRatio)];
r_pole     = 1 - (pi * NOTCH_WIDTH / Fs);
notchPoles = r_pole * notchZeros;
b_notch    = real(poly(notchZeros));
a_notch    = real(poly(notchPoles));
gain_dc    = sum(b_notch) / sum(a_notch);
b_notch    = b_notch / gain_dc;

% 2. Butterworth Bandpass orde 6 (pembanding)
[b_bp, a_bp] = butter(ORDE_BP, BP_HZ / fn, 'bandpass');

fprintf('  Notch   : IIR pole-zero, gain_dc = %.4f\n', gain_dc);
fprintf('  BP (A)  : bandpass() bawaan MATLAB (FIR, default)\n');
fprintf('  BP (B)  : Butterworth orde %d (IIR, filtfilt)\n\n', ORDE_BP);

%% ==================== LOOP 24 CASE ====================
fprintf('  %-6s  %7s  %7s  %7s  %7s  %5s\n', ...
    'Case','Durasi','Sadar','TdkSdr','Trans','Error');
fprintf('  %s\n', repmat('-',1,48));

results = struct();

for k = 1:JUMLAH_CASE
    nama_file = fullfile(DATA_FOLDER, sprintf('case%d.mat', k));
    if ~isfile(nama_file)
        results(k).valid = false;
        continue;
    end

    data    = load(nama_file);
    eeg_raw = double(data.EEG(:));
    bis_raw = double(data.bis(:));

    % ====== BIS SENTINEL ======
    n_error = sum(bis_raw < 0);

    % Resample BIS ke panjang EEG (nearest neighbor)
    bis = interp1(linspace(0,1,length(bis_raw)), bis_raw, ...
                  linspace(0,1,length(eeg_raw)), 'nearest', 'extrap');
    bis = bis(:);

    % ====== LABELLING ======
    label = -1 * ones(size(bis));
    label(bis < 0)                    = -2;
    label(bis >= 0 & bis < BIS_BAWAH) =  0;
    label(bis > BIS_ATAS)             =  1;

    % ====== FILTERING ======
    % Tahap 1: Notch 50 Hz (sama untuk kedua jalur)
    eeg_notch = filtfilt(b_notch, a_notch, eeg_raw);

    % Tahap 2A: Bandpass MATLAB bawaan (FIR default)
    eeg_bp_matlab = bandpass(eeg_notch, BP_HZ, Fs);

    % Tahap 2B: Butterworth bandpass orde 6 (IIR, zero-phase)
    eeg_bp_butter = filtfilt(b_bp, a_bp, eeg_notch);

    % Tahap 3: DC Offset Correction (kedua jalur)
    eeg_final_matlab = eeg_bp_matlab - mean(eeg_bp_matlab);
    eeg_final_butter = eeg_bp_butter - mean(eeg_bp_butter);

    % ====== SIMPAN (pakai Butterworth sebagai FINAL) ======
    results(k).valid            = true;
    results(k).case_id          = k;
    results(k).eeg_raw          = eeg_raw;
    results(k).eeg_notch        = eeg_notch;
    results(k).eeg_final_matlab = eeg_final_matlab;  % bandpass() bawaan
    results(k).eeg_final_butter = eeg_final_butter;  % Butterworth orde 6
    results(k).eeg_filt         = eeg_final_butter;   % alias
    results(k).eeg_final        = eeg_final_butter;   % FINAL = Butterworth
    results(k).bis              = bis;
    results(k).label            = label;

    durasi = length(eeg_raw) / Fs / 60;
    fprintf('  case%-2d  %5.1f m  %7d  %7d  %7d  %5d\n', ...
        k, durasi, sum(label==1), sum(label==0), sum(label==-1), sum(label==-2));

    if n_error > 0
        fprintf('    [!] %d BIS sentinel\n', n_error);
    end
end

%% ==================== RINGKASAN & SIMPAN ====================
fprintf('\n');
ts=0; tt=0; tr=0; te=0;
for k=1:JUMLAH_CASE
    if ~results(k).valid, continue; end
    ts=ts+sum(results(k).label==1);
    tt=tt+sum(results(k).label==0);
    tr=tr+sum(results(k).label==-1);
    te=te+sum(results(k).label==-2);
end
tp = ts + tt;

fprintf('  Sadar       : %8d (%5.1f%%)\n', ts, 100*ts/tp);
fprintf('  Tidak Sadar : %8d (%5.1f%%)\n', tt, 100*tt/tp);
fprintf('  Transisi    : %8d (dibuang)\n', tr);
fprintf('  Sensor error: %8d (dibuang)\n', te);
fprintf('  Total pakai : %8d\n\n', tp);

save(fullfile(DATA_FOLDER, 'preprocessed_all.mat'), ...
    'results', 'Fs', 'BIS_BAWAH', 'BIS_ATAS', '-v7.3');
fprintf('  Tersimpan: preprocessed_all.mat\n\n');

%% ==================== FIGURE 1: SINYAL ====================
k = 1;
dur = 60;
N = min(dur*Fs, length(results(k).eeg_raw));
t = (0:N-1)/Fs;

figure('Color','w','Position',[100 50 1200 800]);
sgtitle(sprintf('Figure 1 — Preprocessing case%d (60 detik)', k), 'FontWeight','bold','FontSize',14);

subplot(4,1,1);
plot(t, results(k).eeg_raw(1:N), 'Color',[0.5 0.5 0.5]); grid on;
title('1. Raw EEG'); ylabel('\muV'); xlim([0 dur]);

subplot(4,1,2);
plot(t, results(k).eeg_final(1:N), 'b'); grid on;
title(sprintf('2. Setelah Notch 50Hz + Butterworth BP orde %d (%.1f-%.0f Hz) + DC offset (FINAL)', ...
    ORDE_BP, BP_HZ(1), BP_HZ(2)));
ylabel('\muV'); xlim([0 dur]);

subplot(4,1,3);
plot(t, results(k).bis(1:N), 'k', 'LineWidth',1.5); hold on;
idx_err = find(results(k).bis(1:N) < 0);
if ~isempty(idx_err)
    plot(t(idx_err), zeros(size(idx_err)), 'rv', 'MarkerSize',5, 'MarkerFaceColor','r');
end
yline(BIS_BAWAH,'--r','BIS=65','LineWidth',1);
yline(BIS_ATAS,'--g','BIS=85','LineWidth',1);
grid on; title('3. BIS'); ylabel('BIS');
ylim([-5 100]); xlim([0 dur]);

subplot(4,1,4);
lbl = results(k).label(1:N);
hold on;
idx_s  = find(lbl==1);  if ~isempty(idx_s),  scatter(t(idx_s),  ones(size(idx_s)),  4,[0 .7 0],'filled','DisplayName','Sadar'); end
idx_ts = find(lbl==0);  if ~isempty(idx_ts), scatter(t(idx_ts), zeros(size(idx_ts)),4,[.8 0 0],'filled','DisplayName','Tidak Sadar'); end
idx_tr = find(lbl==-1); if ~isempty(idx_tr), scatter(t(idx_tr), 0.5*ones(size(idx_tr)),4,[.6 .6 .6],'filled','DisplayName','Transisi'); end
idx_er = find(lbl==-2); if ~isempty(idx_er), scatter(t(idx_er),-0.2*ones(size(idx_er)),4,[.9 .1 .9],'filled','DisplayName','Error'); end
grid on; title('4. Label'); xlabel('Time (s)');
yticks([-0.2 0 0.5 1]); yticklabels({'Error','TdkSadar','Trans','Sadar'});
ylim([-0.5 1.3]); xlim([0 dur]); legend('Location','best');

%% ==================== FIGURE 2: PSD RAW vs FINAL ====================
nfft = 4096;
[psd_raw, f] = pwelch(results(k).eeg_raw,          hamming(nfft), nfft/2, nfft, Fs);
[psd_mat, ~] = pwelch(results(k).eeg_final_matlab, hamming(nfft), nfft/2, nfft, Fs);
[psd_but, ~] = pwelch(results(k).eeg_final_butter, hamming(nfft), nfft/2, nfft, Fs);

raw_db = 10*log10(psd_raw + 1e-12);
mat_db = 10*log10(psd_mat + 1e-12);
but_db = 10*log10(psd_but + 1e-12);

figure('Color','w','Position',[50 50 1500 700]);
sgtitle(sprintf('Figure 2 — PSD Raw vs Final (case%d)', k), 'FontWeight','bold','FontSize',14);

% 2a: Full spectrum
subplot(2,2,1);
plot(f, raw_db, 'Color',[0.6 0.6 0.6], 'LineWidth',1, 'DisplayName','Raw'); hold on;
plot(f, but_db, 'b', 'LineWidth',1.2, 'DisplayName','Final (Butterworth)');
xline(50,'--k','50 Hz','LineWidth',1,'HandleVisibility','off');
xline(63,'--m','63 Hz','LineWidth',1,'HandleVisibility','off');
grid on; legend('show','Location','southwest');
title('Full spectrum (0–64 Hz)');
xlabel('Frekuensi (Hz)'); ylabel('PSD (dB/Hz)'); xlim([0 Fs/2]);

% 2b: Zoom 0-40 Hz + band EEG
subplot(2,2,2);
hold on;
yl = [min(but_db(f<=40))-5, max(raw_db(f<=40))+5];
fill([0.5 4 4 0.5],[yl(1) yl(1) yl(2) yl(2)],[.85 .85 1],'EdgeColor','none','FaceAlpha',.25,'HandleVisibility','off');
fill([4 8 8 4],[yl(1) yl(1) yl(2) yl(2)],[.85 1 .85],'EdgeColor','none','FaceAlpha',.25,'HandleVisibility','off');
fill([8 13 13 8],[yl(1) yl(1) yl(2) yl(2)],[1 1 .8],'EdgeColor','none','FaceAlpha',.25,'HandleVisibility','off');
fill([13 30 30 13],[yl(1) yl(1) yl(2) yl(2)],[1 .88 .8],'EdgeColor','none','FaceAlpha',.25,'HandleVisibility','off');
text(2.25,yl(2)-2,'\delta','FontSize',11,'HorizontalAlignment','center');
text(6,yl(2)-2,'\theta','FontSize',11,'HorizontalAlignment','center');
text(10.5,yl(2)-2,'\alpha','FontSize',11,'HorizontalAlignment','center');
text(21.5,yl(2)-2,'\beta','FontSize',11,'HorizontalAlignment','center');
plot(f, raw_db, 'Color',[.6 .6 .6], 'LineWidth',1, 'DisplayName','Raw');
plot(f, but_db, 'b', 'LineWidth',1.2, 'DisplayName','Final (Butterworth)');
grid on; legend('show','Location','southwest');
title('Zoom 0–40 Hz + band EEG');
xlabel('Frekuensi (Hz)'); ylabel('PSD (dB/Hz)'); xlim([0 40]); ylim(yl);

% 2c: Zoom 45-55 Hz (notch)
subplot(2,2,3);
plot(f, raw_db, 'Color',[.6 .6 .6], 'LineWidth',1.5, 'DisplayName','Raw (50 Hz ada)'); hold on;
plot(f, but_db, 'b', 'LineWidth',1.5, 'DisplayName','Final (50 Hz hilang)');
xline(50,'--r','50 Hz','LineWidth',1.5,'HandleVisibility','off');
grid on; legend('show');
title('Zoom 45–55 Hz — efek notch');
xlabel('Frekuensi (Hz)'); ylabel('PSD (dB/Hz)'); xlim([45 55]);

% 2d: Selisih (Final - Raw)
subplot(2,2,4);
delta_db = but_db - raw_db;
plot(f, delta_db, 'b', 'LineWidth',1.2); hold on;
yline(0, 'k--', 'HandleVisibility','off');
xline(50,'--r','50 Hz','LineWidth',1,'HandleVisibility','off');
xline(0.5,':k','0.5 Hz','HandleVisibility','off');
xline(63,':m','63 Hz','HandleVisibility','off');
fill([0 0.5 0.5 0], [-30 -30 5 5], 'r', 'FaceAlpha',0.1, 'EdgeColor','none', 'HandleVisibility','off');
fill([49 51 51 49], [-30 -30 5 5], 'r', 'FaceAlpha',0.1, 'EdgeColor','none', 'HandleVisibility','off');
fill([63 64 64 63], [-30 -30 5 5], 'm', 'FaceAlpha',0.1, 'EdgeColor','none', 'HandleVisibility','off');
grid on;
title('Selisih PSD (Final - Raw) dB');
xlabel('Frekuensi (Hz)'); ylabel('\DeltaPSD (dB)'); xlim([0 Fs/2]);
text(25, max(delta_db)+1, '0 dB = tidak berubah', 'FontSize',10, 'HorizontalAlignment','center', 'Color',[.4 .4 .4]);

%% ==================== FIGURE 3: PERBANDINGAN bandpass() vs Butterworth ====================
figure('Color','w','Position',[80 80 1500 800]);
sgtitle(sprintf('Figure 3 — Perbandingan bandpass() MATLAB vs Butterworth orde %d (case%d)', ORDE_BP, k), ...
    'FontWeight','bold','FontSize',14);

% 3a: Domain waktu (zoom 10 detik)
dur_zoom = 10;
N_zoom = min(dur_zoom*Fs, N);
t_zoom = (0:N_zoom-1)/Fs;
subplot(2,2,1);
plot(t_zoom, results(k).eeg_final_matlab(1:N_zoom), 'Color',[0.9 0.4 0.1], 'LineWidth', 0.8, ...
    'DisplayName', 'bandpass() MATLAB'); hold on;
plot(t_zoom, results(k).eeg_final_butter(1:N_zoom), 'Color',[0.1 0.4 0.8], 'LineWidth', 0.8, ...
    'DisplayName', sprintf('Butterworth orde %d', ORDE_BP));
grid on; legend('show','Location','northeast','Box','off');
title('Domain waktu (10 detik)','FontWeight','normal');
xlabel('Waktu (detik)'); ylabel('\muV'); xlim([0 dur_zoom]);

% 3b: Selisih domain waktu
subplot(2,2,2);
diff_signal = results(k).eeg_final_matlab(1:N) - results(k).eeg_final_butter(1:N);
plot(t, diff_signal, 'Color',[0.5 0 0.5], 'LineWidth', 0.6);
grid on;
title(sprintf('Selisih (MATLAB - Butter) | Max = %.2f \\muV | RMS = %.4f \\muV', ...
    max(abs(diff_signal)), rms(diff_signal)), 'FontWeight','normal');
xlabel('Waktu (detik)'); ylabel('\Delta\muV'); xlim([0 dur]);

% 3c: PSD perbandingan (full spectrum)
subplot(2,2,3); hold on;
plot(f, raw_db, 'Color',[0.7 0.7 0.7], 'LineWidth',1, 'DisplayName','Raw');
plot(f, mat_db, 'Color',[0.9 0.4 0.1], 'LineWidth',1.5, 'DisplayName','bandpass() MATLAB');
plot(f, but_db, 'Color',[0.1 0.4 0.8], 'LineWidth',1.5, 'DisplayName',sprintf('Butterworth orde %d', ORDE_BP));
xline(BP_HZ(1),':k','','HandleVisibility','off');
xline(BP_HZ(2),':k','','HandleVisibility','off');
xline(50,'--r','50 Hz','LineWidth',1,'HandleVisibility','off');
grid on; legend('show','Location','southwest','Box','off');
title('PSD: Raw vs kedua metode','FontWeight','normal');
xlabel('Frekuensi (Hz)'); ylabel('PSD (dB/Hz)'); xlim([0 Fs/2]);

% 3d: Zoom di tepi filter (0-5 Hz dan 55-64 Hz)
subplot(2,2,4); hold on;
plot(f, mat_db, 'Color',[0.9 0.4 0.1], 'LineWidth',2, 'DisplayName','bandpass() MATLAB');
plot(f, but_db, 'Color',[0.1 0.4 0.8], 'LineWidth',2, 'DisplayName',sprintf('Butterworth orde %d', ORDE_BP));
xline(BP_HZ(1),'--k',sprintf('%.1f Hz',BP_HZ(1)),'LineWidth',1,'HandleVisibility','off');
xline(BP_HZ(2),'--k',sprintf('%d Hz',BP_HZ(2)),'LineWidth',1,'HandleVisibility','off');
% Shade area di luar passband
fill([0 BP_HZ(1) BP_HZ(1) 0], [-80 -80 20 20], 'r', 'FaceAlpha',0.08, 'EdgeColor','none', 'HandleVisibility','off');
fill([BP_HZ(2) Fs/2 Fs/2 BP_HZ(2)], [-80 -80 20 20], 'r', 'FaceAlpha',0.08, 'EdgeColor','none', 'HandleVisibility','off');
grid on; legend('show','Location','southwest','Box','off');
title('Zoom respons tepi: rolloff bandpass() vs Butterworth','FontWeight','normal');
xlabel('Frekuensi (Hz)'); ylabel('PSD (dB/Hz)'); xlim([0 Fs/2]);

% Anotasi SNR per metode
snr_mat = 10*log10(bandpower(psd_mat, f, [0.5 63], 'psd') / bandpower(psd_mat, f, [0 0.5], 'psd'));
snr_but = 10*log10(bandpower(psd_but, f, [0.5 63], 'psd') / bandpower(psd_but, f, [0 0.5], 'psd'));
text(0.98, 0.95, sprintf('SNR bandpass(): %.1f dB\nSNR Butter: %.1f dB', snr_mat, snr_but), ...
    'Units','normalized','HorizontalAlignment','right','VerticalAlignment','top', ...
    'FontSize',9,'BackgroundColor',[1 1 1 0.8],'EdgeColor',[0.6 0.6 0.6]);

%% ==================== FIGURE 4: SEGMEN SADAR vs TIDAK SADAR ====================
dur_plot = 10;
n_samples = dur_plot * Fs;
t_plot = (0:n_samples-1) / Fs;
lbl_full = results(k).label;
eeg_full = results(k).eeg_final;

idx_sadar = find(lbl_full == 1);
idx_tidaksadar = find(lbl_full == 0);

figure('Color','w','Position',[200 150 1000 600]);
sgtitle(sprintf('Figure 4 — Segmen Sinyal EEG: Sadar vs Tidak Sadar (Case %d)', k), 'FontWeight','bold','FontSize',14);

subplot(2,1,1);
if length(idx_sadar) >= n_samples
    start_s = idx_sadar(1);
    plot(t_plot, eeg_full(start_s : start_s + n_samples - 1), 'Color', [0 0.6 0], 'LineWidth', 1);
    title('SADAR (Label = 1 | BIS > 85) - 10 Detik Pertama');
    ylabel('Amplitudo (\muV)'); xlabel('Waktu (detik)'); grid on;
else
    title('Data Sadar (Label=1) tidak cukup panjang pada case ini');
end

subplot(2,1,2);
if length(idx_tidaksadar) >= n_samples
    start_ts = idx_tidaksadar(1);
    plot(t_plot, eeg_full(start_ts : start_ts + n_samples - 1), 'Color', [0.8 0 0], 'LineWidth', 1);
    title('TIDAK SADAR (Label = 0 | BIS < 65) - 10 Detik Pertama');
    ylabel('Amplitudo (\muV)'); xlabel('Waktu (detik)'); grid on;
else
    title('Data Tidak Sadar (Label=0) tidak cukup panjang pada case ini');
end

fprintf('\n  SELESAI! 4 Figure.\n');