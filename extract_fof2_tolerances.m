function T = extract_fof2_tolerances(out_dir)
% EXTRACT_FOF2_TOLERANCES Reads saved *_profile_eval_results.mat files and
% computes foF2 error tolerance percentages within +/-0.1, +/-0.2, and +/-0.5 MHz.

if nargin < 1 || isempty(out_dir)
    out_dir = 'N:\cadi_synced_out';
end

models = {
    '6ch_combined',  'cadi_unet_6ch_combined_profile_eval_results.mat'
    '3ch_noisy_only','cadi_unet_3ch_noisy_only_profile_eval_results.mat'
    '3ch_mixed',     'cadi_unet_3ch_mixed_profile_eval_results.mat'
    '1ch_noisy_only','cadi_unet_1ch_noisy_only_profile_eval_results.mat'
    '3ch_filtered',  'cadi_unet_3ch_filtered_profile_eval_results.mat'
    '1ch_mixed',     'cadi_unet_1ch_mixed_profile_eval_results.mat'
    };

nM = size(models, 1);
ModelName  = cell(nM, 1);
EdgeChoice = cell(nM, 1);
N_Total    = zeros(nM, 1);
N_Valid    = zeros(nM, 1);
Det_Pct    = nan(nM, 1);
MAE_MHz    = nan(nM, 1);
RMSE_MHz   = nan(nM, 1);
Bias_MHz   = nan(nM, 1);
Tol_01_Pct = nan(nM, 1);
Tol_02_Pct = nan(nM, 1);
Tol_05_Pct = nan(nM, 1);

for i = 1:nM
    m_label = models{i, 1};
    fpath   = fullfile(out_dir, models{i, 2});
    ModelName{i} = m_label;

    if ~isfile(fpath)
        warning('File not found: %s', fpath);
        EdgeChoice{i} = 'MISSING';
        continue;
    end

    S = load(fpath, 'evalResults');
    res = S.evalResults;

    if isfield(res, 'edge_choice')
        EdgeChoice{i} = char(res.edge_choice);
    else
        EdgeChoice{i} = 'unknown';
    end

    if isfield(res, 'foF2_error')
        err_all = res.foF2_error(:);
    else
        err_all = res.foF2_pred(:) - res.foF2_true(:);
    end

    N_Total(i) = numel(err_all);
    valid_mask = ~isnan(err_all);
    err = err_all(valid_mask);
    N_Valid(i) = numel(err);

    if isfield(res, 'detection_rate')
        Det_Pct(i) = res.detection_rate;
    else
        Det_Pct(i) = 100.0 * N_Valid(i) / max(N_Total(i), 1);
    end

    abs_err = abs(err);
    MAE_MHz(i)  = mean(abs_err);
    RMSE_MHz(i) = sqrt(mean(err .^ 2));
    Bias_MHz(i) = mean(err);

    Tol_01_Pct(i) = 100.0 * mean(abs_err <= 0.1);
    Tol_02_Pct(i) = 100.0 * mean(abs_err <= 0.2);
    Tol_05_Pct(i) = 100.0 * mean(abs_err <= 0.5);
end

T = table(ModelName, EdgeChoice, N_Total, N_Valid, Det_Pct, ...
    MAE_MHz, RMSE_MHz, Bias_MHz, Tol_01_Pct, Tol_02_Pct, Tol_05_Pct);

fprintf('\n%-16s | %-6s | %6s | %6s | %7s | %6s | %7s | %7s | %6s | %6s | %6s\n', ...
    'Model', 'Edge', 'N_Tot', 'N_Val', 'Det(%)', 'MAE', 'RMSE', 'Bias', '<=0.1', '<=0.2', '<=0.5');
fprintf('%s\n', repmat('-', 1, 108));

for i = 1:nM
    fprintf('%-16s | %-6s | %6d | %6d | %6.2f%% | %6.3f | %7.3f | %+7.3f | %5.1f%% | %5.1f%% | %5.1f%%\n', ...
        ModelName{i}, EdgeChoice{i}, N_Total(i), N_Valid(i), Det_Pct(i), ...
        MAE_MHz(i), RMSE_MHz(i), Bias_MHz(i), Tol_01_Pct(i), Tol_02_Pct(i), Tol_05_Pct(i));
end

csv_path = fullfile(out_dir, 'fof2_tolerance_summary.csv');
writetable(T, csv_path);
fprintf('\nSaved summary table to: %s\n', csv_path);
end