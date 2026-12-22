function corrStats = cadi_analyze_annual_stats_correlation(outBaseDir, sStation, targetYear, opts)
% CADI_ANALYZE_ANNUAL_STATS_CORRELATION Generates standalone per-model
% combined 2-subplot diagnostic figures (and optional Variant C 2D density
% figures) comparing foF2 (U-Net) against foF2 (POLAN) using read-only flat
% Base Summaries (<Station>/base_<polanTag>/) paired with lightweight QC
% Sidecars (<Station>/<Year>_stat_<polanTag>_<qcTag>/).
%
% Primary output (1 PNG per model, in <statDir>/foF2_correlation/):
%   - Top subplot    : Standard 1:1 scatter of foF2 (POLAN) vs foF2 (U-Net)
%                      with thin gray 1:1 Ideal line underneath, solid opaque
%                      red points on top, no Fit line, and a non-overlapping
%                      lower-right zoomed inset (default 2.0-3.0 MHz).
%   - Bottom subplot : Variant B 1D log-count histogram of foF2 (U-Net) ONLY
%                      (red bars, no POLAN outline) using exact CADI-aligned
%                      frequency bins (integer CADI frequencies per bin,
%                      default 1 freq/bin) with 8/12 MHz markers and tail
%                      count summary. Count Y-axis is always logarithmic.
%
% Optional output (when opts.plot_varC = true, in <statDir>/foF2_2D/):
%   - Variant C      : Standalone 2D log10-density heatmap of
%                      Delta_foF2 = foF2 (POLAN) - foF2 (U-Net) vs foF2 (U-Net)
%                      on a shared color scale (1 to 10^4 sessions/bin).
%
% Unified frequency scale control:
%   opts.freq_scale_mode ('log' or 'linear') applies consistently to ALL
%   frequency axes within a run: both axes of the top 1:1 scatter (and its
%   inset), the X-axis of the bottom Variant B histogram, and the X-axis of
%   the optional Variant C 2D density map.
%
% Inputs:
%   outBaseDir : Root CADI processing directory (e.g. 'N:/cadi_proc/')
%   sStation   : 2-character CADI station code (e.g. 'RB')
%   targetYear : 4-digit numeric year (e.g. 2009)
%   opts       : Optional configuration struct:
%                .models              - struct array with .netID and .label
%                .polanTag            - POLAN/physics tag (default: 'p1')
%                .qcTag               - QC threshold tag  (default: 'qc2')
%                .outDir              - optional stat root override
%                                       (default: <outBaseDir>/<Station>/<Year>_stat_<polanTag>_<qcTag>)
%                .freq_scale_mode     - 'log' (default) or 'linear' for all frequency axes
%                .plot_varC           - logical flag to also export standalone Variant C
%                                       2D density PNGs (default: true)
%                .allowedCats         - quality categories to include (default: 1 = Good F2)
%                .freqLim             - uniform frequency range [fMin fMax] MHz (default: [1.5, 17.0])
%                .insetLim            - zoomed inset range [inLo inHi] MHz (default: [2.0, 3.0])
%                .insetBoxNorm        - inset position [fx0 fy0 fw fh] inside top axes
%                                       (default: [0.59, 0.08, 0.37, 0.37], lower-right clear of 1:1)
%                .histCadiFreqsPerBin - exact integer CADI frequencies per Variant B bin (default: 1)
%                .histYLim            - Variant B log Y-limits [yLo yHi] (default: [0.6, 2e4])
%                .residYLim           - Y-limits for Variant C [yLo yHi] MHz (default: [-0.02, 0.12])
%                .densityBinX         - Variant C X bin width MHz (default: 0.20)
%                .densityBinY         - Variant C Y bin width MHz (default: 0.002)
%                .densityCLim         - Variant C log10(Count) color limits (default: [0.0, 4.0])
%                .markerColor         - [R G B] dot color (default: [0.85, 0.08, 0.08] red)
%                .markerSize          - main scatter marker size (default: 14)
%                .insetMarkerSize     - inset scatter marker size (default: 11)
%                .markerAlpha         - MarkerFaceAlpha (default: 1.0, opaque)
%                .idealLineColor      - [R G B] 1:1 line color (default: [0.65, 0.65, 0.65])
%                .idealLineWidth      - 1:1 line width in pt (default: 0.8)
%                .idealLineStyle      - 1:1 line style (default: '-')
%                .figPosCombined      - [l b w h] px for combined 2-subplot figure
%                                       (default: [80 40 820 1180])
%                .figPosWide          - [l b w h] px for optional Variant C
%                                       (default: [100 100 980 650])
%                .pngDPI              - exportgraphics DPI (default: 200)
%                .savePNG             - logical flag (default: true)
%                .saveFIG             - logical flag (default: false)
%                .visible             - 'off' (default) or 'on'
%
% Output:
%   corrStats  : Struct array with per-model metrics and exported PNG paths.

    if nargin < 4 || isempty(opts), opts = struct(); end
    if ~isfield(opts, 'models') || isempty(opts.models)
        opts.models(1).netID = '';
        opts.models(1).label = 'base-model';
    end

    sYear    = sprintf('%04d', targetYear);
    polanTag = normalize_tag_local(get_opt_local(opts, 'polanTag', 'p1'), 'p1');
    qcTag    = normalize_tag_local(get_opt_local(opts, 'qcTag',    'qc2'), 'qc2');
    runTag   = sprintf('%s_%s', polanTag, qcTag);

    if ~isfield(opts, 'outDir') || isempty(opts.outDir)
        opts.outDir = fullfile(outBaseDir, sStation, sprintf('%s_stat_%s', sYear, runTag));
    end
    if ~isfield(opts, 'freq_scale_mode')     || isempty(opts.freq_scale_mode),     opts.freq_scale_mode     = 'log';                     end
    if ~isfield(opts, 'plot_varC')           || isempty(opts.plot_varC),           opts.plot_varC           = true;                      end
    if ~isfield(opts, 'allowedCats')         || isempty(opts.allowedCats),         opts.allowedCats         = 1;                         end
    if ~isfield(opts, 'freqLim')             || isempty(opts.freqLim),             opts.freqLim             = [1.5, 17.0];               end
    if ~isfield(opts, 'insetLim')            || isempty(opts.insetLim),            opts.insetLim            = [2.0, 3.0];                end
    if ~isfield(opts, 'insetBoxNorm')        || isempty(opts.insetBoxNorm),        opts.insetBoxNorm        = [0.59, 0.08, 0.37, 0.37];  end
    if ~isfield(opts, 'histCadiFreqsPerBin') || isempty(opts.histCadiFreqsPerBin), opts.histCadiFreqsPerBin = 1;                         end
    if ~isfield(opts, 'histYLim')            || isempty(opts.histYLim),            opts.histYLim            = [0.6, 2e4];                end
    if ~isfield(opts, 'residYLim')           || isempty(opts.residYLim),           opts.residYLim           = [-0.02, 0.12];             end
    if ~isfield(opts, 'densityBinX')         || isempty(opts.densityBinX),         opts.densityBinX         = 0.20;                      end
    if ~isfield(opts, 'densityBinY')         || isempty(opts.densityBinY),         opts.densityBinY         = 0.002;                     end
    if ~isfield(opts, 'densityCLim')         || isempty(opts.densityCLim),         opts.densityCLim         = [0.0, 4.0];                end
    if ~isfield(opts, 'markerColor')         || isempty(opts.markerColor),         opts.markerColor         = [0.85, 0.08, 0.08];        end
    if ~isfield(opts, 'markerSize')          || isempty(opts.markerSize),          opts.markerSize          = 14;                        end
    if ~isfield(opts, 'insetMarkerSize')     || isempty(opts.insetMarkerSize),     opts.insetMarkerSize     = 11;                        end
    if ~isfield(opts, 'markerAlpha')         || isempty(opts.markerAlpha),         opts.markerAlpha         = 1.0;                       end
    if ~isfield(opts, 'idealLineColor')      || isempty(opts.idealLineColor),      opts.idealLineColor      = [0.65, 0.65, 0.65];        end
    if ~isfield(opts, 'idealLineWidth')      || isempty(opts.idealLineWidth),      opts.idealLineWidth      = 0.8;                       end
    if ~isfield(opts, 'idealLineStyle')      || isempty(opts.idealLineStyle),      opts.idealLineStyle      = '-';                       end
    if ~isfield(opts, 'figPosCombined')      || isempty(opts.figPosCombined),      opts.figPosCombined      = [80, 40, 820, 1180];       end
    if ~isfield(opts, 'figPosWide')          || isempty(opts.figPosWide),          opts.figPosWide          = [100, 100, 980, 650];      end
    if ~isfield(opts, 'pngDPI')              || isempty(opts.pngDPI),              opts.pngDPI              = 200;                       end
    if ~isfield(opts, 'savePNG')             || isempty(opts.savePNG),             opts.savePNG             = true;                      end
    if ~isfield(opts, 'saveFIG')             || isempty(opts.saveFIG),             opts.saveFIG             = false;                     end
    if ~isfield(opts, 'visible')             || isempty(opts.visible),             opts.visible             = 'off';                     end
    if ~isfield(opts, 'skipPlot')            || isempty(opts.skipPlot),            opts.skipPlot            = false;                     end

    opts.freq_scale_mode = lower(strtrim(char(opts.freq_scale_mode)));
    if ~ismember(opts.freq_scale_mode, {'linear', 'log'})
        error('cadi_analyze_annual_stats_correlation:InvalidScaleMode', ...
              'opts.freq_scale_mode must be ''linear'' or ''log'' (got ''%s'').', opts.freq_scale_mode);
    end
    opts.plot_varC           = logical(opts.plot_varC);
    opts.histCadiFreqsPerBin = max(1, round(opts.histCadiFreqsPerBin));

    dirCombined = fullfile(opts.outDir, 'foF2_correlation');
    dirVarC     = fullfile(opts.outDir, 'foF2_2D');

    if ~opts.skipPlot
        if ~exist(opts.outDir, 'dir'), mkdir(opts.outDir); end
        if ~exist(dirCombined, 'dir'), mkdir(dirCombined); end
        if opts.plot_varC && ~exist(dirVarC, 'dir'), mkdir(dirVarC); end
    end

    numModels = numel(opts.models);
    corrStats = repmat(struct( ...
        'label', '', 'polanTag', polanTag, 'qcTag', qcTag, 'runTag', runTag, ...
        'qcVersion', '', 'baseFile', '', 'qcFile', '', ...
        'freqScaleMode', opts.freq_scale_mode, ...
        'N', 0, 'R', NaN, 'RMSE', NaN, 'MAE', NaN, 'Bias', NaN, ...
        'MedianDF', NaN, 'p95DF', NaN, 'p99DF', NaN, ...
        'nGt8', 0, 'nGt10', 0, 'nGt12', 0, 'maxFoF2Unet', NaN, ...
        'nClippedLow', 0, 'nClippedHigh', 0, ...
        'pngCombined', '', 'pngVariantC', ''), ...
        numModels, 1);

    % ---------------------------------------------------------------------
    % PASS 1: Load Base Summary + QC Sidecar (partial load: foF2, foF2_unet)
    % ---------------------------------------------------------------------
    modelCache   = cell(numModels, 1);
    allUnetFreqs = [];
    loadedQcVers = {};

    loadOpts = struct('polanTag', polanTag, 'qcTag', qcTag, ...
                      'baseFields', {{'foF2', 'foF2_unet'}}, 'requireQC', true);

    for m = 1:numModels
        lbl       = opts.models(m).label;
        safeLabel = strrep(strrep(lbl, '-', '_'), ' ', '_');
        corrStats(m).label = lbl;

        try
            [sD, meta] = cadi_load_summary_with_qc(outBaseDir, sStation, targetYear, lbl, loadOpts);
        catch ME
            warning('cadi_analyze_annual_stats_correlation:LoadFailed', ...
                    'Skipping model "%s" (%s): %s', lbl, runTag, ME.message);
            continue;
        end

        corrStats(m).baseFile  = meta.baseFile;
        corrStats(m).qcFile    = meta.qcFile;
        corrStats(m).qcVersion = meta.qcVersion;
        loadedQcVers{end+1}    = meta.qcVersion; %#ok<AGROW>

        validMask = ismember(sD.qualityCategory, opts.allowedCats) & ...
                    isfinite(sD.foF2) & isfinite(sD.foF2_unet);
        x_unet = double(sD.foF2_unet(validMask));
        y_pol  = double(sD.foF2(validMask));

        modelCache{m} = struct('lbl', lbl, 'safeLabel', safeLabel, ...
                               'qcVersion', meta.qcVersion, 'runTag', runTag, ...
                               'x_unet', x_unet, 'y_pol', y_pol);
        if ~isempty(x_unet)
            allUnetFreqs = [allUnetFreqs; x_unet]; %#ok<AGROW>
        end
    end

    uniqueQcVers = unique(loadedQcVers);
    if isempty(uniqueQcVers)
        qcSummaryStr = 'none loaded';
    else
        qcSummaryStr = strjoin(uniqueQcVers, ', ');
    end
    if numel(uniqueQcVers) > 1
        warning('cadi_analyze_annual_stats_correlation:MixedQcVersions', ...
                'Loaded QC sidecars contain mixed QC versions (%s) for runTag="%s"!', ...
                qcSummaryStr, runTag);
    end

    [cadiBinEdges, ~] = build_cadi_aligned_bin_edges( ...
        allUnetFreqs, opts.freqLim, opts.histCadiFreqsPerBin);

    fprintf('========================================================================================================\n');
    fprintf('  CADI %s %s - CORRELATION DIAGNOSTICS: foF2 (U-Net) vs foF2 (POLAN)\n', sStation, sYear);
    fprintf('  Run Tag          : %s (polanTag=%s, qcTag=%s) | Loaded QC Version(s): %s\n', ...
            runTag, polanTag, qcTag, qcSummaryStr);
    fprintf('  Output Root      : %s\n', opts.outDir);
    fprintf('  Freq Scale Mode  : %s (unified across Scatter+Inset, Variant B, and optional Variant C)\n', opts.freq_scale_mode);
    fprintf('  Plots Scheduled  : Combined (Scatter+Inset + Variant B U-Net Log-Hist) | plot_varC = %d\n', opts.plot_varC);
    fprintf('  Uniform Freq Lim : [%.1f, %.1f] MHz | Inset: [%.1f, %.1f] MHz | CADI Bins: %d (%d freq/bin)\n', ...
            opts.freqLim(1), opts.freqLim(2), opts.insetLim(1), opts.insetLim(2), ...
            numel(cadiBinEdges) - 1, opts.histCadiFreqsPerBin);
    fprintf('  Models Scheduled : %d | PNG=%d (%d dpi) | FIG=%d\n', ...
            numModels, opts.savePNG, opts.pngDPI, opts.saveFIG);
    fprintf('========================================================================================================\n');

    % ---------------------------------------------------------------------
    % PASS 2: Compute metrics and render figures
    % ---------------------------------------------------------------------
    for m = 1:numModels
        mc = modelCache{m};
        if isempty(mc)
            continue;
        end

        lbl       = mc.lbl;
        safeLabel = mc.safeLabel;
        x_unet    = mc.x_unet;
        y_pol     = mc.y_pol;
        nPts      = numel(x_unet);

        if nPts < 2
            fprintf('  [%2d/%2d] %-22s | Skipped (N = %d < 2 valid points)\n', m, numModels, lbl, nPts);
            continue;
        end

        err_val  = y_pol - x_unet;
        r_val    = corr(x_unet, y_pol);
        rmse_val = sqrt(mean(err_val .^ 2));
        mae_val  = mean(abs(err_val));
        bias_val = mean(err_val);
        qDF      = prctile(err_val, [50, 95, 99]);

        metrics = struct();
        metrics.lbl          = lbl;
        metrics.safeLabel    = safeLabel;
        metrics.qcVersion    = mc.qcVersion;
        metrics.runTag       = mc.runTag;
        metrics.sStation     = sStation;
        metrics.sYear        = sYear;
        metrics.N            = nPts;
        metrics.R            = r_val;
        metrics.RMSE         = rmse_val;
        metrics.MAE          = mae_val;
        metrics.Bias         = bias_val;
        metrics.p50          = qDF(1);
        metrics.p95          = qDF(2);
        metrics.p99          = qDF(3);
        metrics.nGt8         = nnz(x_unet > 8.0);
        metrics.nGt10        = nnz(x_unet > 10.0);
        metrics.nGt12        = nnz(x_unet > 12.0);
        metrics.maxFoF2Unet  = max(x_unet);
        metrics.nClippedLow  = nnz(err_val < opts.residYLim(1));
        metrics.nClippedHigh = nnz(err_val > opts.residYLim(2));

        if ~opts.skipPlot
            baseComb = fullfile(dirCombined, ...
                sprintf('CADI_%s_%s_CorrHist_%s_%s_%s', sStation, sYear, opts.freq_scale_mode, safeLabel, runTag));
            corrStats(m).pngCombined = plot_combined_scatter_and_hist( ...
                x_unet, y_pol, cadiBinEdges, metrics, opts, baseComb);

            if opts.plot_varC
                baseVarC = fullfile(dirVarC, ...
                    sprintf('CADI_%s_%s_VarC_Density2D_%s_%s_%s', sStation, sYear, opts.freq_scale_mode, safeLabel, runTag));
                corrStats(m).pngVariantC = plot_variantC_density2d( ...
                    x_unet, err_val, metrics, opts, baseVarC);
            end
        end

        corrStats(m).N            = nPts;
        corrStats(m).R            = r_val;
        corrStats(m).RMSE         = rmse_val;
        corrStats(m).MAE          = mae_val;
        corrStats(m).Bias         = bias_val;
        corrStats(m).MedianDF     = qDF(1);
        corrStats(m).p95DF        = qDF(2);
        corrStats(m).p99DF        = qDF(3);
        corrStats(m).nGt8         = metrics.nGt8;
        corrStats(m).nGt10        = metrics.nGt10;
        corrStats(m).nGt12        = metrics.nGt12;
        corrStats(m).maxFoF2Unet  = metrics.maxFoF2Unet;
        corrStats(m).nClippedLow  = metrics.nClippedLow;
        corrStats(m).nClippedHigh = metrics.nClippedHigh;

        fprintf('  [%2d/%2d] %-22s [%s] | N=%6d | R=%.4f | RMSE=%.3f | Bias=%+.4f | p99=%+.4f | >8MHz=%3d | >12MHz=%3d\n', ...
                m, numModels, lbl, mc.qcVersion, nPts, r_val, rmse_val, bias_val, qDF(3), metrics.nGt8, metrics.nGt12);
    end

    fprintf('========================================================================================================\n');
    fprintf('  Export complete (mode=%s). Output folders under: %s\n', opts.freq_scale_mode, opts.outDir);
    if ~opts.skipPlot
        fprintf('    - Combined (Scatter+Inset + Var B): %s\n', dirCombined);
        if opts.plot_varC
            fprintf('    - Variant C (2D Log-Density)      : %s\n', dirVarC);
        end
    end
    fprintf('========================================================================================================\n');
end

% =========================================================================
% LOCAL HELPER: BUILD CADI-ALIGNED LOGARITHMIC BIN EDGES FOR VARIANT B
% =========================================================================
function [binEdges, fGridFull] = build_cadi_aligned_bin_edges(allFreqs, freqLim, freqsPerBin)
    if isempty(allFreqs)
        fGridFull = logspace(log10(freqLim(1)), log10(freqLim(2)), 96);
    else
        uF = unique(round(double(allFreqs(:)), 6));
        uF = sort(uF(isfinite(uF) & uF > 0));
        if numel(uF) >= 2
            ratios = uF(2:end) ./ uF(1:end-1);
            rMed = median(ratios(ratios > 1.005 & ratios < 1.08));
            if isempty(rMed) || ~isfinite(rMed)
                rMed = 1.027379;
            end
        else
            rMed = 1.027379;
        end

        % Fill any missing interior CADI grid steps (gap > 1.6x typical log step)
        fFilled = uF(1);
        for k = 2:numel(uF)
            stepRatio = uF(k) / uF(k - 1);
            if stepRatio > rMed^1.6
                nSteps = max(2, round(log(stepRatio) / log(rMed)));
                interpF = exp(linspace(log(uF(k - 1)), log(uF(k)), nSteps + 1));
                fFilled = [fFilled; interpF(2:end)']; %#ok<AGROW>
            else
                fFilled = [fFilled; uF(k)]; %#ok<AGROW>
            end
        end

        % Extend grid cleanly down to freqLim(1) and up to freqLim(2)
        while fFilled(1) / rMed >= freqLim(1)
            fFilled = [fFilled(1) / rMed; fFilled]; %#ok<AGROW>
        end
        while fFilled(end) * rMed <= freqLim(2)
            fFilled = [fFilled; fFilled(end) * rMed]; %#ok<AGROW>
        end
        fGridFull = fFilled(:)';
    end

    % Compute geometric midpoints between consecutive CADI frequencies
    nF = numel(fGridFull);
    rLow  = fGridFull(2) / fGridFull(1);
    rHigh = fGridFull(end) / fGridFull(end - 1);
    midEdges = zeros(1, nF + 1);
    midEdges(1)     = fGridFull(1) / sqrt(rLow);
    midEdges(2:nF)  = sqrt(fGridFull(1:end-1) .* fGridFull(2:end));
    midEdges(nF+1)  = fGridFull(end) * sqrt(rHigh);

    % Group exact integer number of CADI frequencies per bin
    if freqsPerBin <= 1
        binEdges = midEdges;
    else
        idx = 1 : freqsPerBin : (nF + 1);
        if idx(end) < (nF + 1)
            idx(end + 1) = nF + 1;
        end
        binEdges = midEdges(idx);
    end
end

% =========================================================================
% LOCAL HELPER: FREQUENCY AXIS TICKS FOR LINEAR OR LOG MODE
% =========================================================================
function [fTicks, fTickLabels] = get_freq_ticks(freqLim, scaleMode)
    fMin = freqLim(1);
    fMax = freqLim(2);
    if strcmpi(scaleMode, 'log')
        candTicks = [1.5, 2, 2.5, 3, 4, 5, 6, 8, 10, 12, 14, 17];
        fTicks = candTicks(candTicks >= fMin & candTicks <= fMax);
    else
        fTicks = ceil(fMin / 2) * 2 : 2 : floor(fMax / 2) * 2;
    end
    fTickLabels = arrayfun(@(v) sprintf('%g', v), fTicks, 'UniformOutput', false);
end

% =========================================================================
% PLOT 1 (PRIMARY): COMBINED 2-SUBPLOT FIGURE (TOP: SCATTER+INSET, BOTTOM: VAR B)
% =========================================================================
function pngPath = plot_combined_scatter_and_hist(x_unet, y_pol, binEdges, M, opts, basePath)
    fMin  = opts.freqLim(1);
    fMax  = opts.freqLim(2);
    inLo  = opts.insetLim(1);
    inHi  = opts.insetLim(2);
    isLog = strcmpi(opts.freq_scale_mode, 'log');

    figPos = opts.figPosCombined;
    figW   = figPos(3);
    figH   = figPos(4);

    % Exact aligned vertical layout: top axes is pixel-square, bottom axes shares exact X span
    axLeft  = 0.12;
    axWidth = 0.78;
    topH    = (axWidth * figW) / figH;
    topY    = 1.0 - 0.068 - topH;
    botY    = 0.060;
    botH    = topY - 0.072 - botY;

    axTopPos = [axLeft, topY, axWidth, topH];
    axBotPos = [axLeft, botY, axWidth, botH];

    hFig = figure('Name', sprintf('CADI %s %s Combined (%s) - %s', ...
                                  M.sStation, M.sYear, opts.freq_scale_mode, M.lbl), ...
                  'Visible', opts.visible, 'Position', figPos, 'Color', 'w');

    [fTicks, fTickLabels] = get_freq_ticks(opts.freqLim, opts.freq_scale_mode);

    % ---------------------------------------------------------------------
    % TOP SUBPLOT: 1:1 SCATTER + NON-OVERLAPPING LOWER-RIGHT ZOOMED INSET
    % ---------------------------------------------------------------------
    axTop = axes('Parent', hFig, 'Position', axTopPos);
    hold(axTop, 'on');

    % 1. Thin gray 1:1 Ideal reference line FIRST (underneath points)
    plot(axTop, [fMin, fMax], [fMin, fMax], ...
         'LineStyle', opts.idealLineStyle, ...
         'Color', opts.idealLineColor, ...
         'LineWidth', opts.idealLineWidth, ...
         'DisplayName', '1:1 Ideal');

    % 2. Solid opaque red data points ON TOP
    scatter(axTop, x_unet, y_pol, opts.markerSize, opts.markerColor, 'filled', ...
            'MarkerFaceAlpha', opts.markerAlpha, ...
            'MarkerEdgeColor', 'none', ...
            'DisplayName', sprintf('Data (N = %d)', M.N));

    % 3. Subtle blue zoom highlight box and dotted connector below the 1:1 diagonal
    insetColor = [0.10, 0.35, 0.75];
    plot(axTop, [inLo, inHi, inHi, inLo, inLo], [inLo, inLo, inHi, inHi, inLo], '-', ...
         'Color', insetColor, 'LineWidth', 1.1, 'HandleVisibility', 'off');

    fx0 = opts.insetBoxNorm(1);
    fy0 = opts.insetBoxNorm(2);
    fw  = opts.insetBoxNorm(3);
    fh  = opts.insetBoxNorm(4);

    if isLog
        xBoxLeft = fMin * (fMax / fMin)^fx0;
        yBoxBot  = fMin * (fMax / fMin)^fy0;
    else
        xBoxLeft = fMin + fx0 * (fMax - fMin);
        yBoxBot  = fMin + fy0 * (fMax - fMin);
    end
    plot(axTop, [inHi, xBoxLeft], [inLo, yBoxBot], ':', ...
         'Color', insetColor, 'LineWidth', 0.9, 'HandleVisibility', 'off');

    hold(axTop, 'off');
    if isLog
        set(axTop, 'XScale', 'log', 'YScale', 'log', 'XMinorTick', 'off', 'YMinorTick', 'off');
    end
    grid(axTop, 'on');
    box(axTop, 'on');
    xlim(axTop, [fMin, fMax]);
    ylim(axTop, [fMin, fMax]);
    if numel(fTicks) >= 2
        xticks(axTop, fTicks);
        yticks(axTop, fTicks);
        xticklabels(axTop, fTickLabels);
        yticklabels(axTop, fTickLabels);
    end
    set(axTop, 'FontSize', 11.5, 'LineWidth', 1.0, 'TickDir', 'out', 'Layer', 'top');

    xlabel(axTop, sprintf('foF2 (U-Net, MHz | %s scale)', opts.freq_scale_mode), ...
           'FontSize', 12, 'FontWeight', 'bold', 'Interpreter', 'none');
    ylabel(axTop, sprintf('foF2 (POLAN, MHz | %s scale)', opts.freq_scale_mode), ...
           'FontSize', 12, 'FontWeight', 'bold', 'Interpreter', 'none');
    title(axTop, { ...
        sprintf('CADI %s %s - %s (Good F2 Only | %s / QC %s | %s freq scale)', ...
                M.sStation, M.sYear, M.lbl, M.runTag, M.qcVersion, opts.freq_scale_mode), ...
        sprintf('N = %d | R = %.4f | RMSE = %.3f MHz | MAE = %.3f MHz | Bias = %+.3f MHz', ...
                M.N, M.R, M.RMSE, M.MAE, M.Bias)}, ...
        'FontSize', 12.5, 'FontWeight', 'bold', 'Interpreter', 'none');
    legend(axTop, 'Location', 'northwest', 'FontSize', 10.5, 'Interpreter', 'none');

    % 4. Lower-right zoomed inset (strictly below the 1:1 diagonal)
    inPos = [axTopPos(1) + fx0 * axTopPos(3), axTopPos(2) + fy0 * axTopPos(4), ...
             fw * axTopPos(3), fh * axTopPos(4)];
    axIn = axes('Parent', hFig, 'Position', inPos, 'Color', 'w');
    hold(axIn, 'on');

    plot(axIn, [inLo, inHi], [inLo, inHi], ...
         'LineStyle', opts.idealLineStyle, ...
         'Color', opts.idealLineColor, ...
         'LineWidth', opts.idealLineWidth);

    inMask = (x_unet >= inLo) & (x_unet <= inHi) & (y_pol >= inLo) & (y_pol <= inHi);
    scatter(axIn, x_unet(inMask), y_pol(inMask), opts.insetMarkerSize, opts.markerColor, 'filled', ...
            'MarkerFaceAlpha', opts.markerAlpha, 'MarkerEdgeColor', 'none');

    hold(axIn, 'off');
    if isLog
        set(axIn, 'XScale', 'log', 'YScale', 'log', 'XMinorTick', 'off', 'YMinorTick', 'off');
    end
    grid(axIn, 'on');
    box(axIn, 'on');
    xlim(axIn, [inLo, inHi]);
    ylim(axIn, [inLo, inHi]);
    inTicks = linspace(inLo, inHi, 6);
    inTickLabels = arrayfun(@(v) sprintf('%.1f', v), inTicks, 'UniformOutput', false);
    xticks(axIn, inTicks);
    yticks(axIn, inTicks);
    xticklabels(axIn, inTickLabels);
    yticklabels(axIn, inTickLabels);
    set(axIn, 'FontSize', 9, 'LineWidth', 1.0, 'TickDir', 'out', 'Layer', 'top', ...
        'XColor', insetColor, 'YColor', insetColor);
    title(axIn, sprintf('Zoom: %.1f-%.1f MHz (n=%d)', inLo, inHi, nnz(inMask)), ...
          'FontSize', 9.5, 'FontWeight', 'bold', 'Color', insetColor, 'Interpreter', 'none');

    % ---------------------------------------------------------------------
    % BOTTOM SUBPLOT: VARIANT B - U-NET ONLY LOG-COUNT HISTOGRAM (CADI BINS)
    % ---------------------------------------------------------------------
    axBot = axes('Parent', hFig, 'Position', axBotPos);
    hold(axBot, 'on');

    if isLog
        edgeLW = 0.45;
    else
        edgeLW = 0.25;
    end

    histogram(axBot, x_unet, binEdges, ...
              'FaceColor', [0.85, 0.15, 0.15], 'FaceAlpha', 0.82, ...
              'EdgeColor', [0.48, 0.06, 0.06], 'LineWidth', edgeLW, ...
              'DisplayName', sprintf('foF2 U-Net (N = %d)', M.N));

    plot(axBot, [8.0, 8.0],   opts.histYLim, '--', 'Color', [0.85, 0.45, 0.05], 'LineWidth', 1.2, ...
         'DisplayName', sprintf('8 MHz threshold (>8: %d)', M.nGt8));
    plot(axBot, [12.0, 12.0], opts.histYLim, '--', 'Color', [0.30, 0.10, 0.45], 'LineWidth', 1.2, ...
         'DisplayName', sprintf('12 MHz threshold (>12: %d)', M.nGt12));

    hold(axBot, 'off');
    if isLog
        set(axBot, 'XScale', 'log', 'XMinorTick', 'off');
    end
    set(axBot, 'YScale', 'log');
    grid(axBot, 'on');
    box(axBot, 'on');
    xlim(axBot, [fMin, fMax]);
    ylim(axBot, opts.histYLim);
    if numel(fTicks) >= 2
        xticks(axBot, fTicks);
        xticklabels(axBot, fTickLabels);
    end
    yticks(axBot, [1, 10, 100, 1000, 10000]);
    set(axBot, 'FontSize', 11.5, 'LineWidth', 1.0, 'TickDir', 'out', 'Layer', 'top');

    xlabel(axBot, sprintf('foF2 (U-Net, MHz | %s scale)', opts.freq_scale_mode), ...
           'FontSize', 12, 'FontWeight', 'bold', 'Interpreter', 'none');
    ylabel(axBot, 'Count / CADI Bin (log)', 'FontSize', 11.5, 'FontWeight', 'bold', 'Interpreter', 'none');
    title(axBot, sprintf('foF2 (U-Net) Distribution: %d CADI freq/bin (%d bins) | <=8 MHz: %.2f%% | >8: %d | >12: %d', ...
                         opts.histCadiFreqsPerBin, numel(binEdges) - 1, ...
                         100 * (M.N - M.nGt8) / M.N, M.nGt8, M.nGt12), ...
          'FontSize', 11, 'FontWeight', 'bold', 'Interpreter', 'none');
    legend(axBot, 'Location', 'northeast', 'FontSize', 9.2, 'Interpreter', 'none');

    % Tail breakdown box positioned cleanly below the northeast legend
    nCore = M.N - M.nGt8;
    statsLines = { ...
        sprintf('<=  8 MHz : %6d (%6.2f%%)', nCore,   100 * nCore   / M.N), ...
        sprintf('>   8 MHz : %6d (%6.2f%%)', M.nGt8,  100 * M.nGt8  / M.N), ...
        sprintf('>  10 MHz : %6d (%6.2f%%)', M.nGt10, 100 * M.nGt10 / M.N), ...
        sprintf('>  12 MHz : %6d (%6.2f%%)', M.nGt12, 100 * M.nGt12 / M.N), ...
        sprintf('Max U-Net : %6.2f MHz', M.maxFoF2Unet)};
    text(axBot, 0.985, 0.67, statsLines, ...
         'Units', 'normalized', ...
         'HorizontalAlignment', 'right', 'VerticalAlignment', 'top', ...
         'FontName', 'Consolas', 'FontSize', 8.5, ...
         'BackgroundColor', [0.98, 0.98, 0.98], ...
         'EdgeColor', [0.65, 0.65, 0.65], 'Margin', 4, ...
         'Interpreter', 'none');

    pngPath = save_and_close_figure(hFig, basePath, opts);
end

% =========================================================================
% PLOT 2 (OPTIONAL): VARIANT C - 2D LOG10-DENSITY MAP (Delta_foF2 vs foF2_U-Net)
% =========================================================================
function pngPath = plot_variantC_density2d(x_unet, err_val, M, opts, basePath)
    fMin  = opts.freqLim(1);
    fMax  = opts.freqLim(2);
    yLo   = opts.residYLim(1);
    yHi   = opts.residYLim(2);
    isLog = strcmpi(opts.freq_scale_mode, 'log');

    xEdges = fMin : opts.densityBinX : fMax;
    yEdges = yLo  : opts.densityBinY : yHi;

    H = histcounts2(x_unet, err_val, xEdges, yEdges);
    logH = log10(double(H'));
    logH(H' == 0) = NaN;

    % Pad by 1 row and 1 column for pcolor (supports both linear and log X axes cleanly)
    C_pad = nan(size(logH, 1) + 1, size(logH, 2) + 1);
    C_pad(1:end-1, 1:end-1) = logH;

    hFig = figure('Name', sprintf('CADI %s %s Variant C 2D Density (%s) - %s', ...
                                  M.sStation, M.sYear, opts.freq_scale_mode, M.lbl), ...
                  'Visible', opts.visible, 'Position', opts.figPosWide, 'Color', 'w');
    ax = axes('Parent', hFig);
    hold(ax, 'on');

    hSurf = pcolor(ax, xEdges, yEdges, C_pad);
    set(hSurf, 'EdgeColor', 'none', 'HandleVisibility', 'off');
    set(ax, 'Color', 'w');
    colormap(ax, turbo(256));
    clim(ax, opts.densityCLim);

    % Horizontal reference lines
    plot(ax, [fMin, fMax], [0, 0], '-', 'Color', [0.45, 0.45, 0.45], 'LineWidth', 0.9, ...
         'DisplayName', 'Zero (1:1 Ideal)');
    plot(ax, [fMin, fMax], [M.p95, M.p95], '--', 'Color', [0.15, 0.15, 0.15], 'LineWidth', 1.1, ...
         'DisplayName', sprintf('95th pct (%+.4f MHz)', M.p95));
    plot(ax, [fMin, fMax], [M.p99, M.p99], '-.', 'Color', [0.35, 0.35, 0.35], 'LineWidth', 1.1, ...
         'DisplayName', sprintf('99th pct (%+.4f MHz)', M.p99));

    % Subtle vertical frequency guides
    plot(ax, [8.0, 8.0],   [yLo, yHi], ':', 'Color', [0.45, 0.45, 0.45], 'LineWidth', 0.9, 'HandleVisibility', 'off');
    plot(ax, [12.0, 12.0], [yLo, yHi], ':', 'Color', [0.45, 0.45, 0.45], 'LineWidth', 0.9, 'HandleVisibility', 'off');
    text(ax, 8.12,  yHi - 0.004, '8 MHz',  'FontSize', 9.5, 'Color', [0.35, 0.35, 0.35], 'VerticalAlignment', 'top');
    text(ax, 12.12, yLo + 0.003, '12 MHz', 'FontSize', 9.5, 'Color', [0.35, 0.35, 0.35], 'VerticalAlignment', 'bottom');

    aboveY = err_val > yHi;
    belowY = err_val < yLo;
    if any(aboveY)
        scatter(ax, x_unet(aboveY), repmat(yHi - 0.0025, nnz(aboveY), 1), 36, ...
                [0.45, 0.05, 0.65], '^', 'filled', ...
                'DisplayName', sprintf('Clipped > %+.2f MHz (n = %d)', yHi, nnz(aboveY)));
    end
    if any(belowY)
        scatter(ax, x_unet(belowY), repmat(yLo + 0.0025, nnz(belowY), 1), 36, ...
                [0.05, 0.45, 0.65], 'v', 'filled', ...
                'DisplayName', sprintf('Clipped < %+.2f MHz (n = %d)', yLo, nnz(belowY)));
    end

    hold(ax, 'off');
    if isLog
        set(ax, 'XScale', 'log', 'XMinorTick', 'off');
    end
    grid(ax, 'on');
    box(ax, 'on');
    xlim(ax, [fMin, fMax]);
    ylim(ax, [yLo, yHi]);

    [fTicks, fTickLabels] = get_freq_ticks(opts.freqLim, opts.freq_scale_mode);
    if numel(fTicks) >= 2
        xticks(ax, fTicks);
        xticklabels(ax, fTickLabels);
    end
    set(ax, 'FontSize', 12, 'LineWidth', 1.0, 'TickDir', 'out', 'Layer', 'top');

    cb = colorbar(ax);
    cb.Ticks            = [0, 1, 2, 3, 4];
    cb.TickLabels       = {'1', '10', '10^2', '10^3', '10^4'};
    cb.Label.String     = 'Sessions per bin (log10 scale)';
    cb.Label.FontSize   = 11.5;
    cb.Label.FontWeight = 'bold';

    xlabel(ax, sprintf('foF2 (U-Net, MHz | %s scale)', opts.freq_scale_mode), ...
           'FontSize', 13, 'FontWeight', 'bold', 'Interpreter', 'none');
    ylabel(ax, 'Delta foF2 = foF2 (POLAN) - foF2 (U-Net) (MHz)', ...
           'FontSize', 12.5, 'FontWeight', 'bold', 'Interpreter', 'none');
    title(ax, { ...
        sprintf('CADI %s %s - %s | Variant C: 2D Log-Density (%s / QC %s | %s freq scale)', ...
                M.sStation, M.sYear, M.lbl, M.runTag, M.qcVersion, opts.freq_scale_mode), ...
        sprintf('N = %d | Bin: %.2f x %.3f MHz | Peak bin = %d | Bias = %+.4f | Out-of-range: %d', ...
                M.N, opts.densityBinX, opts.densityBinY, max(H(:)), M.Bias, M.nClippedLow + M.nClippedHigh)}, ...
        'FontSize', 12, 'FontWeight', 'bold', 'Interpreter', 'none');

    lgd = legend(ax, 'Location', 'southoutside', 'Orientation', 'horizontal', ...
                 'FontSize', 10, 'Interpreter', 'none');
    if numel(lgd.String) >= 4
        lgd.NumColumns = 2;
    end

    pngPath = save_and_close_figure(hFig, basePath, opts);
end

% =========================================================================
% LOCAL HELPER: SAVE PNG (AND OPTIONAL FIG) AND CLOSE FIGURE
% =========================================================================
function pngPath = save_and_close_figure(hFig, basePath, opts)
    pngPath = '';
    if opts.savePNG
        pngPath = [basePath, '.png'];
        exportgraphics(hFig, pngPath, 'Resolution', opts.pngDPI);
    end
    if opts.saveFIG
        figPath = [basePath, '.fig'];
        set(hFig, 'CreateFcn', 'set(gcbo,''Visible'',''on'')');
        savefig(hFig, figPath);
    end
    close(hFig);
end

% =========================================================================
% LOCAL HELPERS: TAG NORMALIZATION
% =========================================================================
function val = get_opt_local(opts, name, defaultVal)
    if isfield(opts, name) && ~isempty(opts.(name))
        val = opts.(name);
    else
        val = defaultVal;
    end
end

function tag = normalize_tag_local(rawTag, defaultTag)
    tag = strtrim(char(string(rawTag)));
    while ~isempty(tag) && tag(1) == '_'
        tag = tag(2:end);
    end
    if isempty(tag)
        tag = defaultTag;
    end
end
