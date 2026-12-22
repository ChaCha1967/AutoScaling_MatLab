% =========================================================================
% RUN_CADI_ANALYZE_ANNUAL_STATS_WITH_DAVID
% Execution wrapper script for comparing Neural Networks against David's
% shared manual scaling reference data (<outBaseDir>/<Station>/CADI_Summary_*_David.mat).
% Reads Base Summary (<Station>/base_<polanTag>/) + lightweight QC Sidecar
% (<Station>/<Year>_stat_<polanTag>_<qcTag>/) and saves logs & PNGs into
% <Station>/<Year>_stat_<polanTag>_<qcTag>/metrics_David/.
% =========================================================================
clear; clc; close all;

outBaseDir = 'N:/cadi_proc/';
davidDir   = 'N:/cadi_synced/RB/2009_p1_m1_p1_m1/';
sStation   = 'RB';
targetYear = 2009;

% Experiment tags (must match the run_cadi_analyze_annual_stats run to evaluate)
polanTag = 'p1';   % 'p1' = Stage 1 POLAN, 'p2' = future POLAN tuning
qcTag    = 'qc2';  % 'qc1' = Stage 1 v1.0, 'qc2' = QC v2.0, 'qc3' = custom
runTag   = sprintf('%s_%s', polanTag, qcTag);

opts = struct();
opts.polanTag          = polanTag;
opts.qcTag             = qcTag;
opts.expectedQcVersion = '';    % Optional guard, e.g. 'v2.0' for qc2
opts.forceRebuild      = false; % Applies to David's shared cache (<Station>/CADI_Summary_*_David.mat)
opts.tecScaleFactor    = 1.0;   % TEC scaling factor for David's data (1.0 = true Bottomside EC)

% List of all 9 neural network variants to compare against David's reference
opts.models(1).label = '6ch-combined';
opts.models(2).label = '3ch-noisy-only';
opts.models(3).label = '3ch-mixed-raw';
opts.models(4).label = '3ch-mixed';
opts.models(5).label = '3ch-filtered';
opts.models(6).label = '1ch-noisy-only';
opts.models(7).label = '1ch-mixed-raw';
opts.models(8).label = '1ch-mixed';
opts.models(9).label = '3ch-noisy-only-center';

% Enable automated logging inside <Station>/<Year>_stat_<runTag>/
statDir = fullfile(outBaseDir, sStation, sprintf('%04d_stat_%s', targetYear, runTag));
if ~exist(statDir, 'dir'), mkdir(statDir); end

diaryFile = fullfile(statDir, sprintf('CADI_David_Stats_%s_%04d_%s.log', sStation, targetYear, runTag));
if isfile(diaryFile) && opts.forceRebuild
    delete(diaryFile);
end
diary(diaryFile);
diary on;
fprintf('\n[%s] START run_cadi_analyze_annual_stats_with_david | %s %d | runTag=%s | expectedQcVersion="%s"\n', ...
    char(datetime('now', 'Format', 'yyyy-MM-dd HH:mm:ss')), sStation, targetYear, runTag, opts.expectedQcVersion);

% Execute the David comparison pipeline
davidStats = cadi_analyze_annual_stats_with_david(outBaseDir, davidDir, sStation, targetYear, opts);

diary off;
fprintf('Analysis complete (runTag=%s). Plots: %s | Log: %s\n', ...
    runTag, fullfile(statDir, 'metrics_David'), diaryFile);
