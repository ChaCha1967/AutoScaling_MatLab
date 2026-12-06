function val_res = run_qp_synthetic_validation(do_plot)
% RUN_QP_SYNTHETIC_VALIDATION Multi-case synthetic forward ray-tracing and
% inverse QP-ART profile-fitting verification for the Blissville, NB -
% Newton, MA oblique link (D = 521.95 km, R_E = 6371.2 km, R' = P'/2).
%
% Usage:
%   val_res = run_qp_synthetic_validation()        % headless console report
%   val_res = run_qp_synthetic_validation(true)    % also opens 3x2 figure
%
% Evaluates 3 distinct single-layer QP F2 regimes under both unconstrained
% (MOF_obs = []) and MOF-constrained (MOF_obs = MOF_true) fitting, checking
% parameter recovery accuracy, trace RMSE_R', solver effort, and monotonic
% cost reduction over Nelder-Mead iterations.

    if nargin < 1 || isempty(do_plot)
        do_plot = false;
    end

    D_km         = 521.95;
    R_E          = 6371.2;
    is_half_path = true;

    cases = { ...
        'Case 1 (Moderate)',          [6.0, 280.0, 80.0]; ...
        'Case 2 (Low foF2/High F2)',  [4.5, 330.0, 90.0]; ...
        'Case 3 (High foF2/Thin F2)', [8.5, 240.0, 55.0]  ...
    };

    n_cases = size(cases, 1);
    modes   = {'free', 'mof'};

    fprintf('====================================================================================================================\n');
    fprintf('  QP-ART MULTI-CASE SYNTHETIC VALIDATION | Blissville-Newton (D = %.2f km, R_E = %.1f km, is_half_path = %d)\n', ...
            D_km, R_E, is_half_path);
    fprintf('====================================================================================================================\n');

    val_res = repmat(struct( ...
        'name', '', 'mode', '', 'true_p', [], 'MOF_true', NaN, 'n_low', 0, 'n_high', 0, ...
        'p0', [], 'fit_p', [], 'MOF_fit', NaN, ...
        'abs_dfo', NaN, 'abs_dhm', NaN, 'abs_dym', NaN, ...
        'rmse_km', NaN, 'mae_km', NaN, 'n_matched', 0, 'n_total', 0, ...
        'exitflag', 0, 'iterations', 0, 'funcCount', 0, 'elapsed_sec', NaN, ...
        'J_init', NaN, 'J_final', NaN, 'cost_decreased', false, 'monotonic_noninc', false, ...
        'art_true', [], 'fit_res', []), 1, n_cases * numel(modes));

    idx = 0;
    for c = 1:n_cases
        cname  = cases{c, 1};
        true_p = cases{c, 2};
        fo_t = true_p(1); hm_t = true_p(2); ym_t = true_p(3);

        % 1. Forward ray tracing (default auto frequency grid)
        art_true = qp_art_oblique(fo_t, hm_t, ym_t, D_km, [], is_half_path, R_E);

        fprintf('\n[%s] True: foF2=%.2f MHz, hmF2=%.1f km, ymF2=%.1f km | Forward: n_low=%d, n_high=%d, f_low=[%.2f, %.2f] MHz, MOF=%.4f MHz\n', ...
                cname, fo_t, hm_t, ym_t, numel(art_true.f_low), numel(art_true.f_high), ...
                min(art_true.f_low), max(art_true.f_low), art_true.MOF_F2);

        for m = 1:numel(modes)
            idx = idx + 1;
            mode_str = modes{m};
            if strcmp(mode_str, 'free')
                mof_arg = [];
            else
                mof_arg = art_true.MOF_F2;
            end

            % 2. Inverse QP-ART fitting
            fit_res = fit_qp_profile_to_oblique(art_true.f_low, art_true.p_low, ...
                                                D_km, is_half_path, [], mof_arg);

            hist_cost = fit_res.history.cost;
            if ~isempty(hist_cost)
                J_init = hist_cost(1);
                J_final = hist_cost(end);
                cost_dec = (J_final < J_init);
                mono_ok  = all(diff(hist_cost) <= 1e-12);
            else
                J_init = NaN; J_final = fit_res.cost;
                cost_dec = false; mono_ok = false;
            end

            abs_dfo = abs(fit_res.foF2 - fo_t);
            abs_dhm = abs(fit_res.hmF2 - hm_t);
            abs_dym = abs(fit_res.ymF2 - ym_t);

            val_res(idx).name             = cname;
            val_res(idx).mode             = mode_str;
            val_res(idx).true_p           = true_p;
            val_res(idx).MOF_true         = art_true.MOF_F2;
            val_res(idx).n_low            = numel(art_true.f_low);
            val_res(idx).n_high           = numel(art_true.f_high);
            val_res(idx).p0               = fit_res.p0;
            val_res(idx).fit_p            = [fit_res.foF2, fit_res.hmF2, fit_res.ymF2];
            val_res(idx).MOF_fit          = fit_res.art_fit.MOF_F2;
            val_res(idx).abs_dfo          = abs_dfo;
            val_res(idx).abs_dhm          = abs_dhm;
            val_res(idx).abs_dym          = abs_dym;
            val_res(idx).rmse_km          = fit_res.rmse_km;
            val_res(idx).mae_km           = fit_res.mae_km;
            val_res(idx).n_matched        = fit_res.n_matched;
            val_res(idx).n_total          = fit_res.n_total;
            val_res(idx).exitflag         = fit_res.exitflag;
            val_res(idx).iterations       = fit_res.iterations;
            val_res(idx).funcCount        = fit_res.funcCount;
            val_res(idx).elapsed_sec      = fit_res.elapsed_sec;
            val_res(idx).J_init           = J_init;
            val_res(idx).J_final          = J_final;
            val_res(idx).cost_decreased   = cost_dec;
            val_res(idx).monotonic_noninc = mono_ok;
            val_res(idx).art_true         = art_true;
            val_res(idx).fit_res          = fit_res;

            fprintf('  Mode %-4s | p0=[%.3f, %.1f, %.1f] -> fit=[%.4f, %.3f, %.3f] | |err|=[%.4f MHz, %.3f km, %.3f km] | RMSE=%.4f km (%d/%d) | iter=%d feval=%d (%.2fs) | J: %.3e -> %.3e (dec=%d, mono=%d)\n', ...
                    mode_str, fit_res.p0(1), fit_res.p0(2), fit_res.p0(3), ...
                    fit_res.foF2, fit_res.hmF2, fit_res.ymF2, ...
                    abs_dfo, abs_dhm, abs_dym, ...
                    fit_res.rmse_km, fit_res.n_matched, fit_res.n_total, ...
                    fit_res.iterations, fit_res.funcCount, fit_res.elapsed_sec, ...
                    J_init, J_final, cost_dec, mono_ok);
        end
    end

    % Compact summary table
    fprintf('\n--------------------------------------------------------------------------------------------------------------------\n');
    fprintf('%-26s | %-4s | %8s | %8s | %8s | %8s | %5s | %5s | %9s -> %-9s | %s\n', ...
            'Case', 'Mode', '|dfoF2|', '|dhmF2|', '|dymF2|', 'RMSE_R''', 'Iter', 'Feval', 'J_init', 'J_final', 'Mono');
    fprintf('--------------------------------------------------------------------------------------------------------------------\n');
    for k = 1:numel(val_res)
        r = val_res(k);
        fprintf('%-26s | %-4s | %8.4f | %8.3f | %8.3f | %8.4f | %5d | %5d | %9.2e -> %-9.2e | %d\n', ...
                r.name, r.mode, r.abs_dfo, r.abs_dhm, r.abs_dym, r.rmse_km, ...
                r.iterations, r.funcCount, r.J_init, r.J_final, r.monotonic_noninc);
    end
    fprintf('--------------------------------------------------------------------------------------------------------------------\n');

    if do_plot
        fig = figure('Name', 'QP-ART Multi-Case Synthetic Validation', ...
                     'Color', 'w', 'Position', [100, 60, 1200, 820]);
        tl = tiledlayout(fig, n_cases, 2, 'TileSpacing', 'compact', 'Padding', 'compact');
        title(tl, sprintf('QP-ART Synthetic Validation | Blissville-Newton (D = %.2f km)', D_km), ...
              'FontSize', 12, 'FontWeight', 'bold');

        for c = 1:n_cases
            r_free = val_res(2*c - 1);
            r_mof  = val_res(2*c);

            ax1 = nexttile(tl, 2*c - 1);
            hold(ax1, 'on'); grid(ax1, 'on'); box(ax1, 'on');
            plot(ax1, r_free.art_true.f_low, r_free.art_true.p_low, 'ko', ...
                 'MarkerFaceColor', 'y', 'MarkerSize', 4.5, 'DisplayName', 'Synthetic truth');
            plot(ax1, r_free.fit_res.art_fit.f_low, r_free.fit_res.art_fit.p_low, 'b-', ...
                 'LineWidth', 1.8, 'DisplayName', sprintf('Free fit (RMSE=%.4f km)', r_free.rmse_km));
            plot(ax1, r_mof.fit_res.art_fit.f_low, r_mof.fit_res.art_fit.p_low, 'r--', ...
                 'LineWidth', 1.5, 'DisplayName', sprintf('MOF fit (RMSE=%.4f km)', r_mof.rmse_km));
            xlabel(ax1, 'f_{ob}, MHz'); ylabel(ax1, 'R'', km');
            title(ax1, sprintf('%s [%.1f, %.0f, %.0f]', r_free.name, r_free.true_p));
            legend(ax1, 'Location', 'northwest');

            ax2 = nexttile(tl, 2*c);
            semilogy(ax2, r_free.fit_res.history.iter, max(r_free.fit_res.history.cost, 1e-12), 'b-', ...
                     'LineWidth', 1.8, 'DisplayName', 'Free (MOF\_obs=[])');
            hold(ax2, 'on'); grid(ax2, 'on'); box(ax2, 'on');
            semilogy(ax2, r_mof.fit_res.history.iter, max(r_mof.fit_res.history.cost, 1e-12), 'r--', ...
                     'LineWidth', 1.8, 'DisplayName', 'MOF-constrained');
            xlabel(ax2, 'Iteration'); ylabel(ax2, 'Cost J');
            title(ax2, sprintf('%s: Cost Convergence', r_free.name));
            legend(ax2, 'Location', 'northeast');
        end
    end
end
