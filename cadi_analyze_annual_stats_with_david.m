function davidStats = cadi_analyze_annual_stats_with_david(outBaseDir, davidDir, sStation, targetYear, opts)
% CADI_ANALYZE_ANNUAL_STATS_WITH_DAVID
% Compares neural network annual Base Summaries (<Station>/base_<polanTag>/)
% paired with lightweight QC Sidecars (<Station>/<Year>_stat_<polanTag>_<qcTag>/)
% against David's shared manual ground-truth cache
% (<outBaseDir>/<Station>/CADI_Summary_<Station>_<Year>_David.mat).
%
% Exports CategoryBar, ErrorHist, Scatter, and Hybrid Diurnal PNGs into
% <outBaseDir>/<Station>/<Year>_stat_<polanTag>_<qcTag>/metrics_David/ with
% _<polanTag>_<qcTag>.png suffixes.
%
% Works seamlessly on both full-year Base Summaries (N ~ 104k) and
% David-subset Base Summaries (N ~ 12k, e.g. during POLAN p2 tuning).

    if nargin < 5 || isempty(opts), opts = struct(); end
    polanTag = normalize_tag_local(get_opt_local(opts, 'polanTag', 'p1'), 'p1');
    qcTag    = normalize_tag_local(get_opt_local(opts, 'qcTag',    'qc2'), 'qc2');
    runTag   = sprintf('%s_%s', polanTag, qcTag);

    forceRebuild   = logical(get_opt_local(opts, 'forceRebuild',   false));
    tecScaleFactor = get_opt_local(opts, 'tecScaleFactor', 1.0);
    skipPlot       = logical(get_opt_local(opts, 'skipPlot',       false));
    expectedQcVer  = strtrim(char(string(get_opt_local(opts, 'expectedQcVersion', ''))));

    if ~isfield(opts, 'models') || isempty(opts.models)
        opts.models(1).label = '6ch-combined';
    end

    numModels  = length(opts.models);
    sYear      = sprintf('%04d', targetYear);
    stationDir = fullfile(outBaseDir, sStation);
    statDir    = fullfile(stationDir, sprintf('%s_stat_%s', sYear, runTag));

    if isfield(opts, 'outDir') && ~isempty(opts.outDir)
        outDir = opts.outDir;
    else
        outDir = fullfile(statDir, 'metrics_David');
    end

    if ~skipPlot && ~exist(outDir, 'dir')
        mkdir(outDir);
    end

    expQcDisp = expectedQcVer;
    if isempty(expQcDisp), expQcDisp = '<any>'; end

    fprintf('====================================================================\n');
    fprintf('  CADI %s %s - DAVID GROUND-TRUTH COMPARISON\n', sStation, sYear);
    fprintf('  Run Tag         : %s (polanTag=%s, qcTag=%s) | Expected QC: %s\n', ...
        runTag, polanTag, qcTag, expQcDisp);
    fprintf('  Base Root       : %s\n', fullfile(stationDir, sprintf('base_%s', polanTag)));
    fprintf('  QC Sidecar Dir  : %s\n', statDir);
    fprintf('  Output PNG Dir  : %s | skipPlot=%d\n', outDir, skipPlot);
    fprintf('====================================================================\n');

    % =====================================================================
    % STEP 1: LOAD OR BUILD SHARED DAVID REFERENCE CACHE (<Station>/)
    % =====================================================================
    davidCacheFile = fullfile(stationDir, sprintf('CADI_Summary_%s_%s_David.mat', sStation, sYear));

    if isfile(davidCacheFile) && ~forceRebuild
        fprintf('Loading shared David reference cache: %s\n', davidCacheFile);
        load(davidCacheFile, 'davidData');
    else
        fprintf('Scanning directory for David''s *_pol.mat files: %s\n', davidDir);
        dFiles = dir(fullfile(davidDir, '*_pol.mat'));
        Nd = numel(dFiles);

        if Nd == 0
            error('cadi_analyze_annual_stats_with_david:NoDavidFiles', ...
                  'No *_pol.mat files found in David directory: %s', davidDir);
        end

        fprintf('Found %d reference files. Extracting data...\n', Nd);

        d_dtNums = nan(Nd, 1);
        d_foF2   = nan(Nd, 1);
        d_hmF2   = nan(Nd, 1);
        d_SlabT  = nan(Nd, 1);
        d_TEC    = nan(Nd, 1);

        for i = 1:Nd
            fPath = fullfile(dFiles(i).folder, dFiles(i).name);
            try
                d = load(fPath, 'records');
                if isfield(d, 'records')
                    rec = d.records;
                    d_dtNums(i) = datenum(double(rec.DT(1:6)));

                    if isfield(rec, 'Peak')
                        pk = rec.Peak;
                        if isfield(pk, 'foF2'),  d_foF2(i)  = double(pk.foF2);  end
                        if isfield(pk, 'hmF2'),  d_hmF2(i)  = double(pk.hmF2);  end
                        if isfield(pk, 'SlabT'), d_SlabT(i) = double(pk.SlabT); end

                        if ~isnan(d_SlabT(i)) && ~isnan(d_foF2(i))
                            d_TEC(i) = tecScaleFactor * 0.00124 * d_SlabT(i) * (d_foF2(i)^2);
                        end
                    end
                end
            catch
                fprintf('Error parsing %s\n', dFiles(i).name);
            end
        end

        davidData = struct();
        davidData.station = sStation;
        davidData.year    = targetYear;
        davidData.dt      = datetime(d_dtNums, 'ConvertFrom', 'datenum');
        davidData.foF2    = d_foF2;
        davidData.hmF2    = d_hmF2;
        davidData.SlabT   = d_SlabT;
        davidData.TEC     = d_TEC;

        if ~exist(stationDir, 'dir'), mkdir(stationDir); end
        save(davidCacheFile, 'davidData', '-v7.3');
        fprintf('Saved shared David reference cache to: %s\n', davidCacheFile);
    end

    % Shift datetime to minute start for robust synchronization (ignores seconds mismatch)
    dt_David_sync = dateshift(davidData.dt, 'start', 'minute');

    % =====================================================================
    % STEP 2: LOOP THROUGH NEURAL NETWORKS AND COMPARE WITH DAVID
    % =====================================================================
    paramsToPlot = {
        'foF2',  'foF2 [MHz]';
        'hmF2',  'hmF2 [km]';
        'TEC',   'TEC [TECU]';
        'SlabT', 'Slab Thickness [km]'
    };

    catNamesShort = {'C1 (Good)', 'C2 (E/Es)', 'C3 (Jagged)', 'C4 (Es Block)', 'C5 (Weak)', 'C6 (Missed)'};

    davidStats = repmat(struct( ...
        'label', '', 'polanTag', polanTag, 'qcTag', qcTag, 'runTag', runTag, ...
        'qcVersion', '', 'baseFile', '', 'qcFile', '', ...
        'nBase', 0, 'matchedCount', 0, 'catCounts', zeros(1, 6), 'nC1', 0, ...
        'foF2_Bias', NaN, 'foF2_MAE', NaN, 'foF2_RMSE', NaN, 'foF2_R', NaN, ...
        'hmF2_Bias', NaN, 'hmF2_MAE', NaN, 'hmF2_RMSE', NaN, 'hmF2_R', NaN, ...
        'TEC_Bias',  NaN, 'TEC_MAE',  NaN, 'TEC_RMSE',  NaN, 'TEC_R',  NaN, ...
        'SlabT_Bias',NaN, 'SlabT_MAE',NaN, 'SlabT_RMSE',NaN, 'SlabT_R',NaN), ...
        numModels, 1);
    loadedQcVers = {};

    loadOpts = struct('polanTag', polanTag, 'qcTag', qcTag, ...
                      'baseFields', {{'foF2', 'hmF2', 'TEC', 'SlabT'}}, 'requireQC', true);

    for m = 1:numModels
        modelLabel = opts.models(m).label;
        safeLabel  = strrep(strrep(modelLabel, '-', '_'), ' ', '_');
        davidStats(m).label = modelLabel;

        try
            [nnData, meta] = cadi_load_summary_with_qc(outBaseDir, sStation, targetYear, modelLabel, loadOpts);
        catch ME
            warning('cadi_analyze_annual_stats_with_david:LoadFailed', ...
                    'Skipping model "%s" (%s): %s', modelLabel, runTag, ME.message);
            continue;
        end

        qcVer = meta.qcVersion;
        davidStats(m).baseFile  = meta.baseFile;
        davidStats(m).qcFile    = meta.qcFile;
        davidStats(m).qcVersion = qcVer;
        davidStats(m).nBase     = meta.N_total;
        loadedQcVers{end+1}     = qcVer; %#ok<AGROW>

        if ~isempty(expectedQcVer) && ~strcmp(qcVer, expectedQcVer)
            warning('cadi_analyze_annual_stats_with_david:QcVersionMismatch', ...
                'Model "%s" (%s) has qcVersion="%s" (expected "%s").', ...
                modelLabel, meta.qcFile, qcVer, expectedQcVer);
        end

        % Sync dates maintaining original chronological order ('stable')
        dt_NN_sync = dateshift(nnData.dt, 'start', 'minute');
        [~, idx_D, idx_NN] = intersect(dt_David_sync, dt_NN_sync, 'stable');

        matchedCount = length(idx_D);
        davidStats(m).matchedCount = matchedCount;

        fprintf('\n====================================================================\n');
        fprintf('Comparing David Ground Truth vs NN Model: %s [%s | QC %s]\n', modelLabel, runTag, qcVer);
        fprintf('  Base Summary     : %s (N_base=%d)\n', meta.baseFile, meta.N_total);
        fprintf('  QC Sidecar       : %s\n', meta.qcFile);
        fprintf('  Matched Sessions : %d (by minute)\n', matchedCount);

        if matchedCount == 0, continue; end

        % --- 2.1 Category Classification Bar Chart ---
        matched_nn_cats = nnData.qualityCategory(idx_NN);
        cat_counts = histcounts(matched_nn_cats, 0.5:6.5);
        davidStats(m).catCounts = cat_counts;

        fprintf('  Category Breakdown on David Matches (%s | QC %s):\n', runTag, qcVer);
        for ci = 1:6
            fprintf('    %-15s : %6d (%5.1f%%)\n', catNamesShort{ci}, cat_counts(ci), 100 * cat_counts(ci) / matchedCount);
        end

        if ~skipPlot
            hFigBar = figure('Visible', 'off', 'Position', [100, 100, 1000, 600], 'Color', 'w');
            bar(1:6, cat_counts, 'FaceColor', [0.2 0.5 0.8]);

            for i = 1:6
                pct = 100 * cat_counts(i) / matchedCount;
                if cat_counts(i) > 0
                    text(i, cat_counts(i), sprintf('%d\n(%.1f%%)', cat_counts(i), pct), ...
                        'HorizontalAlignment', 'center', 'VerticalAlignment', 'bottom', ...
                        'FontWeight', 'bold', 'FontSize', 11);
                end
            end

            set(gca, 'XTick', 1:6, 'XTickLabel', catNamesShort, 'FontSize', 11);
            ylim([0, max(1, max(cat_counts))*1.15]);
            ylabel('Number of Sessions', 'FontSize', 12, 'FontWeight', 'bold');
            title(sprintf('How NN "%s" [%s | QC %s] Classified David''s %d Reference Ionograms', ...
                modelLabel, runTag, qcVer, matchedCount), ...
                'FontSize', 14, 'FontWeight', 'bold', 'Interpreter', 'none');
            grid on;

            outBar = fullfile(outDir, sprintf('David_vs_%s_CategoryBar_%s.png', safeLabel, runTag));
            exportgraphics(hFigBar, outBar, 'Resolution', 150);
            close(hFigBar);
        end

        % --- Filter strictly for Category 1 matches for ErrorHist and Scatter ---
        valid_C1_mask = (matched_nn_cats == 1);
        idx_D_C1      = idx_D(valid_C1_mask);
        idx_NN_C1     = idx_NN(valid_C1_mask);
        davidStats(m).nC1 = length(idx_D_C1);

        fprintf('  Category 1 (Good F2) Matches: %d (%.2f%% of matched)\n', ...
            length(idx_D_C1), 100 * length(idx_D_C1) / matchedCount);

        for pIdx = 1:size(paramsToPlot, 1)
            pField    = paramsToPlot{pIdx, 1};
            val_David = davidData.(pField)(idx_D_C1);
            val_NN    = nnData.(pField)(idx_NN_C1);
            valid_pts = isfinite(val_David) & isfinite(val_NN);
            if nnz(valid_pts) >= 2
                X_v    = val_David(valid_pts);
                Y_v    = val_NN(valid_pts);
                d_v    = Y_v - X_v;
                b_v    = mean(d_v);
                mae_v  = mean(abs(d_v));
                rmse_v = sqrt(mean(d_v.^2));
                r_v    = corr(X_v, Y_v);
                davidStats(m).([pField '_Bias']) = b_v;
                davidStats(m).([pField '_MAE'])  = mae_v;
                davidStats(m).([pField '_RMSE']) = rmse_v;
                davidStats(m).([pField '_R'])    = r_v;
                fprintf('    %-6s (N=%5d): Bias=%+7.3f | MAE=%6.3f | RMSE=%6.3f | R=%.4f\n', ...
                    pField, nnz(valid_pts), b_v, mae_v, rmse_v, r_v);
            end
        end

        if skipPlot
            continue;
        end

        % --- 2.2 ErrorHist (NN Prediction - David Reference) ---
        hFigEH = figure('Visible', 'off', 'Position', [100, 100, 1400, 1200], 'Color', 'w');
        sgtitle(sprintf('Error Distribution (NN Prediction - David Ref): %s [%s | QC %s]', ...
            modelLabel, runTag, qcVer), 'FontSize', 18, 'FontWeight', 'bold', 'Interpreter', 'none');

        for pIdx = 1:size(paramsToPlot, 1)
            pField = paramsToPlot{pIdx, 1};
            pLabel = paramsToPlot{pIdx, 2};

            val_David = davidData.(pField)(idx_D_C1);
            val_NN    = nnData.(pField)(idx_NN_C1);

            valid_pts = isfinite(val_David) & isfinite(val_NN);
            delta = val_NN(valid_pts) - val_David(valid_pts);

            subplot(2, 2, pIdx);
            if ~isempty(delta)
                histogram(delta, 80, 'FaceColor', [0.8 0.3 0.3], 'EdgeColor', 'none');
                hold on; xline(0, 'k-', 'LineWidth', 1.5); xline(mean(delta), 'b--', 'LineWidth', 2.0); hold off;
                title(sprintf('\\Delta %s (Bias=%+.2f, MAE=%.2f)', pField, mean(delta), mean(abs(delta))), 'FontSize', 14);
            end
            xlabel(sprintf('%s - David %s', modelLabel, pLabel), 'FontSize', 12, 'Interpreter', 'none');
            ylabel('Count', 'FontSize', 12);
            grid on;
        end
        outEH = fullfile(outDir, sprintf('David_vs_%s_ErrorHist_%s.png', safeLabel, runTag));
        exportgraphics(hFigEH, outEH, 'Resolution', 150);
        close(hFigEH);

        % --- 2.3 Scatter (Regression) ---
        hFigScat = figure('Visible', 'off', 'Position', [100, 100, 1400, 1200], 'Color', 'w');
        sgtitle(sprintf('Regression Analysis: David Reference vs NN %s [%s | QC %s]', ...
            modelLabel, runTag, qcVer), 'FontSize', 18, 'FontWeight', 'bold', 'Interpreter', 'none');

        for pIdx = 1:size(paramsToPlot, 1)
            pField = paramsToPlot{pIdx, 1};
            pLabel = paramsToPlot{pIdx, 2};

            X_Truth = davidData.(pField)(idx_D_C1);
            Y_Pred  = nnData.(pField)(idx_NN_C1);

            valid_pts = isfinite(X_Truth) & isfinite(Y_Pred);
            X = X_Truth(valid_pts); Y = Y_Pred(valid_pts);

            subplot(2, 2, pIdx);
            if numel(X) >= 2
                scatter(X, Y, 15, [0.3 0.3 0.3], 'filled', 'MarkerFaceAlpha', 0.4);
                hold on;
                min_val = min([X; Y]); max_val = max([X; Y]);
                plot([min_val, max_val], [min_val, max_val], '--k', 'LineWidth', 1.5);

                p_fit = polyfit(X, Y, 1);
                x_fit = linspace(min_val, max_val, 100);
                plot(x_fit, polyval(p_fit, x_fit), '-b', 'LineWidth', 2.0);

                r_val = corr(X, Y); rmse_val = sqrt(mean((Y - X).^2));
                title(sprintf('%s (R=%.3f, RMSE=%.2f)', pField, r_val, rmse_val), 'FontSize', 14);
                xlim([min_val, max_val]); ylim([min_val, max_val]);
                axis equal; hold off;
            else
                title(sprintf('%s (Insufficient Data)', pField), 'FontSize', 14);
            end
            xlabel(sprintf('David Reference %s', pLabel), 'FontSize', 12, 'Interpreter', 'none');
            ylabel(sprintf('NN %s %s', modelLabel, pLabel), 'FontSize', 12, 'Interpreter', 'none');
            grid on;
        end
        outScat = fullfile(outDir, sprintf('David_vs_%s_Scatter_%s.png', safeLabel, runTag));
        exportgraphics(hFigScat, outScat, 'Resolution', 150);
        close(hFigScat);

        % --- 2.4 Hybrid Pairwise Diurnal Plots ---
        mVec_NN = month(nnData.dt);
        utH_NN  = hour(nnData.dt) + minute(nnData.dt)/60;

        mVec_D  = month(davidData.dt);
        utH_D   = hour(davidData.dt) + minute(davidData.dt)/60;

        binStep   = 0.25;
        t_edges   = 0 : binStep : 24;
        t_centers = t_edges(1:end-1) + binStep/2;

        binStep_D   = 1.0;
        t_edges_D   = 0 : binStep_D : 24;
        t_centers_D = t_edges_D(1:end-1) + binStep_D/2;

        monthNames = {'Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'};

        for pIdx = 1:size(paramsToPlot, 1)
            pField = paramsToPlot{pIdx, 1};
            pLabel = paramsToPlot{pIdx, 2};

            hFigPD = figure('Visible', 'off', 'Position', [50, 50, 2000, 1200], 'Color', 'w');
            sgtitle(sprintf('Diurnal %s: David Ground Truth (Red) vs NN %s (Blue) [%s | QC %s | N_base=%d]', ...
                pField, modelLabel, runTag, qcVer, meta.N_total), ...
                'FontSize', 16, 'FontWeight', 'bold', 'Interpreter', 'none');

            for mo = 1:12
                ax = subplot(3, 4, mo, 'Parent', hFigPD);
                hold(ax, 'on'); grid(ax, 'on'); box(ax, 'on');
                title(ax, monthNames{mo});

                all_y_month = [];

                % 1. Process NN Data (All C1 for this month)
                idx_mo_NN = (mVec_NN == mo) & (nnData.qualityCategory == 1);
                t_NN = utH_NN(idx_mo_NN);
                y_NN = nnData.(pField)(idx_mo_NN);

                if ~isempty(t_NN)
                    [~, bins_NN] = histc(t_NN, t_edges);
                    p25 = nan(1, length(t_centers)); p50 = nan(1, length(t_centers)); p75 = nan(1, length(t_centers));
                    for b = 1:length(t_centers)
                        yb = y_NN(bins_NN == b);
                        if ~isempty(yb)
                            p25(b) = prctile(yb, 25); p50(b) = median(yb); p75(b) = prctile(yb, 75);
                        end
                    end
                    v_nn = ~isnan(p50);
                    if any(v_nn)
                        tc = t_centers(v_nn);
                        patch(ax, [tc, fliplr(tc)], [p25(v_nn), fliplr(p75(v_nn))], [0.15 0.35 0.85], ...
                            'FaceAlpha', 0.15, 'EdgeColor', 'none', 'HandleVisibility', 'off');
                        plot(ax, tc, p50(v_nn), 'Color', [0.15 0.35 0.85], 'LineWidth', 2.0, 'DisplayName', sprintf('NN %s (Median)', modelLabel));
                        all_y_month = [all_y_month; p25(v_nn)'; p75(v_nn)']; %#ok<AGROW>
                    end
                end

                % 2. Process David Data (All valid points for this month)
                idx_mo_D = (mVec_D == mo);
                t_D = utH_D(idx_mo_D);
                y_D = davidData.(pField)(idx_mo_D);

                valid_D = isfinite(y_D);
                t_D = t_D(valid_D); y_D = y_D(valid_D);

                if ~isempty(t_D)
                    scatter(ax, t_D, y_D, 8, 'r', 'filled', 'MarkerFaceAlpha', 0.3, 'DisplayName', 'David Ref (Raw)');
                    all_y_month = [all_y_month; y_D]; %#ok<AGROW>

                    [~, bins_D] = histc(t_D, t_edges_D);
                    p25_D = nan(1, length(t_centers_D));
                    p50_D = nan(1, length(t_centers_D));
                    p75_D = nan(1, length(t_centers_D));

                    for b = 1:length(t_centers_D)
                        yb = y_D(bins_D == b);
                        if numel(yb) >= 3
                            p25_D(b) = prctile(yb, 25);
                            p50_D(b) = median(yb);
                            p75_D(b) = prctile(yb, 75);
                        elseif numel(yb) >= 1
                            p50_D(b) = median(yb);
                        end
                    end

                    v_d = ~isnan(p50_D);
                    if any(v_d)
                        tc_d = t_centers_D(v_d);
                        v_patch = ~isnan(p25_D) & ~isnan(p75_D);
                        if any(v_patch)
                            tc_patch = t_centers_D(v_patch);
                            patch(ax, [tc_patch, fliplr(tc_patch)], [p25_D(v_patch), fliplr(p75_D(v_patch))], 'r', ...
                                'FaceAlpha', 0.20, 'EdgeColor', 'none', 'HandleVisibility', 'off');
                        end
                        plot(ax, tc_d, p50_D(v_d), 'Color', 'r', 'LineWidth', 2.0, 'DisplayName', 'David Ref (Median)');
                    end
                end

                % 3. Dynamic Axis Limits
                if numel(all_y_month) >= 2
                    y_min = prctile(all_y_month, 2);
                    y_max = prctile(all_y_month, 98);
                    yspan = max(1, y_max - y_min);
                    yl_min = y_min - yspan * 0.10;
                    yl_max = y_max + yspan * 0.15;

                    if strcmp(pField, 'hmF2') || strcmp(pField, 'SlabT')
                        ylim(ax, [yl_min, yl_max]);
                    else
                        ylim(ax, [max(0, yl_min), yl_max]);
                    end
                else
                    ylim(ax, [0, 1]);
                end

                xlim(ax, [0, 24]);
                xticks(ax, 0:2:24);
                if mo == 1 || mo == 5 || mo == 9, ylabel(ax, pLabel, 'Interpreter', 'none'); end
                if mo > 8, xlabel(ax, 'Time (UT, hours)'); end
            end

            subplot(3,4,1); legend('Location', 'best');
            outPD = fullfile(outDir, sprintf('David_vs_%s_Diurnal_%s_%s.png', safeLabel, pField, runTag));
            exportgraphics(hFigPD, outPD, 'Resolution', 150);
            close(hFigPD);
        end
    end

    uniqueQcVers = unique(loadedQcVers);
    if numel(uniqueQcVers) > 1
        warning('cadi_analyze_annual_stats_with_david:MixedQcVersions', ...
            'Loaded QC sidecars contain mixed QC versions (%s) for runTag="%s"!', ...
            strjoin(uniqueQcVers, ', '), runTag);
    end
    if skipPlot
        fprintf('\nDavid comparison metrics complete (skipPlot=true, runTag=%s).\n', runTag);
    else
        fprintf('\nAll David comparison plots saved successfully to %s (runTag=%s).\n', outDir, runTag);
    end
end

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
