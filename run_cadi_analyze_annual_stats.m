% =========================================================================
% RUN_CADI_ANALYZE_ANNUAL_STATS
% Unified execution wrapper script for the CADI annual statistical analysis
% and per-model foF2 (U-Net vs. POLAN) correlation diagnostic pipeline:
%   1. cadi_analyze_annual_stats.m             : Compiles/loads annual
%      CADI_Summary_<Station>_<Year>_<Label>.mat caches, computes C1-C6 QC
%      statistics, and exports multi-model diurnal & pairwise comparison PNGs.
%   2. cadi_analyze_annual_stats_correlation.m : Exports per-model combined
%      2-subplot PNGs (1:1 scatter + 2-3 MHz inset + Variant B CADI-aligned
%      U-Net log-count histogram) and optional Variant C 2D log10-density PNGs.
% =========================================================================
clear; clc; close all;

outBaseDir = 'N:/cadi_proc/';
sStation   = 'RB';
targetYear = 2008;

% Stage execution flags (set either to false to run only the other stage)
runAnnualStats = true;
runCorrelation = true;

% -------------------------------------------------------------------------
% 1. Annual Statistics Options (cadi_analyze_annual_stats.m)
% -------------------------------------------------------------------------
opts = struct();
opts.forceRebuild   = false; % Set true to rescan all *_ion.mat files and rebuild caches
opts.cacheSuffix    = '';    % Optional suffix (e.g. '_qc2') to save QC v2 caches without overwriting Stage 1 caches
opts.tecScaleFactor = 1.0;   % TEC scaling factor (physically recalculated, multiplier is 1.0)

% Configurable C1-C6 QC thresholds (QC v2.0 defaults)
opts.qc = struct();
opts.qc.minPtsV             = 4;     % Route 1-3 pt ScaleV profiles directly to C3
opts.qc.minFreqBins         = 3;     % Require >2 unique frequency bins (1-2 bins -> C3)
opts.qc.maxFoF2DiffMHz      = 0.5;   % Route |foF2_unet - foF2| > 0.5 MHz to C3
opts.qc.minPtsR             = [];    % Optional minimum ScaleR points ([] = disabled)
opts.qc.enableFreqBinCheck  = true;
opts.qc.enableFoF2DiffCheck = true;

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
corrOpts.outDir              = fullfile(outBaseDir, sprintf('Correlation_%s_%d', sStation, targetYear));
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
% 3. Automated Diary Logging & Execution
% -------------------------------------------------------------------------
diaryFile = fullfile(outBaseDir, sprintf('CADI_Stats_%s_%d_MultiModel.log', sStation, targetYear));
if isfile(diaryFile) && opts.forceRebuild && runAnnualStats
    delete(diaryFile);
end
diary(diaryFile);
diary on;

if runAnnualStats
    summaryDataArray = cadi_analyze_annual_stats(outBaseDir, sStation, targetYear, opts);
end

if runCorrelation
    corrStats = cadi_analyze_annual_stats_correlation(outBaseDir, sStation, targetYear, corrOpts);
end

diary off;
fprintf('Analysis complete for %s %d (runAnnualStats=%d, runCorrelation=%d | freq_scale_mode=''%s'', plot_varC=%d).\n', ...
        sStation, targetYear, runAnnualStats, runCorrelation, corrOpts.freq_scale_mode, corrOpts.plot_varC);
fprintf('Annual stats output: %s | Correlation output: %s\n', outBaseDir, corrOpts.outDir);
