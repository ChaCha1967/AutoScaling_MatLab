function out = make_step5b_qp_figures(opts)
% MAKE_STEP5B_QP_FIGURES Step 5B visualization and spot-check figure generator
% for Direct QP-ART validation (qp_art_oblique.m + fit_qp_profile_to_oblique.m)
% on manually scaled Blissville, NB - Newton, MA oblique ionograms.
%
% Strictly read-only on Step 5A batch results and manual *_ion.mat files.
% Renders all figures with 'Visible', 'off' (no focus stealing) and exports
% high-resolution .png files plus step5b_selected_cases.{mat,csv} into:
%   N:\Data_Blissville-Boston\QP_ART_Manual_Validation\step5b_figures\
%
% Usage:
%   out = make_step5b_qp_figures()                          % generate all 13 PNGs + manifests
%   out = make_step5b_qp_figures(struct('png_dpi', 300))    % 300-dpi publication export
%   out = make_step5b_qp_figures(struct('render_png', false)) % manifest & forward-ray check only
%
% Generated Figures:
%   1. fig01_overview_rmse_and_regimes.png       (2x2: regimes by UT, RMSE vs UT, box by regime, 12-cat heatmap)
%   2. fig02_overview_qp_vs_polan.png            (2x2: foF2 & hmF2 vs POLAN, ymF2 vs UT, ymF2 vs 2*H_scale)
%   3. fig03_spotcheck_vertical_profiles_2x2.png (2x2: QP vs POLAN vertical profiles for 4 representative cases)
%   4. fig_case01_..fig_case10_*.png             (1x2 per session: oblique ionogram + QP rays | QP vs POLAN profile)

    if nargin < 1 || isempty(opts)
        opts = struct();
    end

    % =====================================================================
    % 1. CONFIGURATION & DEFAULTS
    % =====================================================================
    cfg = struct();
    cfg.batch_mat_path = 'N:\Data_Blissville-Boston\QP_ART_Manual_Validation\qp_manual_batch_results.mat';
    cfg.output_dir     = 'N:\Data_Blissville-Boston\QP_ART_Manual_Validation\step5b_figures';
    cfg.D_km           = 521.95;
    cfg.R_E            = 6371.2;
    cfg.is_half_path   = true;
    cfg.png_dpi        = 200;
    cfg.render_png     = true;
    cfg.max_cases      = Inf; % Set e.g. 2 for quick test

    % Curated 10 representative cases: {case_tag, source_group, session_id, spotcheck_flag}
    cfg.curated_specs = { ...
        'night_interior_spring', 'raw',     '20210512_010553', true;  ...
        'night_interior_winter', 'raw',     '20210103_073531', false; ...
        'day_interior_winter',   'raw',     '20201207_120523', false; ...
        'day_ymLB_autumn_am',    'raw',     '20211119_131639', true;  ...
        'day_ymLB_autumn_pm',    'raw',     '20211124_190609', false; ...
        'degen_ymUB_winter_pm',  'raw',     '20210220_201358', true;  ...
        'degen_foUB_summer_day', 'raw',     '20210727_114925', false; ...
        'stalled_J1e4_summer',   'raw',     '20210810_135716', false; ...
        'rawbad_clean_night',    'raw_bad', '20211106_015139', true;  ...
        'rawbad_degen_ymUB_day', 'raw_bad', '20210911_142758', false  ...
    };

    fns = fieldnames(opts);
    for i = 1:numel(fns)
        cfg.(fns{i}) = opts.(fns{i});
    end

    if ~exist(cfg.batch_mat_path, 'file')
        error('make_step5b_qp_figures:BatchMatMissing', ...
              'Step 5A results file not found: %s', cfg.batch_mat_path);
    end
    if exist('qp_art_oblique', 'file') ~= 2
        error('make_step5b_qp_figures:MissingModule', ...
              'qp_art_oblique.m must be on the MATLAB path.');
    end
    if ~exist(cfg.output_dir, 'dir')
        mkdir(cfg.output_dir);
    end

    t_start = tic;
    fprintf('============================================================================================\n');
    fprintf('  STEP 5B: DIRECT QP-ART OVERVIEW & SPOT-CHECK FIGURE GENERATOR\n');
    fprintf('============================================================================================\n');
    fprintf('[INIT] Batch Results : %s\n', cfg.batch_mat_path);
    fprintf('[INIT] Output Folder : %s\n', cfg.output_dir);
    fprintf('[INIT] Link Physics  : D = %.2f km | R_E = %.1f km | is_half_path = %d\n', ...
            cfg.D_km, cfg.R_E, cfg.is_half_path);
    fprintf('[INIT] Render PNG    : %d (%d dpi)\n', cfg.render_png, cfg.png_dpi);

    % =====================================================================
    % 2. LOAD STEP 5A BATCH TABLE & CLASSIFY REGIMES
    % =====================================================================
    B = load(cfg.batch_mat_path, 'T_results', 'fit_details');
    T = B.T_results;
    fit_details = B.fit_details;

    n_all = height(T);
    match_frac = T.n_matched ./ max(1, T.n_total);
    is_stall   = isnan(T.RMSE_R_km) | (T.cost_final >= 1e3) | (match_frac < 0.50);

    regime = repmat("Interior", n_all, 1);
    regime(T.hit_ym_lb & ~is_stall) = "ym=LB";
    regime(T.hit_ym_ub & ~is_stall) = "ym=UB";
    regime(T.hit_fo_ub & ~is_stall) = "fo=UB";
    regime(is_stall)                = "Stalled";

    ut_hour = parse_ut_hours(T.session_id, T.ut_timestamp);

    T.match_frac = match_frac;
    T.is_stall   = is_stall;
    T.regime     = regime;
    T.ut_hour    = ut_hour;

    % Build overview summary table by regime & group
    T_overview = build_regime_summary(T);

    % =====================================================================
    % 3. PREPARE CURATED CASE DATA (RECOMPUTING CONSISTENT QP-ART RAYS)
    % =====================================================================
    n_spec = min(size(cfg.curated_specs, 1), cfg.max_cases);
    case_records = struct([]);
    manifest_rows = cell(n_spec, 1);

    for i = 1:n_spec
        tag_str   = cfg.curated_specs{i, 1};
        grp_str   = string(cfg.curated_specs{i, 2});
        sid_str   = string(cfg.curated_specs{i, 3});
        is_spot   = logical(cfg.curated_specs{i, 4});

        row_idx = find(T.session_id == sid_str & T.source_group == grp_str, 1, 'first');
        if isempty(row_idx)
            warning('make_step5b_qp_figures:CaseNotFound', ...
                    'Curated case %s (%s) not found in batch table; skipping.', sid_str, grp_str);
            continue;
        end

        r = T(row_idx, :);
        S_ion = load(char(r.mat_path));

        % Extract lower-ray (and trimmed upper-ray) manual oblique trace
        [f_low_obs, R_low_obs, f_up_obs, R_up_obs] = extract_manual_oblique_segments(S_ion, cfg);

        % Compute forward QP-ART rays & vertical QP profile consistently with link physics
        f_min_eval = max(1.0, min(double(S_ion.freq_mhz)));
        f_max_eval = max([max(double(S_ion.freq_mhz)), r.MOF_fit * 1.1, r.f_ob_max_MHz * 1.2], [], 'omitnan');
        f_eval_vec = linspace(f_min_eval, min(25.0, f_max_eval), 200);

        art_qp = qp_art_oblique(r.foF2_qp, r.hmF2_qp, r.ymF2_qp, ...
                                cfg.D_km, f_eval_vec, cfg.is_half_path, cfg.R_E);

        fig_name = sprintf('fig_case%02d_%s_%s.png', i, char(sid_str), tag_str);
        fig_path = fullfile(cfg.output_dir, fig_name);

        rec = struct();
        rec.case_num       = i;
        rec.case_tag       = string(tag_str);
        rec.is_spotcheck   = is_spot;
        rec.row_idx        = row_idx;
        rec.row            = r;
        rec.p0             = fit_details(row_idx).p0;
        rec.S_ion          = S_ion;
        rec.f_low_obs      = f_low_obs;
        rec.R_low_obs      = R_low_obs;
        rec.f_up_obs       = f_up_obs;
        rec.R_up_obs       = R_up_obs;
        rec.art_qp         = art_qp;
        rec.fig_name       = string(fig_name);
        rec.fig_path       = string(fig_path);

        if isempty(case_records)
            case_records = rec;
        else
            case_records(end+1) = rec; %#ok<AGROW>
        end

        manifest_rows{i} = table( ...
            i, string(tag_str), is_spot, r.session_id, r.source_group, r.category, ...
            r.ut_timestamp, r.ut_hour, r.regime, ...
            r.foF2_qp, r.hmF2_qp, r.ymF2_qp, r.hb_qp, r.MOF_fit, ...
            r.RMSE_R_km, r.MAE_R_km, r.n_matched, r.n_total, r.n_upper_trimmed, ...
            r.foF2_polan, r.hmF2_polan, r.ScaleHt_polan, r.dfoF2_qp_polan, r.dhmF2_qp_polan, ...
            r.iterations, r.funcCount, r.cost_final, string(fig_name), r.mat_path, ...
            'VariableNames', { ...
            'CaseNum', 'CaseTag', 'SpotCheck', 'session_id', 'source_group', 'category', ...
            'ut_timestamp', 'ut_hour', 'regime', ...
            'foF2_qp', 'hmF2_qp', 'ymF2_qp', 'hb_qp', 'MOF_fit', ...
            'RMSE_R_km', 'MAE_R_km', 'n_matched', 'n_total', 'n_upper_trimmed', ...
            'foF2_polan', 'hmF2_polan', 'ScaleHt_polan', 'dfoF2_qp_polan', 'dhmF2_qp_polan', ...
            'iterations', 'funcCount', 'cost_final', 'figure_file', 'mat_path'});
    end

    T_cases = vertcat(manifest_rows{:});

    % =====================================================================
    % 4. SAVE MANIFEST FILES (step5b_selected_cases.mat / .csv)
    % =====================================================================
    manifest_mat = fullfile(cfg.output_dir, 'step5b_selected_cases.mat');
    manifest_csv = fullfile(cfg.output_dir, 'step5b_selected_cases.csv');

    save(manifest_mat, 'T_cases', 'T_overview', 'cfg', '-v7.3');
    writetable(T_cases, manifest_csv, 'QuoteStrings', 'all');
    fprintf('[SAVE] Manifest written: %s (%d curated cases)\n', manifest_csv, height(T_cases));

    % =====================================================================
    % 5. RENDER HIGH-RESOLUTION PNG FIGURES ('Visible', 'off')
    % =====================================================================
    generated_pngs = strings(0, 1);

    if cfg.render_png
        % Overview Fig 1: Regimes, RMSE vs UT, Boxplot, 12-Category Heatmap
        p1 = fullfile(cfg.output_dir, 'fig01_overview_rmse_and_regimes.png');
        plot_overview_rmse_and_regimes(T, p1, cfg.png_dpi);
        generated_pngs(end+1, 1) = string(p1);
        fprintf('[PNG] Saved %s\n', p1);

        % Overview Fig 2: QP-ART vs Manual POLAN & ymF2 Bounds
        p2 = fullfile(cfg.output_dir, 'fig02_overview_qp_vs_polan.png');
        plot_overview_qp_vs_polan(T, p2, cfg.png_dpi);
        generated_pngs(end+1, 1) = string(p2);
        fprintf('[PNG] Saved %s\n', p2);

        % Spot-Check Fig 3: 2x2 Vertical QP vs Manual POLAN Profiles
        spot_recs = case_records([case_records.is_spotcheck]);
        if ~isempty(spot_recs)
            p3 = fullfile(cfg.output_dir, 'fig03_spotcheck_vertical_profiles_2x2.png');
            plot_spotcheck_profiles_2x2(spot_recs, p3, cfg.png_dpi);
            generated_pngs(end+1, 1) = string(p3);
            fprintf('[PNG] Saved %s\n', p3);
        end

        % Detailed Per-Session 1x2 Overlay + Profile Figures
        for k = 1:numel(case_records)
            rec = case_records(k);
            plot_single_session_qp_vs_polan(rec, cfg);
            generated_pngs(end+1, 1) = rec.fig_path; %#ok<AGROW>
            fprintf('[PNG] Saved %s\n', char(rec.fig_path));
        end
    else
        fprintf('[INFO] render_png = false: skipped PNG figure rendering.\n');
    end

    elapsed_s = toc(t_start);
    fprintf('============================================================================================\n');
    fprintf('  STEP 5B COMPLETE in %.1f s | PNGs generated: %d | Output: %s\n', ...
            elapsed_s, numel(generated_pngs), cfg.output_dir);
    fprintf('============================================================================================\n');

    out = struct( ...
        'T_cases',        T_cases, ...
        'T_overview',     T_overview, ...
        'generated_pngs', generated_pngs, ...
        'manifest_mat',   manifest_mat, ...
        'manifest_csv',   manifest_csv, ...
        'output_dir',     cfg.output_dir, ...
        'elapsed_sec',    elapsed_s);
end

% =========================================================================
% OVERVIEW FIGURE 1: REGIMES, RMSE vs UT, DISTRIBUTIONS & 12-CAT HEATMAP
% =========================================================================
function plot_overview_rmse_and_regimes(T, out_png, png_dpi)
    fig = figure('Color', 'w', 'Units', 'pixels', 'Position', [40, 40, 1450, 960], ...
                 'Visible', 'off', 'IntegerHandle', 'off', 'HandleVisibility', 'off');
    c_fig = onCleanup(@() safe_delete(fig));
    tl = tiledlayout(fig, 2, 2, 'TileSpacing', 'compact', 'Padding', 'compact');
    title(tl, 'Step 5A/5B Overview: Direct QP-ART Regimes & Group-Range Residuals (Blissville–Newton, D = 521.95 km, Free MOF)', ...
          'FontSize', 12, 'FontWeight', 'bold');

    reg_order  = ["Interior", "ym=LB", "ym=UB", "fo=UB", "Stalled"];
    reg_colors = [0.12 0.56 0.28; ... % Interior: green
                  0.90 0.55 0.05; ... % ym=LB: orange
                  0.20 0.42 0.82; ... % ym=UB: blue
                  0.68 0.16 0.72; ... % fo=UB: purple
                  0.82 0.15 0.15];    % Stalled: red

    % Panel 1: Stacked bar of regime counts by UT slot (raw) + raw_bad total
    ax1 = nexttile(tl, 1);
    hold(ax1, 'on'); grid(ax1, 'on'); box(ax1, 'on');
    slot_labels = {'raw UT00-08', 'raw UT08-16', 'raw UT16-24', 'raw\_bad (all)'};
    M_cnt = zeros(4, numel(reg_order));
    ut_keys = ["UT00_08", "UT08_16", "UT16_24"];
    for s = 1:3
        m_s = (T.source_group == "raw") & (T.ut_slot == ut_keys(s));
        for r = 1:numel(reg_order)
            M_cnt(s, r) = sum(m_s & T.regime == reg_order(r));
        end
    end
    m_b = (T.source_group == "raw_bad");
    for r = 1:numel(reg_order)
        M_cnt(4, r) = sum(m_b & T.regime == reg_order(r));
    end
    hb = bar(ax1, 1:4, M_cnt, 'stacked', 'BarWidth', 0.62);
    for r = 1:numel(reg_order)
        hb(r).FaceColor = reg_colors(r, :);
        hb(r).DisplayName = char(reg_order(r));
    end
    set(ax1, 'XTick', 1:4, 'XTickLabel', slot_labels, 'FontSize', 10, 'TickDir', 'out');
    ylabel(ax1, 'Session Count', 'FontWeight', 'bold');
    title(ax1, '1. Fit Regime Breakdown by UT Slot (raw) & raw\_bad', 'FontWeight', 'bold');
    legend(ax1, 'Location', 'northeast', 'NumColumns', 2);

    % Panel 2: RMSE_R' vs UT hour (converged fits, raw circles & raw_bad triangles)
    ax2 = nexttile(tl, 2);
    hold(ax2, 'on'); grid(ax2, 'on'); box(ax2, 'on');
    for r = 1:4 % exclude Stalled (NaN / >70 km)
        m_r = (T.source_group == "raw") & (T.regime == reg_order(r));
        m_rb = (T.source_group == "raw_bad") & (T.regime == reg_order(r));
        if any(m_r)
            scatter(ax2, T.ut_hour(m_r), T.RMSE_R_km(m_r), 38, reg_colors(r, :), 'o', 'filled', ...
                    'MarkerEdgeColor', 'k', 'LineWidth', 0.5, 'DisplayName', sprintf('%s (raw)', reg_order(r)));
        end
        if any(m_rb)
            scatter(ax2, T.ut_hour(m_rb), T.RMSE_R_km(m_rb), 46, reg_colors(r, :), '^', 'filled', ...
                    'MarkerEdgeColor', 'k', 'LineWidth', 0.6, 'DisplayName', sprintf('%s (raw\\_bad)', reg_order(r)));
        end
    end
    xline(ax2, [8, 16], 'k:', 'LineWidth', 1.2, 'HandleVisibility', 'off');
    xlim(ax2, [0, 24]); xticks(ax2, 0:4:24);
    ylim(ax2, [0, min(20, max(T.RMSE_R_km(~T.is_stall), [], 'omitnan') * 1.1)]);
    xlabel(ax2, 'Universal Time (UT), hours', 'FontWeight', 'bold');
    ylabel(ax2, 'Half-Path Residual RMSE_{R''}, km', 'FontWeight', 'bold');
    title(ax2, '2. Converged RMSE_{R''} vs. UT Hour (Circles=raw, Triangles=raw\_bad)', 'FontWeight', 'bold');
    set(ax2, 'FontSize', 10, 'TickDir', 'out');
    legend(ax2, 'Location', 'northwest', 'FontSize', 8.5, 'NumColumns', 2);

    % Panel 3: RMSE_R' distribution by boundary regime (raw converged)
    ax3 = nexttile(tl, 3);
    hold(ax3, 'on'); grid(ax3, 'on'); box(ax3, 'on');
    rng(42);
    for r = 1:4
        m_r = (T.source_group == "raw") & (T.regime == reg_order(r));
        vals = T.RMSE_R_km(m_r);
        vals = vals(isfinite(vals));
        if isempty(vals), continue; end
        q25 = prctile(vals, 25); q50 = median(vals); q75 = prctile(vals, 75);
        patch(ax3, [r-0.25, r+0.25, r+0.25, r-0.25], [q25, q25, q75, q75], reg_colors(r, :), ...
              'FaceAlpha', 0.25, 'EdgeColor', reg_colors(r, :), 'LineWidth', 1.6);
        plot(ax3, [r-0.25, r+0.25], [q50, q50], 'Color', reg_colors(r, :), 'LineWidth', 2.8);
        jit = (rand(size(vals)) - 0.5) * 0.22;
        scatter(ax3, r + jit, vals, 26, reg_colors(r, :), 'filled', 'MarkerEdgeColor', 'k', 'LineWidth', 0.4);
        text(ax3, r, max(vals) + 0.6, sprintf('N=%d\nMed=%.2f', numel(vals), q50), ...
             'HorizontalAlignment', 'center', 'FontSize', 8.5, 'FontWeight', 'bold');
    end
    xlim(ax3, [0.4, 4.6]);
    ylim(ax3, [0, 19.5]);
    set(ax3, 'XTick', 1:4, 'XTickLabel', cellstr(reg_order(1:4)), 'FontSize', 10, 'TickDir', 'out');
    ylabel(ax3, 'Half-Path Residual RMSE_{R''}, km', 'FontWeight', 'bold');
    title(ax3, '3. Converged raw RMSE_{R''} by Bound Regime (IQR Box + Median)', 'FontWeight', 'bold');

    % Panel 4: 4x3 (Season x UT) heatmap of median RMSE_R' (raw converged)
    ax4 = nexttile(tl, 4);
    seasons = ["Winter", "Spring", "Summer", "Autumn"];
    H_med   = nan(4, 3);
    H_txt   = cell(4, 3);
    for s = 1:4
        for u = 1:3
            m_tot = (T.source_group == "raw") & (T.season == seasons(s)) & (T.ut_slot == ut_keys(u));
            m_cv  = m_tot & ~T.is_stall;
            m_int = m_cv & (T.regime == "Interior");
            if any(m_cv)
                H_med(s, u) = median(T.RMSE_R_km(m_cv), 'omitnan');
            end
            H_txt{s, u} = sprintf('%.2f km\n(%d/%d cv)\nInt:%d', H_med(s, u), sum(m_cv), sum(m_tot), sum(m_int));
        end
    end
    imagesc(ax4, H_med);
    colormap(ax4, parula(256)); clim(ax4, [0.5, 7.5]); cb = colorbar(ax4);
    cb.Label.String = 'Median RMSE_{R''}, km';
    for s = 1:4
        for u = 1:3
            tcol = 'k';
            if isfinite(H_med(s, u)) && H_med(s, u) < 3.5, tcol = 'w'; end
            text(ax4, u, s, H_txt{s, u}, 'HorizontalAlignment', 'center', ...
                 'VerticalAlignment', 'middle', 'Color', tcol, 'FontSize', 9, 'FontWeight', 'bold');
        end
    end
    set(ax4, 'XTick', 1:3, 'XTickLabel', {'UT00-08', 'UT08-16', 'UT16-24'}, ...
             'YTick', 1:4, 'YTickLabel', cellstr(seasons), 'FontSize', 10, 'TickDir', 'out');
    title(ax4, '4. raw Median RMSE_{R''} Heatmap (Season \times UT Slot)', 'FontWeight', 'bold');

    exportgraphics(fig, out_png, 'Resolution', png_dpi);
end

% =========================================================================
% OVERVIEW FIGURE 2: QP-ART vs MANUAL POLAN & PARAMETER BOUNDS
% =========================================================================
function plot_overview_qp_vs_polan(T, out_png, png_dpi)
    fig = figure('Color', 'w', 'Units', 'pixels', 'Position', [40, 40, 1450, 960], ...
                 'Visible', 'off', 'IntegerHandle', 'off', 'HandleVisibility', 'off');
    c_fig = onCleanup(@() safe_delete(fig));
    tl = tiledlayout(fig, 2, 2, 'TileSpacing', 'compact', 'Padding', 'compact');
    title(tl, 'Step 5A/5B Overview: Direct QP-ART vs. Manual POLAN & Layer Thickness Behavior (raw + raw\_bad, Converged)', ...
          'FontSize', 12, 'FontWeight', 'bold');

    reg_order  = ["Interior", "ym=LB", "ym=UB", "fo=UB"];
    reg_colors = [0.12 0.56 0.28; 0.90 0.55 0.05; 0.20 0.42 0.82; 0.68 0.16 0.72];

    % Panel 1: foF2_qp vs foF2_polan
    ax1 = nexttile(tl, 1);
    hold(ax1, 'on'); grid(ax1, 'on'); box(ax1, 'on');
    for r = 1:4
        m_r  = (T.source_group == "raw") & (T.regime == reg_order(r));
        m_rb = (T.source_group == "raw_bad") & (T.regime == reg_order(r));
        if any(m_r)
            scatter(ax1, T.foF2_polan(m_r), T.foF2_qp(m_r), 38, reg_colors(r, :), 'o', 'filled', ...
                    'MarkerEdgeColor', 'k', 'LineWidth', 0.5, 'DisplayName', sprintf('%s (raw)', reg_order(r)));
        end
        if any(m_rb)
            scatter(ax1, T.foF2_polan(m_rb), T.foF2_qp(m_rb), 46, reg_colors(r, :), '^', 'filled', ...
                    'MarkerEdgeColor', 'k', 'LineWidth', 0.6, 'DisplayName', sprintf('%s (raw\\_bad)', reg_order(r)));
        end
    end
    plot(ax1, [1.5, 19], [1.5, 19], 'k--', 'LineWidth', 1.3, 'DisplayName', '1:1 line');
    yline(ax1, 18.0, 'm:', 'LineWidth', 1.2, 'HandleVisibility', 'off');
    xlim(ax1, [1.5, 11.5]); ylim(ax1, [1.5, 19.0]);
    xlabel(ax1, 'Manual POLAN f_oF_2, MHz', 'FontWeight', 'bold');
    ylabel(ax1, 'Direct QP-ART f_oF_2, MHz', 'FontWeight', 'bold');
    title(ax1, '1. f_oF_2: QP-ART vs. Manual POLAN (Interior MAE = 0.43 MHz)', 'FontWeight', 'bold');
    set(ax1, 'FontSize', 10, 'TickDir', 'out');
    legend(ax1, 'Location', 'northwest', 'FontSize', 8.2, 'NumColumns', 2);

    % Panel 2: hmF2_qp vs hmF2_polan
    ax2 = nexttile(tl, 2);
    hold(ax2, 'on'); grid(ax2, 'on'); box(ax2, 'on');
    for r = 1:4
        m_r  = (T.source_group == "raw") & (T.regime == reg_order(r));
        m_rb = (T.source_group == "raw_bad") & (T.regime == reg_order(r));
        if any(m_r)
            scatter(ax2, T.hmF2_polan(m_r), T.hmF2_qp(m_r), 38, reg_colors(r, :), 'o', 'filled', ...
                    'MarkerEdgeColor', 'k', 'LineWidth', 0.5, 'DisplayName', sprintf('%s (raw)', reg_order(r)));
        end
        if any(m_rb)
            scatter(ax2, T.hmF2_polan(m_rb), T.hmF2_qp(m_rb), 46, reg_colors(r, :), '^', 'filled', ...
                    'MarkerEdgeColor', 'k', 'LineWidth', 0.6, 'DisplayName', sprintf('%s (raw\\_bad)', reg_order(r)));
        end
    end
    plot(ax2, [180, 420], [180, 420], 'k--', 'LineWidth', 1.3, 'DisplayName', '1:1 line');
    xlim(ax2, [190, 390]); ylim(ax2, [190, 420]);
    xlabel(ax2, 'Manual POLAN h_mF_2, km', 'FontWeight', 'bold');
    ylabel(ax2, 'Direct QP-ART h_mF_2, km', 'FontWeight', 'bold');
    title(ax2, '2. h_mF_2: QP-ART vs. Manual POLAN (Interior MAE = 16.8 km)', 'FontWeight', 'bold');
    set(ax2, 'FontSize', 10, 'TickDir', 'out');
    legend(ax2, 'Location', 'northwest', 'FontSize', 8.2, 'NumColumns', 2);

    % Panel 3: ymF2_qp vs UT hour with LB=30 and UB=130 lines
    ax3 = nexttile(tl, 3);
    hold(ax3, 'on'); grid(ax3, 'on'); box(ax3, 'on');
    for r = 1:4
        m_r  = (T.source_group == "raw") & (T.regime == reg_order(r));
        m_rb = (T.source_group == "raw_bad") & (T.regime == reg_order(r));
        if any(m_r)
            scatter(ax3, T.ut_hour(m_r), T.ymF2_qp(m_r), 38, reg_colors(r, :), 'o', 'filled', ...
                    'MarkerEdgeColor', 'k', 'LineWidth', 0.5, 'DisplayName', char(reg_order(r)));
        end
        if any(m_rb)
            scatter(ax3, T.ut_hour(m_rb), T.ymF2_qp(m_rb), 46, reg_colors(r, :), '^', 'filled', ...
                    'MarkerEdgeColor', 'k', 'LineWidth', 0.6, 'HandleVisibility', 'off');
        end
    end
    yline(ax3, 30.0,  'r--', 'LineWidth', 1.4, 'DisplayName', 'LB = 30 km');
    yline(ax3, 130.0, 'b--', 'LineWidth', 1.4, 'DisplayName', 'UB = 130 km');
    xline(ax3, [8, 16], 'k:', 'LineWidth', 1.2, 'HandleVisibility', 'off');
    xlim(ax3, [0, 24]); xticks(ax3, 0:4:24);
    ylim(ax3, [20, 142]);
    xlabel(ax3, 'Universal Time (UT), hours', 'FontWeight', 'bold');
    ylabel(ax3, 'Fitted QP Semi-Thickness y_mF_2, km', 'FontWeight', 'bold');
    title(ax3, '3. Diurnal Distribution of y_mF_2 & Boundary Compression / Degeneracy', 'FontWeight', 'bold');
    set(ax3, 'FontSize', 10, 'TickDir', 'out');
    legend(ax3, 'Location', 'eastoutside', 'FontSize', 8.5);

    % Panel 4: ymF2_qp vs 2 * ScaleHt_polan
    ax4 = nexttile(tl, 4);
    hold(ax4, 'on'); grid(ax4, 'on'); box(ax4, 'on');
    for r = 1:4
        m_r = (T.source_group == "raw") & (T.regime == reg_order(r)) & isfinite(T.ScaleHt_polan);
        if any(m_r)
            scatter(ax4, 2.0 * T.ScaleHt_polan(m_r), T.ymF2_qp(m_r), 38, reg_colors(r, :), 'o', 'filled', ...
                    'MarkerEdgeColor', 'k', 'LineWidth', 0.5, 'DisplayName', char(reg_order(r)));
        end
    end
    plot(ax4, [20, 140], [20, 140], 'k--', 'LineWidth', 1.3, 'DisplayName', 'y_m = 2 \cdot H_{scale}');
    yline(ax4, [30, 130], ':', 'Color', [0.5 0.5 0.5], 'HandleVisibility', 'off');
    xlim(ax4, [20, 125]); ylim(ax4, [20, 142]);
    xlabel(ax4, '2 \times POLAN Scale Height (2 \cdot H_{scale}), km', 'FontWeight', 'bold');
    ylabel(ax4, 'Fitted QP Semi-Thickness y_mF_2, km', 'FontWeight', 'bold');
    title(ax4, '4. y_mF_2 vs. 2 \cdot H_{scale} (raw Converged Sessions)', 'FontWeight', 'bold');
    set(ax4, 'FontSize', 10, 'TickDir', 'out');
    legend(ax4, 'Location', 'northwest', 'FontSize', 8.5);

    exportgraphics(fig, out_png, 'Resolution', png_dpi);
end

% =========================================================================
% SPOT-CHECK FIGURE 3: 2x2 VERTICAL PROFILE COMPARISON (QP vs MANUAL POLAN)
% =========================================================================
function plot_spotcheck_profiles_2x2(spot_recs, out_png, png_dpi)
    n_s = min(4, numel(spot_recs));
    fig = figure('Color', 'w', 'Units', 'pixels', 'Position', [40, 40, 1400, 920], ...
                 'Visible', 'off', 'IntegerHandle', 'off', 'HandleVisibility', 'off');
    c_fig = onCleanup(@() safe_delete(fig));
    tl = tiledlayout(fig, 2, 2, 'TileSpacing', 'compact', 'Padding', 'compact');
    title(tl, 'Step 5B Vertical Profile Spot Checks: Direct QP-ART vs. Manual POLAN (Blissville–Newton, D = 521.95 km)', ...
          'FontSize', 12, 'FontWeight', 'bold');

    for k = 1:n_s
        rec = spot_recs(k);
        r   = rec.row;
        ax  = nexttile(tl, k);
        draw_vertical_profile_panel(ax, rec, sprintf('%d. [%s] %s | %s (%s)', ...
            k, char(r.regime), char(r.session_id), char(r.category), char(r.source_group)));
    end

    exportgraphics(fig, out_png, 'Resolution', png_dpi);
end

% =========================================================================
% PER-SESSION 1x2 FIGURE: OBLIQUE IONOGRAM + RAYS | VERTICAL QP vs POLAN
% =========================================================================
function plot_single_session_qp_vs_polan(rec, cfg)
    r     = rec.row;
    S_ion = rec.S_ion;
    art   = rec.art_qp;

    fig = figure('Color', 'w', 'Units', 'pixels', 'Position', [50, 50, 1380, 560], ...
                 'Visible', 'off', 'IntegerHandle', 'off', 'HandleVisibility', 'off');
    c_fig = onCleanup(@() safe_delete(fig));
    tl = tiledlayout(fig, 1, 2, 'TileSpacing', 'compact', 'Padding', 'compact');

    sg_str = sprintf('Case %02d [%s] | %s | %s (%s) | QP=[%.2f MHz, %.1f km, %.1f km] | MOF=%.2f MHz | RMSE_{R''}=%.2f km', ...
                     rec.case_num, char(r.regime), char(r.ut_timestamp), char(r.category), char(r.source_group), ...
                     r.foF2_qp, r.hmF2_qp, r.ymF2_qp, r.MOF_fit, r.RMSE_R_km);
    title(tl, sg_str, 'FontSize', 11, 'FontWeight', 'bold');

    % Panel 1: Native oblique ionogram + manual 1F trace + QP-ART rays
    ax1 = nexttile(tl, 1);
    freq_mhz = double(S_ion.freq_mhz(:)');
    hght_km  = double(S_ion.hght(:));
    pwr_c    = double(S_ion.pwr_cleaned);
    if size(pwr_c, 1) ~= numel(hght_km) && size(pwr_c, 2) == numel(hght_km)
        pwr_c = pwr_c.';
    end

    [F_OB, H_OB] = meshgrid(freq_mhz, hght_km);
    hp = pcolor(ax1, F_OB, H_OB, pwr_c);
    set(hp, 'EdgeColor', 'none', 'HandleVisibility', 'off');
    hold(ax1, 'on');

    % Subsample manual lower ray for clear scatter readability
    if ~isempty(rec.f_low_obs)
        idx_p = round(linspace(1, numel(rec.f_low_obs), min(35, numel(rec.f_low_obs))));
        plot(ax1, rec.f_low_obs(idx_p), rec.R_low_obs(idx_p), 'ko', 'MarkerSize', 5, ...
             'MarkerFaceColor', 'y', 'DisplayName', sprintf('Manual 1F lower ray (%d pts)', numel(rec.f_low_obs)));
    end
    if ~isempty(rec.f_up_obs)
        idx_u = round(linspace(1, numel(rec.f_up_obs), min(12, numel(rec.f_up_obs))));
        plot(ax1, rec.f_up_obs(idx_u), rec.R_up_obs(idx_u), 'ws', 'MarkerSize', 4.5, ...
             'LineWidth', 1.0, 'DisplayName', sprintf('Trimmed upper branch (%d pts)', numel(rec.f_up_obs)));
    end

    if ~isempty(art.f_low)
        plot(ax1, art.f_low, art.p_low, 'w-', 'LineWidth', 3.0, 'HandleVisibility', 'off');
        plot(ax1, art.f_low, art.p_low, 'm-', 'LineWidth', 1.8, ...
             'DisplayName', sprintf('QP-ART lower ray (RMSE=%.2f km)', r.RMSE_R_km));
    end
    if ~isempty(art.f_high)
        plot(ax1, art.f_high, art.p_high, 'w--', 'LineWidth', 2.2, 'HandleVisibility', 'off');
        plot(ax1, art.f_high, art.p_high, 'c--', 'LineWidth', 1.4, ...
             'DisplayName', 'QP-ART upper (Pedersen) ray');
    end
    if isfinite(art.MOF_F2) && isfinite(art.p_at_MOF) && art.MOF_F2 <= max(freq_mhz) * 1.05
        plot(ax1, art.MOF_F2, art.p_at_MOF, 'kp', 'MarkerSize', 10, 'MarkerFaceColor', 'r', ...
             'DisplayName', sprintf('MOF_{fit} = %.2f MHz', art.MOF_F2));
    end

    set(ax1, 'XScale', 'log', 'YDir', 'normal', 'TickDir', 'out', 'Layer', 'top', 'Box', 'on', 'FontSize', 10);
    xlim(ax1, [min(freq_mhz), max(freq_mhz)]);
    ylim(ax1, [max(100, min(hght_km)), min(max(hght_km), 650)]);
    f_ticks = [1, 1.5, 2, 3, 4, 5, 7, 10, 15, 20];
    f_ticks = f_ticks(f_ticks >= min(freq_mhz) & f_ticks <= max(freq_mhz));
    if ~isempty(f_ticks)
        xticks(ax1, f_ticks);
        xticklabels(ax1, arrayfun(@(x) sprintf('%g', x), f_ticks, 'UniformOutput', false));
    end
    colormap(ax1, jet(256)); clim(ax1, [0, 30]); cb = colorbar(ax1); cb.Label.String = 'Power, dB';
    grid(ax1, 'on');
    xlabel(ax1, 'Oblique Frequency f_{ob}, MHz', 'FontWeight', 'bold');
    ylabel(ax1, 'Apparent Half-Path R'' = P''/2, km', 'FontWeight', 'bold');
    title(ax1, sprintf('1. Native Oblique Ionogram + QP-ART Rays (D = %.2f km)', cfg.D_km), 'FontWeight', 'bold');
    legend(ax1, 'Location', 'northwest', 'TextColor', 'w', 'Color', [0.15 0.15 0.15], 'FontSize', 8.5);

    % Panel 2: Vertical Profile Comparison (QP-ART vs Manual POLAN)
    ax2 = nexttile(tl, 2);
    draw_vertical_profile_panel(ax2, rec, '2. Vertical Plasma-Frequency Profile: QP-ART vs. Manual POLAN');

    exportgraphics(fig, char(rec.fig_path), 'Resolution', cfg.png_dpi);
end

function draw_vertical_profile_panel(ax, rec, panel_title)
    r     = rec.row;
    S_ion = rec.S_ion;
    art   = rec.art_qp;

    hold(ax, 'on'); grid(ax, 'on'); box(ax, 'on');

    % Equivalent vertical virtual trace h'(f_v) from manual scaling
    if isfield(S_ion, 'real_profile') && isfield(S_ion.real_profile, 'f_virt') && ~isempty(S_ion.real_profile.f_virt)
        fv = double(S_ion.real_profile.f_virt(:));
        hv = double(S_ion.real_profile.h_virt(:));
        ok = isfinite(fv) & isfinite(hv) & (hv >= 50.0);
        if any(ok)
            plot(ax, fv(ok), hv(ok), ':', 'Color', [0.45 0.45 0.45], 'LineWidth', 1.6, ...
                 'DisplayName', 'Manual equiv. virtual h''(f_v)');
        end
    end

    % Manual POLAN real-height profile
    has_pol = isfield(S_ion, 'real_profile') && isfield(S_ion.real_profile, 'f_real_all') && ...
              ~isempty(S_ion.real_profile.f_real_all);
    if has_pol
        plot(ax, S_ion.real_profile.f_real_all, S_ion.real_profile.h_real_all, '-', ...
             'Color', [0.10 0.62 0.22], 'LineWidth', 2.4, ...
             'DisplayName', sprintf('Manual POLAN (fo=%.2f, hm=%.1f, H=%.1f)', ...
             r.foF2_polan, r.hmF2_polan, r.ScaleHt_polan));
        if isfinite(r.foF2_polan) && isfinite(r.hmF2_polan)
            plot(ax, r.foF2_polan, r.hmF2_polan, 's', 'MarkerSize', 7.5, ...
                 'MarkerEdgeColor', 'k', 'MarkerFaceColor', [0.15 0.78 0.30], 'HandleVisibility', 'off');
        end
    end

    % Fitted QP vertical profile fp(h)
    if ~isempty(art.fp_prof)
        ne_pk = 1.24e4 * (r.foF2_qp ^ 2);
        plot(ax, art.fp_prof, art.h_prof, 'm-', 'LineWidth', 2.4, ...
             'DisplayName', sprintf('QP-ART (fo=%.2f, hm=%.1f, ym=%.1f; N_m=%.2e cm^{-3})', ...
             r.foF2_qp, r.hmF2_qp, r.ymF2_qp, ne_pk));
        plot(ax, r.foF2_qp, r.hmF2_qp, 'o', 'MarkerSize', 7.5, ...
             'MarkerEdgeColor', 'k', 'MarkerFaceColor', 'y', 'HandleVisibility', 'off');
    end

    f_lim_hi = max([r.foF2_qp, r.foF2_polan, 5.0], [], 'omitnan') * 1.15;
    h_lim_hi = max([r.hmF2_qp, r.hmF2_polan, 340.0], [], 'omitnan') + 75.0;
    xlim(ax, [0, min(20.0, f_lim_hi)]);
    ylim(ax, [80, min(550, h_lim_hi)]);
    set(ax, 'FontSize', 10, 'TickDir', 'out');
    xlabel(ax, 'Plasma Frequency f_p, MHz  (N_e = 1.24\times10^4 f_p^2 cm^{-3})', 'FontWeight', 'bold');
    ylabel(ax, 'True / Virtual Height, km', 'FontWeight', 'bold');
    title(ax, panel_title, 'FontWeight', 'bold');
    legend(ax, 'Location', 'northwest', 'FontSize', 8.2);

    % Compact technical metrics box in lower-right
    txt = sprintf(['Regime: %s | Matched: %d/%d\n', ...
                   'RMSE_{R''}: %.2f km | MAE_{R''}: %.2f km\n', ...
                   'h_b: %.1f km | MOF_{fit}: %.2f MHz\n', ...
                   '\\DeltafoF2: %+.2f MHz | \\DeltahmF2: %+.1f km'], ...
                  char(r.regime), r.n_matched, r.n_total, ...
                  r.RMSE_R_km, r.MAE_R_km, r.hb_qp, r.MOF_fit, ...
                  r.dfoF2_qp_polan, r.dhmF2_qp_polan);
    text(ax, 0.97, 0.05, txt, 'Units', 'normalized', ...
         'HorizontalAlignment', 'right', 'VerticalAlignment', 'bottom', ...
         'FontSize', 8.5, 'BackgroundColor', [0.97 0.97 0.97], 'EdgeColor', [0.5 0.5 0.5], 'Margin', 4);
end

% =========================================================================
% LOCAL HELPERS
% =========================================================================
function [f_low, R_low, f_up, R_up] = extract_manual_oblique_segments(S, cfg)
    f_raw = []; R_raw = [];
    if isfield(S, 'scaled_oblique') && isstruct(S.scaled_oblique) && ...
            isfield(S.scaled_oblique, 'f_ob_mhz') && ~isempty(S.scaled_oblique.f_ob_mhz)
        f_raw = double(S.scaled_oblique.f_ob_mhz(:)');
        R_raw = double(S.scaled_oblique.R_ob_km(:)');
    end
    r_min_phys = 0.5 * cfg.D_km + 1.0;
    ok = isfinite(f_raw) & isfinite(R_raw) & (f_raw >= 0.5) & (f_raw <= 30.0) & (R_raw > r_min_phys);
    f_v = f_raw(ok);
    R_v = R_raw(ok);
    if numel(f_v) >= 2
        [~, idx_nose] = max(f_v);
        f_low = f_v(1:idx_nose);
        R_low = R_v(1:idx_nose);
        if idx_nose < numel(f_v)
            f_up = f_v(idx_nose+1:end);
            R_up = R_v(idx_nose+1:end);
        else
            f_up = []; R_up = [];
        end
    else
        f_low = f_v; R_low = R_v; f_up = []; R_up = [];
    end
end

function ut_hr = parse_ut_hours(session_id, ut_timestamp)
    n = numel(session_id);
    ut_hr = nan(n, 1);
    for k = 1:n
        tok = regexp(char(session_id(k)), '^\d{8}_(\d{2})(\d{2})(\d{2})', 'tokens', 'once');
        if ~isempty(tok)
            ut_hr(k) = str2double(tok{1}) + str2double(tok{2})/60 + str2double(tok{3})/3600;
        else
            tok2 = regexp(char(ut_timestamp(k)), '(\d{2}):(\d{2}):(\d{2})', 'tokens', 'once');
            if ~isempty(tok2)
                ut_hr(k) = str2double(tok2{1}) + str2double(tok2{2})/60 + str2double(tok2{3})/3600;
            end
        end
    end
end

function T_ov = build_regime_summary(T)
    regs = ["Interior"; "ym=LB"; "ym=UB"; "fo=UB"; "Stalled"];
    n_r  = numel(regs);
    Regime      = regs;
    N_raw       = zeros(n_r, 1);
    N_raw_bad   = zeros(n_r, 1);
    Med_RMSE_km = nan(n_r, 1);
    Med_dfo_MHz = nan(n_r, 1);
    Med_dhm_km  = nan(n_r, 1);

    for i = 1:n_r
        m = (T.regime == regs(i));
        N_raw(i)     = sum(m & T.source_group == "raw");
        N_raw_bad(i) = sum(m & T.source_group == "raw_bad");
        mr = m & (T.source_group == "raw");
        if any(mr)
            Med_RMSE_km(i) = median(T.RMSE_R_km(mr), 'omitnan');
            Med_dfo_MHz(i) = median(T.dfoF2_qp_polan(mr), 'omitnan');
            Med_dhm_km(i)  = median(T.dhmF2_qp_polan(mr), 'omitnan');
        end
    end
    T_ov = table(Regime, N_raw, N_raw_bad, Med_RMSE_km, Med_dfo_MHz, Med_dhm_km);
end

function safe_delete(h)
    if ~isempty(h) && isvalid(h)
        delete(h);
    end
end
