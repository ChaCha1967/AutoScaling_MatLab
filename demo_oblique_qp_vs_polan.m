function fit_res = demo_oblique_qp_vs_polan(mat_path, MOF_obs, use_auto_ridge, r_win_km, f_min_F2, D_km, save_png)
% DEMO_OBLIQUE_QP_VS_POLAN Applies direct oblique QP-ART profile fitting
% (Module 1 + Module 2) to a raw (*.mat) or processed (*_ion.mat) oblique
% ionogram and compares the recovered F2 profile against Method A + POLAN.
%
% Inputs:
%   mat_path       : Path to raw *.mat or *_ion.mat (opens dialog if empty)
%   MOF_obs        : Target MOF_F2 (MHz) to break lower-ray degeneracy:
%                    'auto' (default) -> uses max(f_ob)+0.12 MHz if O->X jump detected
%                    numeric scalar   -> locks MOF_F2 to specified value (MHz)
%                    [] or NaN        -> unconstrained fit
%   use_auto_ridge : Logical flag (default = true).
%                    true  -> extract 1F ridge directly from power matrix in r_win_km
%                    false -> use U-Net/manual scaled_oblique trace from *_ion.mat
%   r_win_km       : [R_min, R_max] search window for 1F ridge (km), default = [280, 440]
%   f_min_F2       : Minimum oblique frequency (MHz) to exclude E-layer/noise, default = 2.5
%   D_km           : Path distance in km (default = 521.95)
%   save_png       : Export 300-dpi PNG alongside input file (default = false)

    if nargin < 1 || isempty(mat_path)
        [fname, fpath] = uigetfile({'*.mat', 'Ionogram MAT Files (*.mat)'}, ...
                                   'Select Raw (*.mat) or Processed (*_ion.mat) Oblique Ionogram');
        if isequal(fname, 0)
            error('demo_oblique_qp_vs_polan:Cancelled', 'File selection cancelled.');
        end
        mat_path = fullfile(fpath, fname);
    end
    if nargin < 2,                            MOF_obs        = 'auto';     end
    if nargin < 3 || isempty(use_auto_ridge), use_auto_ridge = true;       end
    if nargin < 4 || isempty(r_win_km),       r_win_km       = [280, 440]; end
    if nargin < 5 || isempty(f_min_F2),       f_min_F2       = 2.5;        end
    if nargin < 6 || isempty(D_km),           D_km           = 521.95;     end
    if nargin < 7 || isempty(save_png),       save_png       = false;      end

    % 1. Load raw *.mat or *_ion.mat and standardize arrays
    S = load(mat_path);
    [~, base_name, ext] = fileparts(mat_path);
    src_name = [base_name, ext];

    if isfield(S, 'freq_mhz')
        freq_mhz = double(S.freq_mhz(:)');
    elseif isfield(S, 'freq')
        raw_f = double(S.freq(:)');
        if max(raw_f) > 1e4, freq_mhz = raw_f / 1e6; else, freq_mhz = raw_f; end
    else
        error('demo_oblique_qp_vs_polan:MissingFreq', 'No freq/freq_mhz field in %s.', src_name);
    end

    hght_km = double(S.hght(:));
    if isfield(S, 'pwr_cleaned')
        pwr_cleaned = double(S.pwr_cleaned);
    elseif isfield(S, 'pwr')
        pwr_cleaned = max(0.0, double(S.pwr));
    else
        error('demo_oblique_qp_vs_polan:MissingPwr', 'No pwr/pwr_cleaned field in %s.', src_name);
    end

    if size(pwr_cleaned, 1) ~= numel(hght_km) && size(pwr_cleaned, 2) == numel(hght_km)
        pwr_cleaned = pwr_cleaned.';
    end

    is_half_path = true;
    if isfield(S, 'config') && isfield(S.config, 'is_half_path')
        is_half_path = logical(S.config.is_half_path);
    end

    % Parse UT timestamp
    if isfield(S, 'ut_timestamp')
        ut_str = S.ut_timestamp;
    else
        tok = regexp(base_name, '(\d{4})(\d{2})(\d{2})_(\d{2})(\d{2})(\d{2})', 'tokens', 'once');
        if ~isempty(tok)
            ut_str = sprintf('%s-%s-%s %s:%s:%s UT', tok{1}, tok{2}, tok{3}, tok{4}, tok{5}, tok{6});
        else
            ut_str = base_name;
        end
    end

    % 2. Obtain 1F oblique trace (Auto 1F Ridge vs U-Net/Manual trace)
    ox_cut = false;
    if use_auto_ridge || ~isfield(S, 'scaled_oblique') || isempty(S.scaled_oblique.f_ob_mhz)
        [f_ob, R_ob, ox_cut] = extract_1f_ridge(freq_mhz, hght_km, pwr_cleaned, r_win_km, f_min_F2);
        trace_label = sprintf('Auto 1F ridge [%g-%g km]', r_win_km(1), r_win_km(2));
    else
        f_ob_all    = double(S.scaled_oblique.f_ob_mhz(:)');
        R_ob_all    = double(S.scaled_oblique.R_ob_km(:)');
        keep        = (f_ob_all >= f_min_F2);
        f_ob        = f_ob_all(keep);
        R_ob        = R_ob_all(keep);
        trace_label = 'Scaled oblique trace (*_ion.mat)';
    end

    if numel(f_ob) < 4
        error('demo_oblique_qp_vs_polan:TooFewPoints', ...
              'Only %d trace points extracted (need >= 4). Try adjusting r_win_km or f_min_F2.', numel(f_ob));
    end

    % Resolve MOF_obs constraint
    mof_val = [];
    mof_note = 'free';
    if ischar(MOF_obs) || isstring(MOF_obs)
        if strcmpi(MOF_obs, 'auto') && ox_cut
            mof_val  = max(f_ob) + 0.12;
            mof_note = sprintf('auto=%.2f MHz (O->X cut)', mof_val);
        end
    elseif isnumeric(MOF_obs) && ~isempty(MOF_obs) && ~isnan(MOF_obs)
        mof_val  = double(MOF_obs(1));
        mof_note = sprintf('locked=%.2f MHz', mof_val);
    end

    % 3. Run direct oblique QP-ART fitting
    fit_res = fit_qp_profile_to_oblique(f_ob, R_ob, D_km, is_half_path, [], mof_val);

    % 4. Extract Method A + POLAN reference (if available in *_ion.mat)
    has_polan = isfield(S, 'real_profile') && ~isempty(S.real_profile.foF2) && ~isnan(S.real_profile.foF2);
    pol_foF2 = NaN; pol_hmF2 = NaN; pol_SH = NaN;
    if has_polan
        pol_foF2 = S.real_profile.foF2;
        pol_hmF2 = S.real_profile.hmF2;
        pol_SH   = S.real_profile.H_scale;
    end

    % 5. Console comparison summary
    fprintf('======================================================================\n');
    fprintf('  REAL OBLIQUE IONOGRAM: QP-ART (%s)\n', trace_label);
    fprintf('  File / UT : %s (%s) | MOF_obs: %s\n', src_name, ut_str, mof_note);
    fprintf('======================================================================\n');
    fprintf('  QP-ART Fit (%.2f s, %d iter) : RMSE = %.2f km | MAE = %.2f km (%d/%d pts)\n', ...
            fit_res.elapsed_sec, fit_res.iterations, fit_res.rmse_km, fit_res.mae_km, ...
            fit_res.n_matched, fit_res.n_total);
    fprintf('  --------------------------------------------------------------------\n');
    fprintf('  Parameter   |   QP-ART (Direct)  |  Method A + POLAN  |    Diff\n');
    fprintf('  --------------------------------------------------------------------\n');
    fprintf('  foF2 (MHz)  |      %7.3f       |      %7.3f       |  %+7.3f\n', ...
            fit_res.foF2, pol_foF2, fit_res.foF2 - pol_foF2);
    fprintf('  hmF2 (km)   |      %7.1f       |      %7.1f       |  %+7.1f\n', ...
            fit_res.hmF2, pol_hmF2, fit_res.hmF2 - pol_hmF2);
    fprintf('  ymF2/SH(km) |  ymF2 = %5.1f km   |   SH = %5.1f km    |  (ym~2*SH)\n', ...
            fit_res.ymF2, pol_SH);
    fprintf('  MOF_F2(MHz) |      %7.3f       |   obs max = %.3f  |\n', ...
            fit_res.art_fit.MOF_F2, max(f_ob));
    fprintf('======================================================================\n');

    % 6. Publication-ready 1x2 Diagnostic Figure
    fig = figure('Name', sprintf('QP-ART vs POLAN: %s', src_name), ...
                 'Color', 'w', 'Position', [120, 140, 1220, 500]);
    tl = tiledlayout(fig, 1, 2, 'TileSpacing', 'compact', 'Padding', 'compact');
    title(tl, sprintf('Blissville–Newton (D = %.1f km) | %s', D_km, ut_str), ...
          'FontSize', 12, 'FontWeight', 'bold');

    % Panel 1: Native Oblique Ionogram + Extracted 1F Trace + QP-ART Overlay
    ax1 = nexttile(tl, 1);
    [F_OB, H_OB] = meshgrid(freq_mhz, hght_km);
    h_img = pcolor(ax1, F_OB, H_OB, pwr_cleaned);
    set(h_img, 'EdgeColor', 'none', 'HandleVisibility', 'off');
    hold(ax1, 'on');

    if use_auto_ridge
        yline(ax1, r_win_km(1), 'w:', 'LineWidth', 1.0, 'HandleVisibility', 'off');
        yline(ax1, r_win_km(2), 'w:', 'LineWidth', 1.0, 'HandleVisibility', 'off');
    end

    plot(ax1, f_ob, R_ob, 'wo', 'MarkerSize', 4.5, 'MarkerFaceColor', 'y', ...
         'DisplayName', trace_label);
    plot(ax1, fit_res.art_fit.f_low, fit_res.art_fit.p_low, 'w-', 'LineWidth', 3.0, 'HandleVisibility', 'off');
    plot(ax1, fit_res.art_fit.f_low, fit_res.art_fit.p_low, 'm-', 'LineWidth', 1.8, ...
         'DisplayName', sprintf('QP-ART lower ray (RMSE=%.1f km)', fit_res.rmse_km));
    if ~isempty(fit_res.art_fit.f_high)
        plot(ax1, fit_res.art_fit.f_high, fit_res.art_fit.p_high, 'w--', 'LineWidth', 2.2, 'HandleVisibility', 'off');
        plot(ax1, fit_res.art_fit.f_high, fit_res.art_fit.p_high, 'c--', 'LineWidth', 1.4, ...
             'DisplayName', 'QP-ART upper (Pedersen) ray');
    end
    plot(ax1, fit_res.art_fit.MOF_F2, fit_res.art_fit.p_at_MOF, 'kp', 'MarkerSize', 10, ...
         'MarkerFaceColor', 'r', 'DisplayName', sprintf('MOF_{F2} = %.2f MHz (%s)', fit_res.art_fit.MOF_F2, mof_note));

    set(ax1, 'XScale', 'log', 'YDir', 'normal', 'TickDir', 'out', 'Layer', 'top', 'Box', 'on', 'FontSize', 10);
    xlim(ax1, [min(freq_mhz), max(freq_mhz)]);
    ylim(ax1, [min(hght_km), min(max(hght_km), 750)]);
    f_ticks = [1, 1.5, 2, 3, 4, 5, 7, 10, 15, 20];
    f_ticks = f_ticks(f_ticks >= min(freq_mhz) & f_ticks <= max(freq_mhz));
    xticks(ax1, f_ticks); xticklabels(ax1, arrayfun(@(x) sprintf('%g', x), f_ticks, 'UniformOutput', false));
    colormap(ax1, jet(256)); clim(ax1, [0, 30]); colorbar(ax1); grid(ax1, 'on');
    xlabel(ax1, 'Oblique Frequency f_{ob}, MHz', 'FontWeight', 'bold');
    ylabel(ax1, 'Apparent Half-Path R'' = P''/2, km', 'FontWeight', 'bold');
    title(ax1, '1. Native Oblique Ionogram + QP-ART Ray Tracing', 'FontWeight', 'bold');
    legend(ax1, 'Location', 'northwest', 'TextColor', 'w', 'Color', [0.15 0.15 0.15]);

    % Panel 2: Vertical Profile Comparison
    ax2 = nexttile(tl, 2);
    hold(ax2, 'on'); grid(ax2, 'on'); box(ax2, 'on');
    plot(ax2, fit_res.art_fit.fp_prof, fit_res.art_fit.h_prof, 'm-', 'LineWidth', 2.4, ...
         'DisplayName', sprintf('QP-ART (foF2=%.2f MHz, hmF2=%.0f km, ym=%.0f km)', ...
                                fit_res.foF2, fit_res.hmF2, fit_res.ymF2));
    plot(ax2, fit_res.foF2, fit_res.hmF2, 'mo', 'MarkerSize', 8, 'MarkerFaceColor', 'y', 'HandleVisibility', 'off');

    if has_polan && ~isempty(S.real_profile.f_real_all)
        plot(ax2, S.real_profile.f_real_all, S.real_profile.h_real_all, 'g-', 'LineWidth', 2.2, ...
             'DisplayName', sprintf('Method A + POLAN (foF2=%.2f MHz, hmF2=%.0f km)', pol_foF2, pol_hmF2));
        plot(ax2, pol_foF2, pol_hmF2, 'gs', 'MarkerSize', 8, 'MarkerFaceColor', 'g', 'HandleVisibility', 'off');
    end
    if isfield(S, 'eff_vertical') && ~isempty(S.eff_vertical.f_vert_mhz) && ~use_auto_ridge
        plot(ax2, S.eff_vertical.f_vert_mhz, S.eff_vertical.h_vert_km, 'k:', 'LineWidth', 1.5, ...
             'DisplayName', 'Equiv. Vertical h''(f_v)');
    end

    set(ax2, 'FontSize', 10, 'TickDir', 'out');
    xlim(ax2, [0, max([fit_res.foF2, pol_foF2, 5], [], 'omitnan') * 1.15]);
    ylim(ax2, [80, max([fit_res.hmF2, pol_hmF2, 350], [], 'omitnan') + 80]);
    xlabel(ax2, 'Plasma Frequency f_p, MHz', 'FontWeight', 'bold');
    ylabel(ax2, 'Height, km', 'FontWeight', 'bold');
    title(ax2, '2. Vertical Profile: Direct QP-ART vs Method A + POLAN', 'FontWeight', 'bold');
    legend(ax2, 'Location', 'northwest');

    if save_png
        [out_dir, out_name, ~] = fileparts(mat_path);
        png_path = fullfile(out_dir, sprintf('%s_qp_vs_polan.png', out_name));
        exportgraphics(fig, png_path, 'Resolution', 300);
        fprintf('[SAVED] %s\n', png_path);
    end
end

% =========================================================================
% AUTOMATIC 1F RIDGE EXTRACTOR IN APPARENT HALF-PATH WINDOW [R_min, R_max]
% =========================================================================
function [f_ridge, r_ridge, ox_cut] = extract_1f_ridge(freq_mhz, hght_km, pwr_cleaned, r_win_km, f_min_F2)
    h_idx = find(hght_km >= r_win_km(1) & hght_km <= r_win_km(2));
    f_idx = find(freq_mhz >= f_min_F2);

    f_raw = [];
    r_raw = [];
    ox_cut = false;

    for k = 1:numel(f_idx)
        c = f_idx(k);
        col_win = pwr_cleaned(h_idx, c);
        med_win = median(col_win);
        [pk_val, pk_loc] = max(col_win);

        % Require strong peak above local window background (rejects vertical RFI stripes)
        if pk_val >= 8.0 && (pk_val - med_win) >= 6.0
            f_raw(end+1) = freq_mhz(c);             %#ok<AGROW>
            r_raw(end+1) = hght_km(h_idx(pk_loc));  %#ok<AGROW>
        end
    end

    if numel(f_raw) < 4
        f_ridge = f_raw;
        r_ridge = r_raw;
        return;
    end

    % Reject isolated height outliers using a 5-point moving median
    r_med = movmedian(r_raw, min(5, numel(r_raw)));
    keep  = abs(r_raw - r_med) <= 18.0;
    f_raw = f_raw(keep);
    r_raw = r_raw(keep);

    % Keep the longest contiguous frequency segment (break on gaps > 0.8 MHz)
    if numel(f_raw) >= 4
        breaks = [0, find(diff(f_raw) > 0.8), numel(f_raw)];
        best_len = 0; best_a = 1; best_b = numel(f_raw);
        for b = 1:numel(breaks)-1
            seg_len = breaks(b+1) - breaks(b);
            if seg_len > best_len
                best_len = seg_len;
                best_a   = breaks(b) + 1;
                best_b   = breaks(b+1);
            end
        end
        f_ridge = f_raw(best_a:best_b);
        r_ridge = r_raw(best_a:best_b);
    else
        f_ridge = f_raw;
        r_ridge = r_raw;
    end

    % Cut off O-to-X mode jump: stop if R'(f) suddenly drops > 4.5 km
    if numel(r_ridge) >= 5
        dr = diff(r_ridge);
        jump_idx = find(dr < -4.5, 1, 'first');
        if ~isempty(jump_idx) && jump_idx >= 4
            f_ridge = f_ridge(1:jump_idx);
            r_ridge = r_ridge(1:jump_idx);
            ox_cut  = true;
        end
    end
end