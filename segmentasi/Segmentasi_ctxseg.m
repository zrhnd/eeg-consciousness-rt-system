%% ============================================================
%  SEGMENTASI ADAPTIF CTXSEG - PERBANDINGAN ALPHA
%  ============================================================
%  Referensi: Zhou et al. (2026), IEEE JBHI
%
%  Metrik evaluasi (metrics.py + segeval):
%    Count    : jumlah batas segmen terdeteksi
%    Delay↓   : deteksi ke-depan saja (searchsorted, bukan min abs)
%    Sens↑    : proporsi ref boundary yg punya hyp di intervalnya
%    Sim↑     : boundary_similarity (Fournier & Inkpen 2012, tolerance n_t)
%
%  CTXSEG engine (seg_ttest.py):
%    - alpha → t_thresh via tinv (bukan ttest per iterasi)
%    - t-stat pada bin FFT mentah (bukan band agregasi)
%    - referensi TETAP sampai boundary ditemukan
%
%  Per segmen:
%    - Robust scaling: (x - median) / IQR
%    - Pad/truncate ke W sampel
%    - eeg_seg = raw, eeg_win = scaled + padded
%
%  PRASYARAT: Jalankan prapemrosesan.m dulu!
% ============================================================

clc; clear; close all;

%% ==================== KONFIGURASI ====================
DATA_FOLDER = 'C:\Skripsi\data';
Fs          = 128;
JUMLAH_CASE = 24;

W_SEC   = 5;
W       = W_SEC * Fs;          % 640 sampel
S       = 1;

ALPHA_LIST = [0.15, 0.10, 0.05, 0.025, 0.01, 0.001];
ALPHA_BEST = 0.1;

BIS_BAWAH = 65;
BIS_ATAS  = 85;

% Toleransi boundary_similarity (sama dgn paper: 1.0 * Fs)
N_T = round(1.0 * Fs);        % 128 sampel = 1 detik

fprintf('=============================================\n');
fprintf('  CTXSEG — PERBANDINGAN ALPHA\n');
fprintf('  w = %d sampel (%d s), s = %d\n', W, W_SEC, S);
fprintf('  Alpha : [%s]\n', num2str(ALPHA_LIST));
fprintf('  Metrik: Count, Delay, Sens, Sim (Zhou et al.)\n');
fprintf('  Toleransi Sim: n_t = %d sampel (%.1f s)\n', N_T, N_T/Fs);
fprintf('  Scaling: robust (x-median)/IQR per segmen\n');
fprintf('=============================================\n\n');

%% ==================== STEP 1: LOAD ====================
fprintf('Step 1: Load preprocessed_all.mat ...\n');
load(fullfile(DATA_FOLDER, 'preprocessed_all.mat'), ...
    'results', 'Fs', 'BIS_BAWAH', 'BIS_ATAS');
fprintf('  OK\n\n');

%% ==================== STEP 2: CTXSEG + METRIK ====================
n_alpha = length(ALPHA_LIST);
res_alpha = struct();

for a = 1:n_alpha
    alpha = ALPHA_LIST(a);
    fprintf('══════════════════════════════════════════\n');
    fprintf('  ALPHA = %.3f\n', alpha);
    fprintf('══════════════════════════════════════════\n');
    fprintf('  %-6s  %6s  %8s  %6s  %6s  %6s  %6s\n', ...
        'Case', 'Segmen', 'GT_bnd', 'Delay', 'Sens', 'Sim', 'Med(s)');
    fprintf('  %s\n', repmat('-', 1, 56));

    all_seg = [];
    seg_cnt = 0;
    case_delays = []; case_sens = []; case_sims = [];
    case_counts = []; case_gt_count = [];

    for k = 1:JUMLAH_CASE
        if ~results(k).valid, continue; end

        eeg   = results(k).eeg_final(:)';
        bis   = results(k).bis(:)';
        label = results(k).label(:)';
        N_eeg = numel(eeg);

        % ====== GROUND TRUTH BOUNDARIES ======
        gt_bnd = find(diff(label) ~= 0);
        n_gt   = numel(gt_bnd);

        % ====== CTXSEG (paper-faithful) ======
        [boundaries, seg_info] = ctxseg_engine(eeg, W, S, alpha);
        n_seg     = length(seg_info);
        seg_lens  = [seg_info.length] / Fs;
        hyp_bnd   = find(boundaries);

        % ====== METRIK PAPER ======
        ref_str = repmat('0', 1, N_eeg);
        for g = 1:n_gt, ref_str(gt_bnd(g)) = '1'; end
        hyp_str = repmat('0', 1, N_eeg);
        for g = 1:numel(hyp_bnd), hyp_str(hyp_bnd(g)) = '1'; end

        n_detected = numel(hyp_bnd);
        delay_s = detection_delay(ref_str, hyp_str, Fs);
        sens    = detection_sensitivity(ref_str, hyp_str, Fs);
        sim     = boundary_similarity_approx(ref_str, hyp_str, N_T);

        case_counts   = [case_counts; n_detected];
        case_delays   = [case_delays; delay_s];
        case_sens     = [case_sens; sens];
        case_sims     = [case_sims; sim];
        case_gt_count = [case_gt_count; n_gt];

        fprintf('  case%-2d  %6d  %8d  %5.2f  %5.3f  %5.3f  %5.1f\n', ...
            k, n_seg, n_gt, delay_s, sens, sim, median(seg_lens));

        if alpha == ALPHA_BEST
            results(k).boundaries = boundaries;
            results(k).seg_info   = seg_info;
        end

        % ====== SIMPAN SEGMEN + ROBUST SCALING ======
        for i = 1:n_seg
            i1 = seg_info(i).start;
            i2 = seg_info(i).stop;
            eeg_seg = eeg(i1:i2);
            lbl_seg = label(i1:i2);
            bis_seg = bis(i1:i2);

            n_s  = sum(lbl_seg == 1);
            n_ts = sum(lbl_seg == 0);
            n_tr = sum(lbl_seg == -1);
            if n_ts >= n_s && n_ts >= n_tr
                seg_label = 0;
            elseif n_s >= n_ts && n_s >= n_tr
                seg_label = 1;
            else
                seg_label = -1;
            end

            % ====== ROBUST SCALING: (x - median) / IQR ======
            med_seg = median(eeg_seg);
            iqr_seg = iqr(eeg_seg);
            if iqr_seg > 0
                eeg_scaled = (eeg_seg - med_seg) / iqr_seg;
            else
                eeg_scaled = eeg_seg - med_seg;
            end

            % Pad/truncate ke W sampel (dari sinyal SUDAH di-scaling)
            if length(eeg_scaled) >= W
                eeg_win = eeg_scaled(1:W);
            else
                eeg_win = zeros(1, W);
                eeg_win(1:length(eeg_scaled)) = eeg_scaled;
            end

            seg_cnt = seg_cnt + 1;
            all_seg(seg_cnt).case_id    = k;
            all_seg(seg_cnt).seg_idx    = i;
            all_seg(seg_cnt).eeg_seg    = eeg_seg(:);     % raw
            all_seg(seg_cnt).eeg_win    = eeg_win(:);      % scaled + padded
            all_seg(seg_cnt).len_detik  = length(eeg_seg) / Fs;
            all_seg(seg_cnt).bis_median = median(bis_seg);
            all_seg(seg_cnt).label      = seg_label;
            all_seg(seg_cnt).start      = i1;
            all_seg(seg_cnt).stop       = i2;
        end
    end

    % Pisahkan kelas
    labels_all = [all_seg.label];
    idx_valid  = (labels_all ~= -1);
    seg_valid_a = all_seg(idx_valid);
    nv = length(seg_valid_a);

    X_a = zeros(nv, W);
    y_a = zeros(nv, 1);
    cid = zeros(nv, 1);
    for i = 1:nv
        X_a(i,:) = seg_valid_a(i).eeg_win';
        y_a(i)   = seg_valid_a(i).label;
        cid(i)   = seg_valid_a(i).case_id;
    end

    res_alpha(a).alpha        = alpha;
    res_alpha(a).total_seg    = seg_cnt;
    res_alpha(a).n_sadar      = sum(y_a == 1);
    res_alpha(a).n_tidak      = sum(y_a == 0);
    res_alpha(a).n_transisi   = sum(~idx_valid);
    res_alpha(a).n_valid      = nv;
    res_alpha(a).all_segments = all_seg;
    res_alpha(a).seg_valid    = seg_valid_a;
    res_alpha(a).X            = X_a;
    res_alpha(a).y            = y_a;
    res_alpha(a).case_ids     = cid;
    res_alpha(a).seg_lengths  = [all_seg.len_detik];
    res_alpha(a).med_length   = median([all_seg.len_detik]);
    res_alpha(a).std_length   = std([all_seg.len_detik]);
    res_alpha(a).count_mean   = mean(case_counts);
    res_alpha(a).delay_mean   = mean(case_delays);
    res_alpha(a).sens_mean    = mean(case_sens);
    res_alpha(a).sim_mean     = mean(case_sims);

    fprintf('\n  Segmen: %d | Sadar: %d | TdkSadar: %d | Trans: %d\n', ...
        seg_cnt, sum(y_a==1), sum(y_a==0), sum(~idx_valid));
    fprintf('  >> Count=%.1f  Delay=%.2f  Sens=%.4f  Sim=%.4f\n\n', ...
        res_alpha(a).count_mean, res_alpha(a).delay_mean, ...
        res_alpha(a).sens_mean, res_alpha(a).sim_mean);
end

%% ==================== STEP 3: TABEL FORMAT TABLE II ====================
fprintf('\n');
fprintf('══════════════════════════════════════════════════════════════════\n');
fprintf('   TABLE II — PERBANDINGAN ALPHA (metrik Zhou et al.)\n');
fprintf('   Optimal: Count≈GT  Delay↓  Sens↑  Sim↑\n');
fprintf('══════════════════════════════════════════════════════════════════\n');
fprintf('  %-10s  %8s  %8s  %8s  %8s  %8s  %8s\n', ...
    'Alpha', 'Count', 'Delay↓', 'Sens↑', 'Sim↑', 'Sadar', 'TdkSdr');
fprintf('  %s\n', repmat('-', 1, 66));
for a = 1:n_alpha
    r = res_alpha(a);
    fprintf('  %-10.3f  %8.1f  %8.2f  %8.4f  %8.4f  %8d  %8d\n', ...
        r.alpha, r.count_mean, r.delay_mean, r.sens_mean, r.sim_mean, ...
        r.n_sadar, r.n_tidak);
end
fprintf('  %s\n', repmat('-', 1, 66));

% Skor komposit: Sens + Sim - Delay_norm
delays_all = [res_alpha.delay_mean];
d_max = max(delays_all);
if d_max > 0, d_norm = delays_all / d_max; else, d_norm = zeros(size(delays_all)); end
skor = [res_alpha.sens_mean] + [res_alpha.sim_mean] - d_norm;

fprintf('\n  Skor komposit (Sens + Sim - Delay_norm):\n');
[skor_best, idx_best_skor] = max(skor);
for a = 1:n_alpha
    if a == idx_best_skor
        fprintf('  alpha=%.3f → skor = %.4f ★ TERBAIK\n', ALPHA_LIST(a), skor(a));
    else
        fprintf('  alpha=%.3f → skor = %.4f\n', ALPHA_LIST(a), skor(a));
    end
end
ALPHA_BEST = ALPHA_LIST(idx_best_skor);
fprintf('  ★ ALPHA TERBAIK: %.3f\n\n', ALPHA_BEST);

%% ==================== STEP 4: SIMPAN ====================
fprintf('Step 4: Simpan alpha = %.3f ...\n', ALPHA_BEST);

idx_best = find([res_alpha.alpha] == ALPHA_BEST);
X            = res_alpha(idx_best).X;
y            = res_alpha(idx_best).y;
case_ids     = res_alpha(idx_best).case_ids;
seg_valid    = res_alpha(idx_best).seg_valid;
all_segments = res_alpha(idx_best).all_segments;
ALPHA        = ALPHA_BEST;

save(fullfile(DATA_FOLDER, 'segmented_ctxseg.mat'), ...
    'X', 'y', 'case_ids', 'all_segments', 'seg_valid', ...
    'results', 'res_alpha', ...
    'W', 'S', 'ALPHA', 'ALPHA_LIST', 'W_SEC', 'Fs', '-v7.3');
fprintf('  OK: segmented_ctxseg.mat\n');
fprintf('  X [%d x %d] + y [%d x 1]\n\n', size(X,1), size(X,2), length(y));

%% ==================== STEP 5: FIGURES ====================
fprintf('Step 5: Plot ...\n\n');
clr_alpha = lines(n_alpha);
k = 1;
eeg_fin = results(k).eeg_final(:)';
bis_k   = results(k).bis(:)';
dur = 120; N = min(dur*Fs, length(eeg_fin)); t = (0:N-1)/Fs;

%% === FIGURE 1: SEGMENTASI TIAP ALPHA ===
figure('Color','w','Position',[30 30 1600 900]);
sgtitle(sprintf('Figure 1 — Segmentasi case%d (%d nilai \\alpha)', k, n_alpha), ...
    'FontWeight','bold','FontSize',14);
for a = 1:n_alpha
    [bnd_a, ~] = ctxseg_engine(eeg_fin, W, S, ALPHA_LIST(a));
    bnd_idx = find(bnd_a(1:N));
    subplot(n_alpha+1, 1, a);
    plot(t, eeg_fin(1:N), 'Color',[0.7 0.7 0.7]); hold on;
    for i = 1:length(bnd_idx)
        xline(bnd_idx(i)/Fs, '-', 'Color',clr_alpha(a,:), 'LineWidth',1, 'HandleVisibility','off');
    end
    grid on; ylabel('EEG'); xlim([0 dur]);
    title(sprintf('\\alpha=%.3f → %d batas', ALPHA_LIST(a), length(bnd_idx)));
end
subplot(n_alpha+1, 1, n_alpha+1); hold on;
gambar_zona_bis(dur, BIS_BAWAH, BIS_ATAS);
plot(t, bis_k(1:N), 'k', 'LineWidth',1.5);
yline(BIS_BAWAH,'--r','65','LineWidth',1,'HandleVisibility','off');
yline(BIS_ATAS,'--g','85','LineWidth',1,'HandleVisibility','off');
grid on; ylabel('BIS'); ylim([0 100]); xlim([0 dur]); xlabel('Time (s)');

%% === FIGURE 2: DISTRIBUSI PANJANG SEGMEN ===
figure('Color','w','Position',[50 50 1500 700]);
sgtitle('Figure 2 — Distribusi Panjang Segmen','FontWeight','bold','FontSize',14);
for a = 1:n_alpha
    lens = res_alpha(a).seg_lengths;
    subplot(2, n_alpha, a);
    histogram(lens, 50, 'FaceColor',clr_alpha(a,:), 'EdgeColor','w');
    hold on; xline(W_SEC,'r--','LineWidth',1.5);
    xline(median(lens),'k--',sprintf('Med=%.1fs',median(lens)),'LineWidth',1.5);
    set(gca, 'YScale','log'); grid on;
    title(sprintf('\\alpha=%.3f (N=%d)', ALPHA_LIST(a), length(lens)));
    xlabel('Detik'); ylabel('Jumlah (log)');
    subplot(2, n_alpha, n_alpha + a);
    lens_tail = lens(lens > W_SEC + 0.5);
    if ~isempty(lens_tail)
        histogram(lens_tail, 30, 'FaceColor',clr_alpha(a,:), 'EdgeColor','w');
        hold on; xline(median(lens_tail),'k--',sprintf('Med=%.1fs',median(lens_tail)),'LineWidth',1.5);
        grid on; title(sprintf('> %ds (N=%d)', W_SEC, numel(lens_tail)));
    end
    xlabel('Detik'); ylabel('Jumlah');
end

%% === FIGURE 3: BOXPLOT ===
figure('Color','w','Position',[100 100 700 500]);
all_lens_box=[]; all_group=[];
for a=1:n_alpha
    l=res_alpha(a).seg_lengths(:); all_lens_box=[all_lens_box;l]; all_group=[all_group;a*ones(size(l))];
end
boxplot(all_lens_box, all_group, 'Labels', ...
    arrayfun(@(x)sprintf('%.3f',x),ALPHA_LIST,'Uni',0), 'Colors',clr_alpha,'Widths',0.6);
hold on; yline(W_SEC,'r--','LineWidth',1.5,'HandleVisibility','off');
grid on; title('Figure 3 — Boxplot Panjang Segmen','FontWeight','bold'); ylabel('Detik');

%% === FIGURE 4: BAR KELAS ===
figure('Color','w','Position',[100 100 800 500]);
bd = zeros(n_alpha,3);
for a=1:n_alpha, bd(a,:)=[res_alpha(a).n_sadar, res_alpha(a).n_tidak, res_alpha(a).n_transisi]; end
bb = bar(bd,'grouped');
bb(1).FaceColor=[0.3 0.7 0.3]; bb(2).FaceColor=[0.8 0.3 0.3]; bb(3).FaceColor=[0.7 0.7 0.7];
set(gca,'XTickLabel',arrayfun(@(x)sprintf('%.3f',x),ALPHA_LIST,'Uni',0));
legend('Sadar','Tidak Sadar','Transisi'); grid on;
title('Figure 4 — Segmen per Kelas','FontWeight','bold'); ylabel('Jumlah');

%% === FIGURE 5: PSD ===
figure('Color','w','Position',[30 30 1600 800]);
sgtitle('Figure 5 — PSD Sadar vs Tidak Sadar','FontWeight','bold','FontSize',14);
freq2 = (0:W/2-1) * Fs / W;
for a = 1:n_alpha
    sv_a=res_alpha(a).seg_valid; n_sv=length(sv_a);
    psd_all=zeros(n_sv,W/2); lbl_all=zeros(n_sv,1);
    for i=1:n_sv
        win=sv_a(i).eeg_win(:).*hamming(W);
        ps=10*log10(abs(fft(win,W)).^2/W+1e-12);
        psd_all(i,:)=ps(1:W/2)'; lbl_all(i)=sv_a(i).label;
    end
    psd_s=psd_all(lbl_all==1,:); psd_t=psd_all(lbl_all==0,:);
    res_alpha(a).psd_sadar=psd_s; res_alpha(a).psd_tidak=psd_t;
    subplot(2,n_alpha,a); hold on;
    if ~isempty(psd_t)
        fill([freq2 fliplr(freq2)],[mean(psd_t)+std(psd_t) fliplr(mean(psd_t)-std(psd_t))],...
            'r','FaceAlpha',0.15,'EdgeColor','none','HandleVisibility','off');
        plot(freq2,mean(psd_t),'r','LineWidth',1.5,'DisplayName','Tidak Sadar');
    end
    if ~isempty(psd_s)
        fill([freq2 fliplr(freq2)],[mean(psd_s)+std(psd_s) fliplr(mean(psd_s)-std(psd_s))],...
            'g','FaceAlpha',0.15,'EdgeColor','none','HandleVisibility','off');
        plot(freq2,mean(psd_s),'g','LineWidth',1.5,'DisplayName','Sadar');
    end
    grid on; legend('show','Location','northeast');
    title(sprintf('\\alpha=%.3f',ALPHA_LIST(a))); xlabel('Hz'); ylabel('dB'); xlim([0 40]);
    subplot(2,n_alpha,n_alpha+a); hold on; gambar_band_eeg();
    if ~isempty(psd_t), plot(freq2,mean(psd_t),'r','LineWidth',2,'DisplayName','TdkSadar'); end
    if ~isempty(psd_s), plot(freq2,mean(psd_s),'g','LineWidth',2,'DisplayName','Sadar'); end
    grid on; legend('show'); xlabel('Hz'); ylabel('dB'); xlim([0 40]);
end

%% === FIGURE 6: BAND POWER ===
figure('Color','w','Position',[50 50 1500 500]);
sgtitle('Figure 6 — Band Power','FontWeight','bold','FontSize',14);
band_edges=[0.5 4;4 8;8 13;13 30;30 63];
band_names={'\delta','\theta','\alpha','\beta','\gamma'};
for a=1:n_alpha
    subplot(1,n_alpha,a); hold on;
    psa=res_alpha(a).psd_sadar; pta=res_alpha(a).psd_tidak;
    bps=zeros(size(psa,1),5); bpt=zeros(size(pta,1),5);
    for bb=1:5
        f1=max(round(band_edges(bb,1)*W/Fs)+1,1); f2=min(round(band_edges(bb,2)*W/Fs),W/2);
        if ~isempty(psa), bps(:,bb)=mean(psa(:,f1:f2),2); end
        if ~isempty(pta), bpt(:,bb)=mean(pta(:,f1:f2),2); end
    end
    bw=0.35;
    if ~isempty(bpt), bar((1:5)-bw/2,mean(bpt),bw,'FaceColor',[0.8 0.3 0.3],'DisplayName','TdkSadar'); end
    if ~isempty(bps), bar((1:5)+bw/2,mean(bps),bw,'FaceColor',[0.3 0.7 0.3],'DisplayName','Sadar'); end
    if ~isempty(bpt), errorbar((1:5)-bw/2,mean(bpt),std(bpt),'k.','HandleVisibility','off'); end
    if ~isempty(bps), errorbar((1:5)+bw/2,mean(bps),std(bps),'k.','HandleVisibility','off'); end
    set(gca,'XTick',1:5,'XTickLabel',band_names); legend('show'); grid on;
    title(sprintf('\\alpha=%.3f',ALPHA_LIST(a))); ylabel('dB');
end

%% === FIGURE 7: SPECTROGRAM + BOUNDARIES (style Fig.4 paper) ===
figure('Color','w','Position',[50 50 1400 900]);
sgtitle(sprintf('Figure 7 — Spectrogram + Boundaries case%d (\\alpha=%.3f)', k, ALPHA_BEST), ...
    'FontWeight','bold','FontSize',14);

% Hitung boundary untuk alpha terpilih
[bnd_best, ~] = ctxseg_engine(eeg_fin, W, S, ALPHA_BEST);
det_idx = find(bnd_best(1:N));
lbl_k = results(k).label(:)';
gt_idx = find(diff(lbl_k(1:N)) ~= 0);

% --- Panel A: Sinyal EEG + boundaries (seperti Fig.4A) ---
ax1 = subplot(4,1,1);
plot(t, eeg_fin(1:N), 'Color', [0.5 0.5 0.5], 'LineWidth', 0.5); hold on;
for i = 1:length(gt_idx)
    xline(gt_idx(i)/Fs, ':', 'Color', [0.4 0.4 0.4], 'LineWidth', 1.5, 'HandleVisibility','off');
end
for i = 1:length(det_idx)
    plot(det_idx(i)/Fs, eeg_fin(det_idx(i)), 'p', 'MarkerSize', 10, ...
        'MarkerFaceColor', [1 0.5 0], 'MarkerEdgeColor', [0.8 0.3 0], 'HandleVisibility','off');
end
plot(NaN, NaN, 'p', 'MarkerSize', 10, 'MarkerFaceColor', [1 0.5 0], 'DisplayName', 'Detected boundary');
plot(NaN, NaN, ':', 'Color', [0.4 0.4 0.4], 'LineWidth', 1.5, 'DisplayName', 'Ground-truth boundary');
legend('show', 'Location', 'northeast', 'Box', 'off', 'FontSize', 9);
ylabel('EEG'); xlim([0 dur/Fs*Fs]); grid on; box off;
title('A: Generated signal with detected (★) and ground-truth (⋮) boundaries', 'FontWeight','normal');
set(gca, 'XTickLabel', []);

% --- Panel B: BIS + zona + boundaries ---
ax2 = subplot(4,1,2);
hold on; gambar_zona_bis(dur, BIS_BAWAH, BIS_ATAS);
plot(t, bis_k(1:N), 'k', 'LineWidth', 1.5);
for i = 1:length(gt_idx)
    xline(gt_idx(i)/Fs, ':', 'Color', [0.4 0.4 0.4], 'LineWidth', 1.5, 'HandleVisibility','off');
end
for i = 1:length(det_idx)
    xline(det_idx(i)/Fs, '-', 'Color', [1 0.5 0], 'LineWidth', 1, 'HandleVisibility','off');
end
yline(BIS_BAWAH,'--r','65','LineWidth',1,'HandleVisibility','off');
yline(BIS_ATAS,'--g','85','LineWidth',1,'HandleVisibility','off');
ylabel('BIS'); ylim([0 100]); xlim([0 dur]); grid on; box off;
title('B: BIS trace with consciousness zones', 'FontWeight','normal');
set(gca, 'XTickLabel', []);

% --- Panel C: Boundary per alpha (ringkas, 1 panel) ---
ax3 = subplot(4,1,3);
hold on;
y_offset = 0;
ytick_pos = [];
ytick_lbl = {};
for a = n_alpha:-1:1
    [bnd_a, ~] = ctxseg_engine(eeg_fin, W, S, ALPHA_LIST(a));
    bnd_a_idx = find(bnd_a(1:N));
    for i = 1:length(bnd_a_idx)
        plot([bnd_a_idx(i)/Fs bnd_a_idx(i)/Fs], [y_offset y_offset+0.8], ...
            '-', 'Color', clr_alpha(a,:), 'LineWidth', 1.5);
    end
    ytick_pos = [ytick_pos, y_offset + 0.4];
    ytick_lbl = [ytick_lbl, sprintf('\\alpha=%.3f (%d)', ALPHA_LIST(a), length(bnd_a_idx))];
    y_offset = y_offset + 1;
end
% GT boundaries sebagai garis abu-abu di belakang
for i = 1:length(gt_idx)
    plot([gt_idx(i)/Fs gt_idx(i)/Fs], [0 y_offset], ':', 'Color', [0.7 0.7 0.7], ...
        'LineWidth', 1, 'HandleVisibility','off');
end
set(gca, 'YTick', ytick_pos, 'YTickLabel', ytick_lbl, 'FontSize', 8);
ylim([-0.2 y_offset+0.2]); xlim([0 dur]); grid on; box off;
title('C: Boundary positions per \\alpha (grey = ground-truth)', 'FontWeight','normal');
set(gca, 'XTickLabel', []);

% --- Panel E: Spectrogram besar (seperti Fig.4E) ---
ax4 = subplot(4,1,4);
[~, F_sp, T_sp, P_sp] = spectrogram(eeg_fin(1:N), hamming(256), 192, 512, Fs);
imagesc(T_sp, F_sp, 10*log10(P_sp + 1e-12));
axis xy; colormap(ax4, jet); cb = colorbar; ylabel(cb, 'Power/freq (dB/Hz)');
hold on;
% GT boundaries = garis putih putus-putus (seperti paper)
for i = 1:length(gt_idx)
    xline(gt_idx(i)/Fs, '--', 'Color', 'w', 'LineWidth', 2);
end
% Detected boundaries = garis putih putus-putus tipis
for i = 1:length(det_idx)
    xline(det_idx(i)/Fs, '--', 'Color', [1 0.8 0], 'LineWidth', 1.5);
end
ylim([0 50]); xlim([0 dur]);
xlabel('Time (s)'); ylabel('Frequency (Hz)');
title('E: Spectrogram — white dashed = GT, yellow dashed = detected', 'FontWeight','normal');

linkaxes([ax1 ax2 ax3 ax4], 'x');

%% === FIGURE 8: METRIK PAPER ===
figure('Color','w','Position',[100 50 1000 600]);
sgtitle('Figure 8 — Metrik Paper (Zhou et al. Table II)','FontWeight','bold','FontSize',14);
astr = arrayfun(@(x)sprintf('%.3f',x),ALPHA_LIST,'Uni',0);

subplot(2,2,1); bar([res_alpha.delay_mean],'FaceColor',[0.9 0.4 0.3]);
set(gca,'XTickLabel',astr); grid on; title('Delay↓ (detik)'); ylabel('s'); xlabel('\alpha');

subplot(2,2,2); bar([res_alpha.sens_mean],'FaceColor',[0.3 0.7 0.4]);
set(gca,'XTickLabel',astr); grid on; ylim([0 1.05]); title('Sensitivity↑'); xlabel('\alpha');

subplot(2,2,3); bar([res_alpha.sim_mean],'FaceColor',[0.3 0.5 0.8]);
set(gca,'XTickLabel',astr); grid on; ylim([0 1.05]); title('Similarity↑ (Fournier 2012)'); xlabel('\alpha');

subplot(2,2,4); bar(skor,'FaceColor',[0.5 0.3 0.7]); hold on;
bar(idx_best_skor,skor(idx_best_skor),'FaceColor',[1 0.8 0.2]);
set(gca,'XTickLabel',astr); grid on; title('Skor (Sens+Sim-Delay_{norm})'); xlabel('\alpha');

%% === FIGURE 9: CONTOH SEGMEN ===
figure('Color','w','Position',[50 50 1400 800]);
sgtitle(sprintf('Figure 9 — Contoh Segmen (\\alpha=%.3f)',ALPHA_BEST),'FontWeight','bold','FontSize',14);
idx_s=find(y==1,3,'first'); idx_ts=find(y==0,3,'first');
for row=1:3
    if row<=length(idx_s)
        sg=seg_valid(idx_s(row)); subplot(3,2,(row-1)*2+1);
        plot((0:W-1)/Fs,sg.eeg_win,'Color',[0.2 0.6 0.2]); grid on;
        title(sprintf('SADAR | case%d | %.1fs',sg.case_id,sg.len_detik),'Color',[0 0.5 0]);
        ylabel('Scaled'); if row==3, xlabel('Time (s)'); end
    end
    if row<=length(idx_ts)
        sg=seg_valid(idx_ts(row)); subplot(3,2,(row-1)*2+2);
        plot((0:W-1)/Fs,sg.eeg_win,'Color',[0.7 0.2 0.2]); grid on;
        title(sprintf('TIDAK SADAR | case%d | %.1fs',sg.case_id,sg.len_detik),'Color',[0.7 0 0]);
        ylabel('Scaled'); if row==3, xlabel('Time (s)'); end
    end
end

fprintf('\n══════════════════════════════════════════\n');
fprintf('  SELESAI! Alpha=%.3f | X[%dx%d] | S=%d TS=%d\n', ...
    ALPHA_BEST, size(X,1), size(X,2), sum(y==1), sum(y==0));
fprintf('══════════════════════════════════════════\n');

%% =================== FUNGSI LOKAL ===================

function [boundaries, seg_info] = ctxseg_engine(x, w, s, alpha)
% CTXSEG — faithful port of seg_ttest.py (Zhou et al. 2026)
    x = x(:)';
    N = length(x);
    boundaries = false(1, N);
    ham = hamming(w)';
    half = floor(w/2) + 1;
    dof = floor(w / 2);
    t_thresh = tinv(1 - alpha/2, dof);
    lfftm = @(pos) log(abs(fft(x(pos:pos+w-1) .* ham)) + 1e-12);
    r  = 1;
    wr = lfftm(r);
    wr = wr(1:half);
    for t_pos = (1 + s) : s : (N - w + 1)
        wt = lfftm(t_pos);
        wt = wt(1:half);
        d  = wr - wt;
        dm = mean(d);
        sd = std(d, 0);
        if sd == 0, continue; end
        t_stat = dm / (sd / sqrt(half));
        is_valid = (r + s) <= t_pos;
        if is_valid && abs(t_stat) > t_thresh
            b = t_pos + w - 1;
            if b <= N
                boundaries(b) = true;
            end
            r = b + 1;
            if r + w - 1 <= N
                wr = lfftm(r);
                wr = wr(1:half);
            else
                break
            end
        end
    end
    bnd_pos = find(boundaries);
    seg_info = struct('start',{},'stop',{},'length',{});
    seg_start = 1;
    for i = 1:length(bnd_pos)
        seg_info(i).start  = seg_start;
        seg_info(i).stop   = bnd_pos(i);
        seg_info(i).length = bnd_pos(i) - seg_start + 1;
        seg_start = bnd_pos(i) + 1;
    end
    if seg_start <= N
        seg_info(end+1).start  = seg_start;
        seg_info(end).stop     = N;
        seg_info(end).length   = N - seg_start + 1;
    end
end


function delay = detection_delay(ref, hyp, sfreq)
    N = length(ref);
    ref_pos = find(ref == '1');
    hyp_pos = find(hyp == '1');
    if isempty(ref_pos), delay = 0; return; end
    max_time = N / sfreq;
    ref_times = (ref_pos - 1) / sfreq;
    hyp_times = (hyp_pos - 1) / sfreq;
    hyp_times = [hyp_times, max_time];
    delays = zeros(size(ref_times));
    for i = 1:length(ref_times)
        idx = find(hyp_times >= ref_times(i), 1, 'first');
        if isempty(idx), idx = length(hyp_times); end
        delays(i) = hyp_times(idx) - ref_times(i);
    end
    delay = mean(delays);
end


function sens = detection_sensitivity(ref, hyp, sfreq)
    ref_pos = find(ref == '1');
    hyp_pos = find(hyp == '1');
    if isempty(ref_pos), sens = 1.0; return; end
    if isempty(hyp_pos), sens = 0.0; return; end
    ref_times = (ref_pos - 1) / sfreq;
    hyp_times = (hyp_pos - 1) / sfreq;
    ref_with_hyp = zeros(size(hyp_times));
    for i = 1:length(hyp_times)
        idx = find(ref_times > hyp_times(i), 1, 'first') - 1;
        if isempty(idx), idx = length(ref_times); end
        ref_with_hyp(i) = idx;
    end
    ref_with_hyp = ref_with_hyp(ref_with_hyp >= 1);
    ref_with_hyp = unique(ref_with_hyp);
    sens = length(ref_with_hyp) / length(ref_times);
end


function sim = boundary_similarity_approx(ref, hyp, n_t)
    ref_pos = find(ref == '1');
    hyp_pos = find(hyp == '1');
    if isempty(ref_pos) && isempty(hyp_pos), sim = 1.0; return; end
    if isempty(ref_pos) || isempty(hyp_pos), sim = 0.0; return; end
    matched_hyp = false(size(hyp_pos));
    matches = 0;
    for i = 1:length(ref_pos)
        dists = abs(hyp_pos - ref_pos(i));
        [min_d, min_j] = min(dists);
        if min_d <= n_t && ~matched_hyp(min_j)
            matches = matches + 1;
            matched_hyp(min_j) = true;
        end
    end
    precision = matches / length(hyp_pos);
    recall    = matches / length(ref_pos);
    if precision + recall > 0
        sim = 2 * precision * recall / (precision + recall);
    else
        sim = 0;
    end
end


function gambar_band_eeg()
    yl=ylim;
    fill([0.5 4 4 0.5],[yl(1) yl(1) yl(2) yl(2)],[.85 .85 1],'EdgeColor','none','FaceAlpha',.25,'HandleVisibility','off');
    fill([4 8 8 4],[yl(1) yl(1) yl(2) yl(2)],[.85 1 .85],'EdgeColor','none','FaceAlpha',.25,'HandleVisibility','off');
    fill([8 13 13 8],[yl(1) yl(1) yl(2) yl(2)],[1 1 .8],'EdgeColor','none','FaceAlpha',.25,'HandleVisibility','off');
    fill([13 30 30 13],[yl(1) yl(1) yl(2) yl(2)],[1 .88 .8],'EdgeColor','none','FaceAlpha',.25,'HandleVisibility','off');
    text(2.25,yl(2)-3,'\delta','FontSize',11,'HorizontalAlignment','center');
    text(6,yl(2)-3,'\theta','FontSize',11,'HorizontalAlignment','center');
    text(10.5,yl(2)-3,'\alpha','FontSize',11,'HorizontalAlignment','center');
    text(21.5,yl(2)-3,'\beta','FontSize',11,'HorizontalAlignment','center');
end


function gambar_zona_bis(dur, bawah, atas)
    fill([0 dur dur 0],[0 0 bawah bawah],[1 .85 .85],'EdgeColor','none','FaceAlpha',.5,'HandleVisibility','off');
    fill([0 dur dur 0],[atas atas 100 100],[.85 1 .85],'EdgeColor','none','FaceAlpha',.5,'HandleVisibility','off');
    fill([0 dur dur 0],[bawah bawah atas atas],[.92 .92 .92],'EdgeColor','none','FaceAlpha',.5,'HandleVisibility','off');
end