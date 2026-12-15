% =========================================================================
% RUN_CADI_ANALYZE_ANNUAL_STATS_CORRELATION
% Execution wrapper script for per-model foF2 (U-Net vs POLAN) correlation
% diagnostics (PNG only, no FIG):
%   - Primary (8 PNGs) : Combined 2-subplot figure per model:
%                        Top    = 1:1 scatter (U-Net vs POLAN) + 2-3 MHz inset
%                        Bottom = Variant B log-count histogram (foF2 U-Net only,
%                                 CADI-aligned frequency bins)
%   - Optional (8 PNGs): Standalone Variant C 2D log10-density maps
%                        (disabled by default via opts.plot_varC = false)
%
% Unified frequency scale control:
%   opts.freq_scale_mode = 'log' or 'linear' controls ALL frequency axes
%   across both subplots and optional Variant C within a run.
% =========================================================================
clear; clc; close all;

outBaseDir = 'N:/cadi_proc/';
sStation   = 'RB';
targetYear = 2009;

opts = struct();
opts.outDir              = fullfile(outBaseDir, sprintf('Correlation_%s_%d', sStation, targetYear));
opts.freq_scale_mode     = 'log';                      % 'log' or 'linear' (applied to all frequency axes)
opts.plot_varC           = true;                      % true to also export 8 standalone Variant C PNGs
opts.allowedCats         = 1;                          % Category 1: Good F2 Only

% Uniform axis ranges across all 8 models
opts.freqLim             = [1.5, 17.0];                % Common frequency range (MHz)
opts.insetLim            = [2.0, 3.0];                 % Zoomed inset window (MHz)
opts.insetBoxNorm        = [0.59, 0.08, 0.37, 0.37];   % Lower-right inset box (clear of 1:1 line)
opts.histCadiFreqsPerBin = 1;                          % Exact CADI frequencies per Variant B bin
opts.histYLim            = [0.6, 2e4];                 % Uniform log Y-range for Variant B (always log)
opts.residYLim           = [-0.02, 0.12];              % Residual Y-range for optional Variant C (MHz)
opts.densityBinX         = 0.20;                       % 2D density X bin width for Variant C (MHz)
opts.densityBinY         = 0.002;                      % 2D density Y bin width for Variant C (MHz)
opts.densityCLim         = [0.0, 4.0];                 % Shared log10(Count) scale: 1 to 10^4

% Styling (PNG only, no FIG)
opts.markerColor         = [0.85, 0.08, 0.08];         % Solid red for all models
opts.markerSize          = 14;
opts.insetMarkerSize     = 11;
opts.markerAlpha         = 1.0;                        % Opaque (no transparency)
opts.idealLineColor      = [0.65, 0.65, 0.65];         % Thin gray 1:1 reference line (under points)
opts.idealLineWidth      = 0.8;
opts.idealLineStyle      = '-';
opts.figPosCombined      = [80, 40, 820, 1180];        % Tall layout: square top scatter + aligned bottom hist
opts.figPosWide          = [100, 100, 980, 650];       % Wide layout for optional Variant C
opts.pngDPI              = 200;
opts.savePNG             = true;
opts.saveFIG             = false;
opts.visible             = 'off';

% Define all 8 neural network models to plot
opts.models(1).netID = '';                opts.models(1).label = '6ch-combined';
opts.models(2).netID = '_3ch_noisy_only'; opts.models(2).label = '3ch-noisy-only';
opts.models(3).netID = '_3ch_mixed_raw';  opts.models(3).label = '3ch-mixed-raw';
opts.models(4).netID = '_3ch_mixed';      opts.models(4).label = '3ch-mixed';
opts.models(5).netID = '_3ch_filtered';   opts.models(5).label = '3ch-filtered';
opts.models(6).netID = '_1ch_noisy_only'; opts.models(6).label = '1ch-noisy-only';
opts.models(7).netID = '_1ch_mixed_raw';  opts.models(7).label = '1ch-mixed-raw';
opts.models(8).netID = '_1ch_mixed';      opts.models(8).label = '1ch-mixed';

% Generate combined per-model PNG figures (and optional Variant C if plot_varC = true)
corrStats = cadi_analyze_annual_stats_correlation(outBaseDir, sStation, targetYear, opts);

fprintf('Done (freq_scale_mode = ''%s'', plot_varC = %d). Output root: %s\n', ...
        opts.freq_scale_mode, opts.plot_varC, opts.outDir);
