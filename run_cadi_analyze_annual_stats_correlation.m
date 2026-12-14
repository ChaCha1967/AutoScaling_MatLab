% =========================================================================
% RUN_CADI_ANALYZE_ANNUAL_STATS_CORRELATION
% Execution wrapper script for standalone per-model foF2 (U-Net vs POLAN)
% correlation plots (PNG + FIG) using cached CADI_Summary_*.mat files.
% =========================================================================
clear; clc; close all;

outBaseDir = 'N:/cadi_proc/';
sStation   = 'RB';
targetYear = 2009;

opts = struct();
opts.outDir         = fullfile(outBaseDir, sprintf('Correlation_%s_%d', sStation, targetYear));
opts.allowedCats    = 1;                  % Category 1: Good F2 Only
opts.markerColor    = [0.85, 0.08, 0.08]; % Solid red for all models
opts.markerSize     = 14;                 % Scatter marker size
opts.markerAlpha    = 1.0;                % Opaque (no transparency)
opts.idealLineColor = [0.65, 0.65, 0.65]; % Thin gray 1:1 reference line (under points)
opts.idealLineWidth = 0.8;
opts.idealLineStyle = '-';
opts.figPosition    = [100, 100, 820, 760];
opts.pngDPI         = 200;
opts.savePNG        = true;
opts.saveFIG        = true;
opts.visible        = 'off';

% Define all neural network models to plot
opts.models(1).netID = '';                opts.models(1).label = '6ch-combined';
opts.models(2).netID = '_3ch_noisy_only'; opts.models(2).label = '3ch-noisy-only';
opts.models(3).netID = '_3ch_mixed_raw';  opts.models(3).label = '3ch-mixed-raw';
opts.models(4).netID = '_3ch_mixed';      opts.models(4).label = '3ch-mixed';
opts.models(5).netID = '_3ch_filtered';   opts.models(5).label = '3ch-filtered';
opts.models(6).netID = '_1ch_noisy_only'; opts.models(6).label = '1ch-noisy-only';
opts.models(7).netID = '_1ch_mixed_raw';  opts.models(7).label = '1ch-mixed-raw';
opts.models(8).netID = '_1ch_mixed';      opts.models(8).label = '1ch-mixed';

% Generate standalone PNG and FIG correlation plots
corrStats = cadi_analyze_annual_stats_correlation(outBaseDir, sStation, targetYear, opts);

fprintf('Done. Generated standalone PNG and FIG correlation plots in: %s\n', opts.outDir);
