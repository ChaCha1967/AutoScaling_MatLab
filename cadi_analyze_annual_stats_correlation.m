function corrStats = cadi_analyze_annual_stats_correlation(outBaseDir, sStation, targetYear, opts)
% CADI_ANALYZE_ANNUAL_STATS_CORRELATION Generates standalone per-model
% correlation figures comparing foF2 (U-Net) against foF2 (POLAN) using
% pre-compiled annual summary files (CADI_Summary_<Station>_<Year>_<Label>.mat).
%
% Each model is exported as an individual enlarged figure in both PNG and FIG
% formats. In this baseline layout:
%   - No linear regression Fit line is drawn or listed in the legend.
%   - A thin gray 1:1 Ideal reference line is drawn first (underneath points).
%   - Data points are plotted in solid opaque red (no transparency) on top.
%   - No zoom inset is added so FIG files can be inspected at native scale.
%
% Inputs:
%   outBaseDir : Root directory containing CADI_Summary_*.mat files (e.g. 'N:/cadi_proc/')
%   sStation   : 2-character CADI station code (e.g. 'RB')
%   targetYear : 4-digit numeric year (e.g. 2009)
%   opts       : Optional configuration struct:
%                .models          - struct array with .netID and .label
%                .outDir          - output folder for PNG/FIG files
%                                   (default: <outBaseDir>/Correlation_<Station>_<Year>)
%                .allowedCats     - quality categories to include (default: 1 = Good F2)
%                .markerColor     - [R G B] dot color (default: [0.85, 0.08, 0.08] red)
%                .markerSize      - scatter marker size (default: 14)
%                .markerAlpha     - MarkerFaceAlpha (default: 1.0, opaque)
%                .idealLineColor  - [R G B] 1:1 line color (default: [0.65, 0.65, 0.65])
%                .idealLineWidth  - 1:1 line width in pt (default: 0.8)
%                .idealLineStyle  - 1:1 line style (default: '-')
%                .figPosition     - [left bottom width height] px (default: [100 100 820 760])
%                .pngDPI          - exportgraphics DPI (default: 200)
%                .savePNG         - logical flag (default: true)
%                .saveFIG         - logical flag (default: true)
%                .visible         - 'off' (default) or 'on'
%
% Output:
%   corrStats  : Struct array with per-model metrics (label, N, R, RMSE, MAE, Bias,
%                pngPath, figPath).

    if nargin < 4 || isempty(opts), opts = struct(); end
    if ~isfield(opts, 'models') || isempty(opts.models)
        opts.models(1).netID = '';
        opts.models(1).label = 'base-model';
    end

    sYear = sprintf('%04d', targetYear);

    if ~isfield(opts, 'outDir') || isempty(opts.outDir)
        opts.outDir = fullfile(outBaseDir, sprintf('Correlation_%s_%s', sStation, sYear));
    end
    if ~isfield(opts, 'allowedCats')    || isempty(opts.allowedCats),    opts.allowedCats    = 1;                    end
    if ~isfield(opts, 'markerColor')    || isempty(opts.markerColor),    opts.markerColor    = [0.85, 0.08, 0.08];   end
    if ~isfield(opts, 'markerSize')     || isempty(opts.markerSize),     opts.markerSize     = 14;                   end
    if ~isfield(opts, 'markerAlpha')    || isempty(opts.markerAlpha),    opts.markerAlpha    = 1.0;                  end
    if ~isfield(opts, 'idealLineColor') || isempty(opts.idealLineColor), opts.idealLineColor = [0.65, 0.65, 0.65];   end
    if ~isfield(opts, 'idealLineWidth') || isempty(opts.idealLineWidth), opts.idealLineWidth = 0.8;                  end
    if ~isfield(opts, 'idealLineStyle') || isempty(opts.idealLineStyle), opts.idealLineStyle = '-';                  end
    if ~isfield(opts, 'figPosition')    || isempty(opts.figPosition),    opts.figPosition    = [100, 100, 820, 760]; end
    if ~isfield(opts, 'pngDPI')         || isempty(opts.pngDPI),         opts.pngDPI         = 200;                  end
    if ~isfield(opts, 'savePNG')        || isempty(opts.savePNG),        opts.savePNG        = true;                 end
    if ~isfield(opts, 'saveFIG')        || isempty(opts.saveFIG),        opts.saveFIG        = true;                 end
    if ~isfield(opts, 'visible')        || isempty(opts.visible),        opts.visible        = 'off';                end

    if ~exist(opts.outDir, 'dir')
        mkdir(opts.outDir);
    end

    numModels = numel(opts.models);
    corrStats = repmat(struct( ...
        'label', '', 'N', 0, 'R', NaN, 'RMSE', NaN, 'MAE', NaN, 'Bias', NaN, ...
        'pngPath', '', 'figPath', ''), numModels, 1);

    fprintf('====================================================================================\n');
    fprintf('  CADI %s %s - STANDALONE CORRELATION PLOTS: foF2 (U-Net) vs foF2 (POLAN)\n', sStation, sYear);
    fprintf('  Output Directory : %s\n', opts.outDir);
    fprintf('  Models Scheduled : %d | PNG=%d (%d dpi) | FIG=%d\n', ...
            numModels, opts.savePNG, opts.pngDPI, opts.saveFIG);
    fprintf('====================================================================================\n');

    for m = 1:numModels
        lbl       = opts.models(m).label;
        safeLabel = strrep(strrep(lbl, '-', '_'), ' ', '_');
        sumPath   = fullfile(outBaseDir, sprintf('CADI_Summary_%s_%s_%s.mat', sStation, sYear, safeLabel));

        corrStats(m).label = lbl;

        if ~isfile(sumPath)
            warning('cadi_analyze_annual_stats_correlation:MissingSummary', ...
                    'Summary file not found for model "%s": %s (skipping).', lbl, sumPath);
            continue;
        end

        tmp = load(sumPath, 'summaryData');
        sD  = tmp.summaryData;

        if ~isfield(sD, 'qualityCategory') || isempty(sD.qualityCategory)
            sD.qualityCategory = compute_quality_category(sD);
        end

        validMask = ismember(sD.qualityCategory, opts.allowedCats) & ...
                    isfinite(sD.foF2) & isfinite(sD.foF2_unet);
        x_unet = double(sD.foF2_unet(validMask));
        y_pol  = double(sD.foF2(validMask));
        nPts   = numel(x_unet);

        if nPts < 2
            fprintf('  [%2d/%2d] %-16s | Skipped (N = %d < 2 valid points)\n', m, numModels, lbl, nPts);
            continue;
        end

        r_val    = corr(x_unet, y_pol);
        err_val  = y_pol - x_unet;
        rmse_val = sqrt(mean(err_val .^ 2));
        mae_val  = mean(abs(err_val));
        bias_val = mean(err_val);

        min_f = min([x_unet; y_pol]);
        max_f = max([x_unet; y_pol]);
        pad_f = 0.02 * max(0.5, max_f - min_f);
        axLim = [min_f - pad_f, max_f + pad_f];

        % Create standalone figure for this model
        hFig = figure('Name', sprintf('CADI %s %s Correlation - %s', sStation, sYear, lbl), ...
                      'Visible', opts.visible, 'Position', opts.figPosition, 'Color', 'w');
        ax = axes('Parent', hFig);
        hold(ax, 'on');

        % 1. Draw thin gray 1:1 Ideal reference line FIRST (underneath data points)
        plot(ax, [min_f, max_f], [min_f, max_f], ...
             'LineStyle', opts.idealLineStyle, ...
             'Color', opts.idealLineColor, ...
             'LineWidth', opts.idealLineWidth, ...
             'DisplayName', '1:1 Ideal');

        % 2. Draw data points ON TOP in solid opaque red (no transparency)
        scatter(ax, x_unet, y_pol, opts.markerSize, opts.markerColor, 'filled', ...
                'MarkerFaceAlpha', opts.markerAlpha, ...
                'MarkerEdgeColor', 'none', ...
                'DisplayName', sprintf('Data (N = %d)', nPts));

        hold(ax, 'off');
        grid(ax, 'on');
        box(ax, 'on');
        axis(ax, 'equal');
        xlim(ax, axLim);
        ylim(ax, axLim);
        set(ax, 'FontSize', 12, 'LineWidth', 1.0, 'TickDir', 'out', 'Layer', 'top');

        xlabel(ax, 'foF2 (U-Net, MHz)', 'FontSize', 13, 'FontWeight', 'bold', 'Interpreter', 'none');
        ylabel(ax, 'foF2 (POLAN, MHz)', 'FontSize', 13, 'FontWeight', 'bold', 'Interpreter', 'none');
        title(ax, { ...
            sprintf('CADI %s %s - %s (Good F2 Only)', sStation, sYear, lbl), ...
            sprintf('N = %d | R = %.4f | RMSE = %.3f MHz | MAE = %.3f MHz | Bias = %+.3f MHz', ...
                    nPts, r_val, rmse_val, mae_val, bias_val)}, ...
            'FontSize', 13, 'FontWeight', 'bold', 'Interpreter', 'none');
        legend(ax, 'Location', 'southeast', 'FontSize', 11, 'Interpreter', 'none');

        baseOut = fullfile(opts.outDir, sprintf('CADI_%s_%s_Corr_%s', sStation, sYear, safeLabel));
        pngPath = [baseOut, '.png'];
        figPath = [baseOut, '.fig'];

        if opts.savePNG
            exportgraphics(hFig, pngPath, 'Resolution', opts.pngDPI);
            corrStats(m).pngPath = pngPath;
        end

        if opts.saveFIG
            % Ensure saved FIG opens visibly when double-clicked or opened via openfig
            set(hFig, 'CreateFcn', 'set(gcbo,''Visible'',''on'')');
            savefig(hFig, figPath);
            corrStats(m).figPath = figPath;
        end

        close(hFig);

        corrStats(m).N    = nPts;
        corrStats(m).R    = r_val;
        corrStats(m).RMSE = rmse_val;
        corrStats(m).MAE  = mae_val;
        corrStats(m).Bias = bias_val;

        fprintf('  [%2d/%2d] %-16s | N=%6d | R=%.4f | RMSE=%.3f | MAE=%.3f | Bias=%+.3f MHz\n', ...
                m, numModels, lbl, nPts, r_val, rmse_val, mae_val, bias_val);
    end

    fprintf('====================================================================================\n');
    fprintf('  Correlation export complete. Files saved in: %s\n', opts.outDir);
    fprintf('====================================================================================\n');
end

% =========================================================================
% LOCAL HELPER: FALLBACK 6-CATEGORY CLASSIFICATION (IF MISSING IN SUMMARY)
% =========================================================================
function catID = compute_quality_category(sD)
    N_total = numel(sD.nPtsV);
    hasV    = sD.nPtsV > 0;
    hasR    = sD.nPtsR > 0;

    catID = zeros(N_total, 1);
    isNoV = ~hasV;
    isBlanketedEs = isNoV & (sD.eRegionPx >= 18 | sD.eMaxFreqMHz >= 3.2) & (sD.fRegionPx < 35);
    isMissedF2    = isNoV & (sD.fRegionPx >= 35);
    isWeakIono    = isNoV & ~isBlanketedEs & ~isMissedF2;

    catID(isBlanketedEs) = 4;
    catID(isWeakIono)    = 5;
    catID(isMissedF2)    = 6;

    isE_as_F2 = hasV & ((sD.hmF2 < 165) | (sD.v_hMean < 160 & (sD.v_hMax - sD.v_hMin) < 30));
    isJaggedOrBad = hasV & ~isE_as_F2 & ( ...
        ~hasR | ...
        sD.v_maxJumpUp > 45 | sD.v_maxJumpDn < -18 | sD.v_roughness > 30 | ...
        sD.hmF2 > 520 | sD.H_scale < 5 | sD.H_scale > 120 | ...
        sD.SlabT < 10 | sD.SlabT > 600);

    isGoodF2 = hasV & ~isE_as_F2 & ~isJaggedOrBad;
    catID(isGoodF2)      = 1;
    catID(isE_as_F2)     = 2;
    catID(isJaggedOrBad) = 3;
end
