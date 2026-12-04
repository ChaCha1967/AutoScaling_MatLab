% RUN_CADI_HISTOGRAM_FOF2_EVAL
% Fast implementation and evaluation of the Lynn (2018) histogram-based
% foF2-only autoscaling method on the independent 10% CADI test set (5239 sessions).
% Compares O+X combined, O-only, X-only, and Amp-only histograms on both
% filtered (*.mat) and raw (*o.mat) 3-channel tensors with threshold sweep.

clear; clc; close all;

%% 1. Configuration
model_mat   = 'N:\cadi_proc\cadi_unet_3ch_noisy_only.mat'; % Used only to load splitData
out_fig_dir = 'N:\cadi_synced_out';
max_files   = Inf; % Set to e.g. 500 for a quick test, or Inf for all 5239 test sessions

% Height gates (km) following Lynn (2018)
h_F_min = 180;
h_F_max = 550;
h_E_min = 85;
h_E_max = 130;

% Threshold sweep for Task 3.1b (relative to peak of F-region frequency histogram)
rel_thresholds = [0.10, 0.15, 0.20, 0.25, 0.30, 0.35, 0.40];
min_abs_power  = 0.30; % Minimum absolute summed normalized amplitude to reject empty/blackout sessions

% Approximate electron gyrofrequency fH (MHz) at F2 peak (~280 km) by station code
fH_map = containers.Map( ...
    {'RB', 'EU', 'CA', 'PO', 'HA', 'FS', 'GI', 'SA', 'CH', 'IQ'}, ...
    {1.56, 1.54, 1.58, 1.56, 1.59, 1.55, 1.52, 1.50, 1.58, 1.52} );
fH_default = 1.56;

%% 2. Load Test Split
fprintf('Loading test split from %s...\n', model_mat);
S_mod = load(model_mat, 'splitData');
test_orig_files = S_mod.splitData.test_orig;
N_total = min(numel(test_orig_files), max_files);
fprintf('Evaluating %d independent test sessions...\n', N_total);

% Preallocate ground truth and predictions: [N_total x nThresh x 4_modes]
% Modes: 1=O+X Combined, 2=O-only, 3=X-only(shifted), 4=Amp-only(shifted)
nT = numel(rel_thresholds);
foF2_true = nan(N_total, 1);
pred_filt = nan(N_total, nT, 4);
pred_raw  = nan(N_total, nT, 4);

% Save a few examples for diagnostic plotting
example_indices = round(linspace(10, N_total-10, 6));
examples = struct([]);

t0 = tic;
for i = 1:N_total
    f_raw = test_orig_files{i};
    % Derive corresponding filtered file path (remove trailing 'o' before '.mat')
    f_filt = regexprep(f_raw, 'o\.mat$', '.mat');

    if ~isfile(f_raw) || ~isfile(f_filt)
        continue;
    end

    % Determine station gyrofrequency fH
    [~, baseName] = fileparts(f_filt);
    stCode = upper(baseName(1:min(2, end)));
    if isKey(fH_map, stCode), fH = fH_map(stCode); else, fH = fH_default; end

    % Load raw and filtered tensors + grids + ground truth mask
    D_raw  = load(f_raw,  'X_tensor', 'f_grid', 'h_grid', 'Y_mask');
    D_filt = load(f_filt, 'X_tensor');

    f_grid = double(D_raw.f_grid(:)'); % 1 x W (MHz)
    h_grid = double(D_raw.h_grid(:));  % H x 1 (km)

    % Ground truth foF2 from reference mask
    has_mask = any(D_raw.Y_mask > 0, 1);
    if ~any(has_mask), continue; end
    foF2_true(i) = max(f_grid(has_mask));

    % Evaluate across threshold sweep
    for tIdx = 1:nT
        thr = rel_thresholds(tIdx);
        [pred_filt(i, tIdx, :), dbg_f] = estimate_fof2_hist( ...
            double(D_filt.X_tensor), f_grid, h_grid, fH, h_F_min, h_F_max, h_E_min, h_E_max, thr, min_abs_power);
        [pred_raw(i, tIdx, :), ~] = estimate_fof2_hist( ...
            double(D_raw.X_tensor),  f_grid, h_grid, fH, h_F_min, h_F_max, h_E_min, h_E_max, thr, min_abs_power);

        % Store diagnostic examples for the 2nd threshold (rel_thresh = 0.10)
        if tIdx == 2 && ismember(i, example_indices)
            exIdx = numel(examples) + 1;
            examples(exIdx).name      = baseName;
            examples(exIdx).X_filt    = double(D_filt.X_tensor);
            examples(exIdx).f_grid    = f_grid;
            examples(exIdx).h_grid    = h_grid;
            examples(exIdx).foF2_true = foF2_true(i);
            examples(exIdx).foF2_est  = pred_filt(i, tIdx, 1);
            examples(exIdx).dbg       = dbg_f;
        end
    end

    if mod(i, 1000) == 0 || i == N_total
        fprintf('  Processed %d / %d sessions (%.1f s)\n', i, N_total, toc(t0));
    end
end

%% 3. Print Summary Tables
modeNames = {'O+X Combined', 'O-only', 'X-only(shft)', 'Amp-only(shft)'};
validGT = ~isnan(foF2_true);
N_valid = sum(validGT);

fprintf('\n=========================================================================================\n');
fprintf('  HISTOGRAM-BASED foF2 EVALUATION (Lynn, 2018) | N = %d Test Sessions\n', N_valid);
fprintf('=========================================================================================\n');
fprintf('%-10s | %-6s | %-15s | %-7s | %-8s | %-8s | %-8s | %-6s\n', ...
    'Input', 'Thresh', 'Histogram Mode', 'Det.(%)', 'MAE(MHz)', 'RMSE', 'Bias', 'R');
fprintf('-----------------------------------------------------------------------------------------\n');

best_mae = Inf; best_cfg = struct();

for dType = 1:2
    if dType == 1, P = pred_filt; dLabel = 'Filtered';
    else,          P = pred_raw;  dLabel = 'Raw';
    end

    for tIdx = 1:nT
        for mIdx = 1:4
            est = P(validGT, tIdx, mIdx);
            gt  = foF2_true(validGT);
            ok  = ~isnan(est);
            detRate = 100 * sum(ok) / N_valid;
            if sum(ok) > 10
                err  = est(ok) - gt(ok);
                mae  = mean(abs(err));
                rmse = sqrt(mean(err.^2));
                bias = mean(err);
                Rmat = corrcoef(gt(ok), est(ok));
                Rval = Rmat(1,2);
            else
                mae = NaN; rmse = NaN; bias = NaN; Rval = NaN;
            end

            fprintf('%-10s | %6.2f | %-15s | %6.2f%% | %8.3f | %8.3f | %+8.3f | %6.3f\n', ...
                dLabel, rel_thresholds(tIdx), modeNames{mIdx}, detRate, mae, rmse, bias, Rval);

            if mIdx == 1 && detRate > 80 && mae < best_mae
                best_mae = mae;
                best_cfg = struct('dLabel', dLabel, 'thr', rel_thresholds(tIdx), ...
                    'gt', gt(ok), 'est', est(ok), 'mae', mae, 'rmse', rmse, ...
                    'bias', bias, 'R', Rval, 'detRate', detRate);
            end
        end
        fprintf('-----------------------------------------------------------------------------------------\n');
    end
end

%% 4. Plot 1: Diagnostic Examples (Filtered O+X Combined, Thr=0.10)
if ~isempty(examples)
    fig1 = figure('Color', 'w', 'Position', [80, 80, 1400, 750]);
    for k = 1:numel(examples)
        subplot(2, 3, k);
        ex = examples(k);
        % imagesc(ex.f_grid, ex.h_grid, ex.X_filt(:,:,1));
        pcolor(ex.f_grid, ex.h_grid, ex.X_filt(:,:,1));
        shading flat;
        set(gca, 'YDir', 'normal'); colormap(gca, gray); hold on;

        % Overlay scaled O+X cleaned histogram at the bottom of the ionogram
        h_ox = ex.dbg.H_OX_clean;
        if max(h_ox) > 0
            h_plot = 90 + 140 * (h_ox / max(h_ox));
            area(ex.f_grid, h_plot, 90, 'FaceColor', [0.1 0.5 0.9], 'FaceAlpha', 0.45, 'EdgeColor', 'b');
        end
        yline(h_F_min, '--y', 'LineWidth', 1);
        xline(ex.foF2_true, '-c', 'LineWidth', 2);
        if ~isnan(ex.foF2_est)
            xline(ex.foF2_est, '--r', 'LineWidth', 2);
        end
        ylim([85, 550]); xlim([1.5, 14]);
        xlabel('Frequency (MHz)'); ylabel('Virtual Height (km)');
        title(sprintf('%s | True: %.2f | Hist: %.2f MHz', ex.name, ex.foF2_true, ex.foF2_est), 'FontSize', 9);
        if k == 1
            legend({'O+X Hist', '180 km Gate', 'Reference foF2', 'Histogram foF2'}, 'Location', 'northeast', 'FontSize', 7);
        end
    end
    sgtitle('Histogram-Based foF2 Autoscaling Examples (O+X Combined, Filtered, Thr=0.10)', 'FontWeight', 'bold');
    saveas(fig1, fullfile(out_fig_dir, 'CADI_Histogram_foF2_Examples.png'));
end

%% 5. Plot 2: Best O+X Combined Error Distribution & Scatter
if isfield(best_cfg, 'gt')
    fig2 = figure('Color', 'w', 'Position', [150, 150, 1050, 430]);
    err = best_cfg.est - best_cfg.gt;

    subplot(1, 2, 1);
    histogram(err, linspace(-3, 3, 61), 'FaceColor', [0.2 0.5 0.8], 'EdgeColor', 'none');
    xline(0, '--k', 'LineWidth', 1.5);
    xline(best_cfg.bias, '-r', 'LineWidth', 1.5);
    grid on; xlabel('\DeltafoF2 = Hist - Ref (MHz)'); ylabel('Count');
    title(sprintf('foF2 Error (%s, Thr=%.2f) | MAE=%.3f, Bias=%+.3f MHz', ...
        best_cfg.dLabel, best_cfg.thr, best_cfg.mae, best_cfg.bias));

    subplot(1, 2, 2);
    scatter(best_cfg.gt, best_cfg.est, 8, [0.1 0.5 0.4], 'filled', 'MarkerFaceAlpha', 0.25);
    hold on; plot([1.5 12], [1.5 12], '--k', 'LineWidth', 1.5);
    grid on; xlim([1.5 10]); ylim([1.5 10]);
    xlabel('Reference foF2 (MHz)'); ylabel('Histogram foF2 (MHz)');
    title(sprintf('O+X Histogram vs Reference | Det=%.1f%%, R=%.3f, RMSE=%.3f MHz', ...
        best_cfg.detRate, best_cfg.R, best_cfg.rmse));

    saveas(fig2, fullfile(out_fig_dir, 'CADI_Histogram_foF2_Summary.png'));
    fprintf('Saved figures to %s\n', out_fig_dir);
end

%% Helper Function: Lynn (2018) Histogram Autoscaler
function [fof2_vec, dbg] = estimate_fof2_hist(X, f_grid, h_grid, fH, h_F_min, h_F_max, h_E_min, h_E_max, rel_thr, min_abs_power)
    fof2_vec = nan(1, 4);
    idx_F = (h_grid >= h_F_min) & (h_grid <= h_F_max);
    idx_E = (h_grid >= h_E_min) & (h_grid <= h_E_max);

    % 1. Form raw F-region frequency histograms (summed over virtual height)
    H_A = sum(X(idx_F, :, 1), 1); % Total amplitude
    H_O = sum(X(idx_F, :, 2), 1); % O-mode
    H_X = sum(X(idx_F, :, 3), 1); % X-mode

    % 2. Translate X-mode histogram onto O-mode frequency axis: fx = 0.5*(fH + sqrt(fH^2 + 4*fo^2))
    fx_for_fo = 0.5 * (fH + sqrt(fH^2 + 4 * (f_grid.^2)));
    H_X_shifted = interp1(f_grid, H_X, fx_for_fo, 'linear', 0);
    H_A_shifted = interp1(f_grid, H_A, fx_for_fo, 'linear', 0);

    % 3. Combined O+X histogram (Project.pdf Section 2)
    H_OX = H_O + H_X_shifted;

    % 4. Apply Lynn (2018) decision filters & extract rightmost frequency edge
    [fof2_vec(1), H_OX_clean] = extract_right_edge(H_OX,        f_grid, rel_thr, min_abs_power);
    [fof2_vec(2), ~]          = extract_right_edge(H_O,         f_grid, rel_thr, min_abs_power);
    [fof2_vec(3), ~]          = extract_right_edge(H_X_shifted, f_grid, rel_thr, min_abs_power);
    [fof2_vec(4), ~]          = extract_right_edge(H_A_shifted, f_grid, rel_thr, min_abs_power);

    dbg.H_OX_raw   = H_OX;
    dbg.H_OX_clean = H_OX_clean;
    dbg.H_E_max    = max(sum(X(idx_E, :, 1), 1));
end

function [f_crit, H_clean] = extract_right_edge(H, f_grid, rel_thr, min_abs_power)
    f_crit  = NaN;
    H_clean = H;
    peakVal = max(H_clean);
    if peakVal < min_abs_power
        H_clean(:) = 0;
        return;
    end

    % Thresholding
    thr = max(min_abs_power, rel_thr * peakVal);
    H_clean(H_clean < thr) = 0;

    % Lynn (2018) Decision Filter 1: 4-neighbor average check
    n = numel(H_clean);
    H_f1 = H_clean;
    for k = 3:(n-2)
        nbr_mean = 0.25 * (H_clean(k-2) + H_clean(k-1) + H_clean(k+1) + H_clean(k+2));
        if nbr_mean < (0.5 * thr)
            H_f1(k) = 0;
        end
    end

    % Lynn (2018) Decision Filter 2: 7-point median check
    med7 = movmedian(H_f1, 7);
    H_f1(med7 == 0) = 0;

    H_clean = H_f1;
    validBins = find(H_clean > 0);
    if ~isempty(validBins)
        f_crit = f_grid(validBins(end));
    end
end