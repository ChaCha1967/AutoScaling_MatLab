% =========================================================================
% RUN_CADI_ANALYZE_ANNUAL_STATS
% Unified execution wrapper script for the CADI annual statistical analysis
% and per-model foF2 (U-Net vs. POLAN) correlation diagnostic pipeline:
%   1. cadi_analyze_annual_stats.m             : Builds/loads read-only flat
%      Base Summaries in <outBaseDir>/<Station>/base_<polanTag>/, computes
%      lightweight QC Sidecars in <Station>/<Year>_stat_<polanTag>_<qcTag>/,
%      and exports multi-model diurnal & pairwise PNGs into .../metrics/.
%   2. cadi_analyze_annual_stats_correlation.m : Loads Base Summary + QC
%      Sidecar via cadi_load_summary_with_qc and exports Combined PNGs into
%      .../foF2_correlation/ and Variant C 2D density PNGs into .../foF2_2D/.
% =========================================================================
clear; clc; close all;

outBaseDir = 'N:/cadi_proc/';
sStation   = 'RB';
targetYear = 2010;

% Experiment tags:
%   polanTag : Physics/POLAN version ('p1' = Stage 1 *_ion.mat, 'p2' = future POLAN tuning)
%   qcTag    : QC threshold preset   ('qc1' = Stage 1 v1.0, 'qc2' = QC v2.0, 'qc3' = custom)
polanTag = 'p1';
qcTag    = 'qc2';
runTag   = sprintf('%s_%s', polanTag, qcTag);

% Stage execution flags (set either to false to run only the other stage)
runAnnualStats = true;
runCorrelation = true;

% -------------------------------------------------------------------------
% 1. Annual Statistics Options (cadi_analyze_annual_stats.m)
% -------------------------------------------------------------------------
opts = struct();
opts.polanTag         = polanTag;
opts.qcTag            = qcTag;
opts.forceRebuildBase = false; % Set true ONLY to rescan *_ion.mat and rebuild base_<polanTag>
opts.tecScaleFactor   = 1.0;   % TEC scaling factor (physically recalculated, multiplier is 1.0)

% Optional per-threshold overrides on top of the qcTag preset (leave empty to use preset defaults)
% opts.qc = struct();
% opts.qc.minPtsV             = 4;
% opts.qc.minFreqBins         = 3;
% opts.qc.maxFoF2DiffMHz      = 0.5;
% opts.qc.minPtsR             = [];
% opts.qc.enableFreqBinCheck  = true;
% opts.qc.enableFoF2DiffCheck = true;

% Define all 9 neural network model variants processed in the MAT files
opts.models(1).netID = '';                       opts.models(1).label = '6ch-combined';
opts.models(2).netID = '_3ch_noisy_only';        opts.models(2).label = '3ch-noisy-only';
opts.models(3).netID = '_3ch_mixed_raw';         opts.models(3).label = '3ch-mixed-raw';
opts.models(4).netID = '_3ch_mixed';             opts.models(4).label = '3ch-mixed';
opts.models(5).netID = '_3ch_filtered';          opts.models(5).label = '3ch-filtered';
opts.models(6).netID = '_1ch_noisy_only';        opts.models(6).label = '1ch-noisy-only';
opts.models(7).netID = '_1ch_mixed_raw';         opts.models(7).label = '1ch-mixed-raw';
opts.models(8).netID = '_1ch_mixed';             opts.models(8).label = '1ch-mixed';
opts.models(9).netID = '_3ch_noisy_only_center'; opts.models(9).label = '3ch-noisy-only-center';

% -------------------------------------------------------------------------
% 2. Correlation Diagnostics Options (cadi_analyze_annual_stats_correlation.m)
% -------------------------------------------------------------------------
corrOpts = struct();
corrOpts.models              = opts.models; % Share exact same model list
corrOpts.polanTag            = polanTag;    % Share exact same POLAN/physics tag
corrOpts.qcTag               = qcTag;       % Share exact same QC tag
corrOpts.freq_scale_mode     = 'log';       % 'log' or 'linear' (applied to all frequency axes)
corrOpts.plot_varC           = true;        % true to also export standalone Variant C 2D density PNGs
corrOpts.allowedCats         = 1;           % Category 1: Good F2 Only

% Uniform axis ranges across all models
corrOpts.freqLim             = [1.5, 17.0];                % Common frequency range (MHz)
corrOpts.insetLim            = [2.0, 3.0];                 % Zoomed inset window (MHz)
corrOpts.insetBoxNorm        = [0.59, 0.08, 0.37, 0.37];   % Lower-right inset box (clear of 1:1 line)
corrOpts.histCadiFreqsPerBin = 1;                          % Exact CADI frequencies per Variant B bin
corrOpts.histYLim            = [0.6, 2e4];                 % Uniform log Y-range for Variant B (always log)
corrOpts.residYLim           = [-0.02, 0.12];              % Residual Y-range for Variant C (MHz)
corrOpts.densityBinX         = 0.20;                       % 2D density X bin width for Variant C (MHz)
corrOpts.densityBinY         = 0.002;                      % 2D density Y bin width for Variant C (MHz)
corrOpts.densityCLim         = [0.0, 4.0];                 % Shared log10(Count) scale: 1 to 10^4

% Styling (PNG only, no FIG)
corrOpts.markerColor         = [0.85, 0.08, 0.08];         % Solid red for all models
corrOpts.markerSize          = 14;
corrOpts.insetMarkerSize     = 11;
corrOpts.markerAlpha         = 1.0;                        % Opaque (no transparency)
corrOpts.idealLineColor      = [0.65, 0.65, 0.65];         % Thin gray 1:1 reference line (under points)
corrOpts.idealLineWidth      = 0.8;
corrOpts.idealLineStyle      = '-';
corrOpts.figPosCombined      = [80, 40, 820, 1180];        % Tall layout: square top scatter + aligned bottom hist
corrOpts.figPosWide          = [100, 100, 980, 650];       % Wide layout for Variant C
corrOpts.pngDPI              = 200;
corrOpts.savePNG             = true;
corrOpts.saveFIG             = false;
corrOpts.visible             = 'off';

% -------------------------------------------------------------------------
% 3. Automated Diary Logging (inside <Station>/<Year>_stat_<runTag>/)
% -------------------------------------------------------------------------
statDir = fullfile(outBaseDir, sStation, sprintf('%04d_stat_%s', targetYear, runTag));
if ~exist(statDir, 'dir'), mkdir(statDir); end

diaryFile = fullfile(statDir, sprintf('CADI_Stats_%s_%04d_MultiModel_%s.log', sStation, targetYear, runTag));
if isfile(diaryFile) && opts.forceRebuildBase && runAnnualStats
    delete(diaryFile);
end
diary(diaryFile);
diary on;
fprintf('\n[%s] START run_cadi_analyze_annual_stats | %s %d | runTag=%s | forceRebuildBase=%d\n', ...
    char(datetime('now', 'Format', 'yyyy-MM-dd HH:mm:ss')), sStation, targetYear, runTag, opts.forceRebuildBase);

if runAnnualStats
    summaryDataArray = cadi_analyze_annual_stats(outBaseDir, sStation, targetYear, opts);
end

if runCorrelation
    corrStats = cadi_analyze_annual_stats_correlation(outBaseDir, sStation, targetYear, corrOpts);
end

diary off;
fprintf('Analysis complete for %s %d (runTag=%s, runAnnualStats=%d, runCorrelation=%d | freq_scale_mode=''%s'', plot_varC=%d).\n', ...
        sStation, targetYear, runTag, runAnnualStats, runCorrelation, corrOpts.freq_scale_mode, corrOpts.plot_varC);
fprintf('Stat folder: %s | Log: %s\n', statDir, diaryFile);
