function cadi_interactive_oblique_scaler(root_data_dir, save_png)
% CADI_INTERACTIVE_OBLIQUE_SCALER (Step 5 - Smart Resume, Gaps & Full Save)
% Interactive GUI for manual scaling of Equivalent Vertical Ionograms.
% Features: Tensor View, Smart Resume, Spacebar for Gaps, Oblique Trace & PNG saving.
%
% Inputs:
%   root_data_dir : Optional root directory of raw oblique *.mat files (dialog if empty).
%   save_png      : Optional logical flag (default = true). When true, saves a 150-DPI
%                   <base>_ion.png screenshot of the finalized 4-panel figure alongside
%                   <base>_ion.mat whenever saving via Right/Left Arrow.

    % =====================================================================
    % 1. INITIALIZATION & FILE DISCOVERY (SMART RESUME)
    % =====================================================================
    if nargin < 1 || isempty(root_data_dir)
        root_data_dir = uigetdir(pwd, 'Select Root Data Folder (Matlab_data)');
        if isequal(root_data_dir, 0)
            disp('Cancelled by user.');
            return;
        end
    end
    if nargin < 2 || isempty(save_png)
        save_png = true;
    else
        save_png = logical(save_png);
    end

    all_mat = dir(fullfile(root_data_dir, '**', '*.mat'));
    is_excluded = endsWith({all_mat.name}, {'_ion.mat', '_pol.mat'}, 'IgnoreCase', true) | ...
                  startsWith({all_mat.name}, 'cadi_unet_', 'IgnoreCase', true);
    valid_mat = all_mat(~is_excluded);
    
    if isempty(valid_mat)
        error('No raw oblique *.mat files found in the selected directory.');
    end
    
    file_names = {valid_mat.name};
    [~, sort_idx] = sort(file_names);
    valid_mat = valid_mat(sort_idx);
    
    num_files = numel(valid_mat);
    
    % Smart Resume: Find the first file that does NOT have an _ion.mat
    start_idx = 1;
    for i = 1:num_files
        [~, bname, ~] = fileparts(valid_mat(i).name);
        if ~exist(fullfile(valid_mat(i).folder, sprintf('%s_ion.mat', bname)), 'file')
            start_idx = i;
            break;
        end
    end
    current_file_idx = start_idx;
    fprintf('Smart Resume: Starting at file %d/%d | Save PNG: %d\n', current_file_idx, num_files, save_png);

    % =====================================================================
    % 2. SHARED GLOBALS & CONSTANTS
    % =====================================================================
    D_km = 520.0; R_E = 6371.2; mode_str = 'spherical'; k_corr = 1.08; is_half_path = true;
    polan_params = [1.43, 70.5, 0.0, 0.0, 10.0, -10];
    clim_range_db = [0, 30];
    clim_range_tensor = [0, 1];
    pool_params = [4, 2, 1.0]; % [win_h, win_f, alpha]

    f_grid_cadi = get_standard_cadi_f_grid();
    h_grid_cadi = (0 : 3 : 573)';

    % Data state
    base_name = ''; target_folder = ''; ut_time_str = '';
    raw_freq = []; raw_hght = []; pwr_cleaned = [];
    img_vert_raw = []; X_tensor_1ch = []; X_norm_2d = [];
    
    % GUI state
    f_clicks = []; h_clicks = []; 
    is_finalized = false;
    is_empty_finalized = false;
    polan_profile = [];
    mask_radius = 2;
    Y_mask_current = false(length(h_grid_cadi), length(f_grid_cadi));

    % Graphics Handles
    fig = []; ax1 = []; ax2 = []; ax3 = []; ax4 = [];
    h_scatter_vert = []; h_spline_vert  = []; h_polan_vert = [];
    h_scatter_ob   = []; h_spline_ob    = [];
    h_spline_ax1   = []; 
    h_contour_ax1  = []; h_contour_ax4  = [];
    h_pcolor_ax2   = [];

    % =====================================================================
    % 3. BUILD FIGURE
    % =====================================================================
    build_gui();
    load_file(current_file_idx);

    % =====================================================================
    % 4. CORE LOGIC FUNCTIONS
    % =====================================================================
    
    function load_file(idx)
        target_file = fullfile(valid_mat(idx).folder, valid_mat(idx).name);
        [target_folder, base_name, ~] = fileparts(target_file);
        fprintf('\n----------------------------------------------------\n');
        fprintf('Loading File %d/%d: %s\n', idx, num_files, base_name);

        % Reset States
        f_clicks = []; h_clicks = [];
        is_finalized = false; is_empty_finalized = false;
        polan_profile = []; mask_radius = 2;
        Y_mask_current = false(length(h_grid_cadi), length(f_grid_cadi));

        % Load Raw Data
        raw_data = load(target_file);
        raw_freq = double(raw_data.freq(:)');
        if max(raw_freq) > 1e4, raw_freq = raw_freq / 1e6; end
        raw_hght = double(raw_data.hght(:));
        pwr_raw = double(raw_data.pwr);
        if size(pwr_raw, 1) == numel(raw_freq), pwr_raw = pwr_raw.'; end
        pwr_cleaned = max(0.0, pwr_raw);

        tok = regexp(base_name, '(\d{4})(\d{2})(\d{2})_(\d{2})(\d{2})(\d{2})', 'tokens', 'once');
        if ~isempty(tok)
            ut_time_str = sprintf('%s-%s-%s %s:%s:%s UT', tok{1}, tok{2}, tok{3}, tok{4}, tok{5}, tok{6});
        else
            ut_time_str = base_name;
        end

        % Warp to Vertical
        img_vert_raw = cadi_warp_oblique_core(pwr_cleaned, raw_freq, raw_hght, f_grid_cadi, h_grid_cadi, D_km, mode_str, k_corr, is_half_path);
        
        % Generate Broadened Tensor
        win_h = round(pool_params(1)); win_f = round(pool_params(2)); alpha = pool_params(3);
        img_vert_max = img_vert_raw;
        if win_h > 1, img_vert_max = movmax(img_vert_max, win_h, 1); end
        if win_f > 1, img_vert_max = movmax(img_vert_max, win_f, 2); end
        img_vert_enh = (1 - alpha) * img_vert_raw + alpha * img_vert_max;
        
        X_norm_2d = min(1.0, max(0.0, img_vert_enh / clim_range_db(2)));
        X_tensor_1ch = single(reshape(X_norm_2d, [numel(h_grid_cadi), numel(f_grid_cadi), 1, 1]));

        % Check for existing _ion.mat
        out_filepath = fullfile(target_folder, sprintf('%s_ion.mat', base_name));
        if exist(out_filepath, 'file')
            saved_data = load(out_filepath);
            if isfield(saved_data, 'manual_f_clicks') && isfield(saved_data, 'manual_h_clicks')
                f_clicks = saved_data.manual_f_clicks;
                h_clicks = saved_data.manual_h_clicks;
            elseif isfield(saved_data, 'eff_vertical') && ~isempty(saved_data.eff_vertical.f_vert_mhz) && ~isnan(saved_data.eff_vertical.f_vert_mhz(1))
                fv = saved_data.eff_vertical.f_vert_mhz;
                hv = saved_data.eff_vertical.h_vert_km;
                idx_samp = round(linspace(1, length(fv), min(10, length(fv))));
                f_clicks = fv(idx_samp);
                h_clicks = hv(idx_samp);
            end
            
            if isfield(saved_data, 'config') && isfield(saved_data.config, 'mask_radius')
                mask_radius = saved_data.config.mask_radius;
            end
            
            if isfield(saved_data, 'real_profile') && isfield(saved_data.real_profile, 'f_real_all')
                polan_profile = saved_data.real_profile;
            end
            
            is_finalized = true;
            if isempty(f_clicks)
                is_empty_finalized = true;
                fprintf(' -> Loaded EXISTING annotation: EMPTY.\n');
            else
                is_empty_finalized = false;
                fprintf(' -> Loaded EXISTING annotation with Trace.\n');
            end
        else
            fprintf(' -> NO existing annotation. Ready for scaling.\n');
        end

        % Redraw background plots
        [F_OB, H_OB] = meshgrid(raw_freq, raw_hght);
        [F_CADI, H_CADI] = meshgrid(f_grid_cadi, h_grid_cadi);

        cla(ax1); pcolor(ax1, F_CADI, H_CADI, X_norm_2d); shading(ax1, 'flat'); format_axes(ax1, f_grid_cadi, h_grid_cadi, clim_range_tensor);
        title(ax1, sprintf('1. Tensor View [0, 1] (Pool: %d, %d)', win_h, win_f));
        h_spline_ax1 = plot(ax1, NaN, NaN, 'w-', 'LineWidth', 1.5, 'HandleVisibility', 'off');

        cla(ax2); h_pcolor_ax2 = pcolor(ax2, F_CADI, H_CADI, zeros(size(X_norm_2d))); shading(ax2, 'flat'); format_axes(ax2, f_grid_cadi, h_grid_cadi, clim_range_tensor);
        title(ax2, '2. Masked Tensor (Waiting for Enter...)');

        cla(ax3); pcolor(ax3, F_OB, H_OB, pwr_cleaned); shading(ax3, 'flat'); format_axes(ax3, raw_freq, raw_hght, clim_range_db);
        xlabel(ax3, 'Oblique Frequency, MHz'); ylabel(ax3, 'Slant Distance R'', km');
        title(ax3, '3. Native Oblique + Mapped Trace');
        h_scatter_ob = scatter(ax3, [], [], 30, 'y', 'filled', 'MarkerEdgeColor', 'k', 'HandleVisibility', 'off');
        h_spline_ob  = plot(ax3, NaN, NaN, 'k--', 'LineWidth', 2.0, 'HandleVisibility', 'off');

        cla(ax4); pcolor(ax4, F_CADI, H_CADI, img_vert_raw); shading(ax4, 'flat'); format_axes(ax4, f_grid_cadi, h_grid_cadi, clim_range_db);
        xlabel(ax4, 'Equivalent Vertical / Plasma Frequency, MHz'); ylabel(ax4, 'Height, km');
        h_scatter_vert = scatter(ax4, [], [], 40, 'y', 'filled', 'MarkerEdgeColor', 'k', 'HandleVisibility', 'off');
        h_spline_vert  = plot(ax4, NaN, NaN, 'k-', 'LineWidth', 2.0, 'HandleVisibility', 'off');
        h_polan_vert   = plot(ax4, NaN, NaN, 'Color', [0.4 1 0.4], 'LineWidth', 2.5, 'HandleVisibility', 'off');
        
        display_name = strrep(base_name, '_', ' '); % Заменяем подчеркивание на пробел для красоты
        sgtitle(fig, sprintf('File %d/%d | %s', idx, num_files, display_name), 'FontSize', 12, 'FontWeight', 'bold');

        update_visuals();
    end

    function save_current_file()
        out_filepath = fullfile(target_folder, sprintf('%s_ion.mat', base_name));
        
        ion_data = struct();
        ion_data.source_file     = [base_name, '.mat'];
        ion_data.ut_timestamp    = ut_time_str;
        ion_data.processing_date = char(datetime('now', 'Format', 'yyyy-MM-dd HH:mm:ss'));

        % Native oblique axes & cleaned power (for direct QP-ART overlay / demo_oblique_qp_vs_polan)
        ion_data.freq_mhz    = raw_freq;
        ion_data.hght        = raw_hght(:)';
        ion_data.pwr_cleaned = pwr_cleaned;

        % Standard CADI vertical grid, 1-ch U-Net tensor, and manual mask
        ion_data.f_grid_cadi  = f_grid_cadi;
        ion_data.h_grid_cadi  = h_grid_cadi;
        ion_data.X_tensor_1ch = X_tensor_1ch;
        ion_data.unet_mask    = Y_mask_current;

        % Raw snapped manual clicks (preserving NaN segment gaps)
        ion_data.manual_f_clicks = f_clicks;
        ion_data.manual_h_clicks = h_clicks;

        % Full geometry, preprocessing, mask, and POLAN configuration
        ion_data.config = struct( ...
            'method',        'Manual Interactive Scaling (Equivalent Vertical CADI Grid)', ...
            'mask_radius',   mask_radius, ...
            'pool_params',   pool_params, ...
            'clim_range_db', clim_range_db, ...
            'D_km',          D_km, ...
            'R_E',           R_E, ...
            'mode_str',      mode_str, ...
            'k_corr',        k_corr, ...
            'is_half_path',  is_half_path, ...
            'polan_params',  polan_params, ...
            'save_png',      save_png);

        if is_empty_finalized
            ion_data.eff_vertical = struct( ...
                'f_vert_mhz',   NaN, ...
                'h_vert_km',    NaN, ...
                'phi0_deg',     NaN, ...
                'img_vert_raw', img_vert_raw);

            ion_data.scaled_oblique = struct( ...
                'f_ob_mhz',         [], ...
                'R_ob_km',          [], ...
                'phi0_deg',         [], ...
                'f_ob_clicks_mhz',  [], ...
                'R_ob_clicks_km',   [], ...
                'phi0_clicks_deg',  [], ...
                'f_ob_cadi_mhz',    [], ...
                'R_ob_cadi_km',     [], ...
                'phi0_cadi_deg',    [], ...
                'f_ob_seg_mhz',     [], ...
                'R_ob_seg_km',      [], ...
                'MOF_oblique_MHz',  NaN, ...
                'R_min_oblique_km', NaN);

            ion_data.real_profile = struct( ...
                'foF2', NaN, 'hmF2', NaN, 'H_scale', NaN, 'TEC', NaN, ...
                'status', 'EMPTY', 'f_virt', [], 'h_virt', [], ...
                'f_real', [], 'h_real', [], 'f_real_all', [], 'h_real_all', []);

            ion_data.scaled_params = build_manual_scaled_params( ...
                true, [], [], [], [], ion_data.real_profile);

            fprintf(' -> Saved EMPTY profile to %s_ion.mat\n', base_name);
        else
            % 1. Dense continuous equivalent vertical trace (NaNs removed)
            valid_idx = ~isnan(f_clicks) & ~isnan(h_clicks);
            f_valid = f_clicks(valid_idx);
            h_valid = h_clicks(valid_idx);
            if numel(f_valid) >= 2
                [f_sorted, sort_idx] = unique(f_valid);
                h_sorted = h_valid(sort_idx);
                f_dense = linspace(min(f_sorted), max(f_sorted), 200);
                h_dense = interp1(f_sorted, h_sorted, f_dense, 'pchip');
            else
                f_dense = f_valid;
                h_dense = h_valid;
            end

            % Forward-map dense virtual trace to oblique (f_ob, R', phi0)
            [f_ob_dense, R_ob_dense, phi0_dense] = vertical_to_oblique_1d( ...
                f_dense, h_dense, D_km, mode_str, k_corr, is_half_path);

            % 2. Exact oblique mapping of manual click anchors (preserving NaN gaps)
            [f_ob_clicks, R_ob_clicks, phi0_clicks] = vertical_to_oblique_1d( ...
                f_clicks, h_clicks, D_km, mode_str, k_corr, is_half_path);

            % 3. Multi-segment dense oblique trace (preserving NaN gaps, matches Panel 3)
            [f_ob_seg, R_ob_seg] = build_segmented_oblique_trace( ...
                f_clicks, h_clicks, D_km, mode_str, k_corr, is_half_path);

            % 4. Exact oblique mapping on standard CADI grid points (1-to-1 with POLAN input, excluding h=0 terminator)
            if ~isempty(polan_profile) && isfield(polan_profile, 'f_virt') && ~isempty(polan_profile.f_virt)
                f_cadi_tr = double(polan_profile.f_virt(:)');
                h_cadi_tr = double(polan_profile.h_virt(:)');
                keep_cadi = isfinite(f_cadi_tr) & isfinite(h_cadi_tr) & (f_cadi_tr > 0) & (h_cadi_tr >= 50.0);
                f_cadi_tr = f_cadi_tr(keep_cadi);
                h_cadi_tr = h_cadi_tr(keep_cadi);
            elseif numel(f_valid) >= 2
                [f_sorted, sort_idx] = unique(f_valid);
                h_sorted = h_valid(sort_idx);
                f_cadi_tr = f_grid_cadi(f_grid_cadi >= min(f_sorted) & f_grid_cadi <= max(f_sorted));
                h_cadi_tr = interp1(f_sorted, h_sorted, f_cadi_tr, 'pchip');
            else
                f_cadi_tr = f_valid;
                h_cadi_tr = h_valid;
            end
            [f_ob_cadi, R_ob_cadi, phi0_cadi] = vertical_to_oblique_1d( ...
                f_cadi_tr, h_cadi_tr, D_km, mode_str, k_corr, is_half_path);

            if ~isempty(f_ob_dense)
                mof_ob_mhz  = max(f_ob_dense);
                rmin_ob_km  = min(R_ob_dense);
            else
                mof_ob_mhz  = NaN;
                rmin_ob_km  = NaN;
            end

            ion_data.eff_vertical = struct( ...
                'f_vert_mhz',   f_dense, ...
                'h_vert_km',    h_dense, ...
                'phi0_deg',     phi0_dense, ...
                'img_vert_raw', img_vert_raw);

            ion_data.scaled_oblique = struct( ...
                'f_ob_mhz',         f_ob_dense, ...
                'R_ob_km',          R_ob_dense, ...
                'phi0_deg',         phi0_dense, ...
                'f_ob_clicks_mhz',  f_ob_clicks, ...
                'R_ob_clicks_km',   R_ob_clicks, ...
                'phi0_clicks_deg',  phi0_clicks, ...
                'f_ob_cadi_mhz',    f_ob_cadi, ...
                'R_ob_cadi_km',     R_ob_cadi, ...
                'phi0_cadi_deg',    phi0_cadi, ...
                'f_ob_seg_mhz',     f_ob_seg, ...
                'R_ob_seg_km',      R_ob_seg, ...
                'MOF_oblique_MHz',  mof_ob_mhz, ...
                'R_min_oblique_km', rmin_ob_km);

            if ~isempty(polan_profile)
                ion_data.real_profile = polan_profile;
                fprintf(' -> Saved VALID profile (foF2=%.2f MHz, MOF_ob=%.2f MHz) to %s_ion.mat\n', ...
                        polan_profile.foF2, mof_ob_mhz, base_name);
            else
                ion_data.real_profile = struct( ...
                    'foF2', NaN, 'hmF2', NaN, 'H_scale', NaN, 'TEC', NaN, ...
                    'status', 'NO_POLAN', 'f_virt', f_cadi_tr(:), 'h_virt', h_cadi_tr(:), ...
                    'f_real', [], 'h_real', [], 'f_real_all', [], 'h_real_all', []);
                fprintf(' -> Saved VALID trace (no POLAN, MOF_ob=%.2f MHz) to %s_ion.mat\n', ...
                        mof_ob_mhz, base_name);
            end

            ion_data.scaled_params = build_manual_scaled_params( ...
                false, f_ob_dense, R_ob_dense, f_dense, h_dense, ion_data.real_profile);
        end
        save(out_filepath, '-struct', 'ion_data', '-v7.3');

        if save_png && ~isempty(fig) && isvalid(fig)
            png_filepath = fullfile(target_folder, sprintf('%s_ion.png', base_name));
            try
                drawnow;
                exportgraphics(fig, png_filepath, 'Resolution', 150);
                fprintf(' -> Saved PNG to %s_ion.png\n', base_name);
            catch ME
                fprintf(' -> [WARN] Failed to save %s_ion.png: %s\n', base_name, ME.message);
            end
        end
    end

    % =====================================================================
    % 5. CALLBACKS (Inputs)
    % =====================================================================
    function on_mouse_click(~, ~)
        if gca ~= ax4, return; end
        cp = ax4.CurrentPoint;
        clk_f = cp(1, 1); clk_h = cp(1, 2);
        
        if clk_f < min(f_grid_cadi) || clk_f > max(f_grid_cadi) || clk_h < 0 || clk_h > 600, return; end
        sel_type = get(fig, 'SelectionType');
        
        if strcmp(sel_type, 'normal') % LMB
            if is_finalized
                is_finalized = false; is_empty_finalized = false; polan_profile = [];
            end
            
            [~, c_idx] = min(abs(f_grid_cadi - clk_f));
            [~, r_idx] = min(abs(h_grid_cadi - clk_h));
            r_min = max(1, r_idx - 4);
            r_max = min(length(h_grid_cadi), r_idx + 4);
            [~, local_max_idx] = max(img_vert_raw(r_min:r_max, c_idx));
            
            f_clicks(end+1) = f_grid_cadi(c_idx);
            h_clicks(end+1) = h_grid_cadi(r_min + local_max_idx - 1);
            update_visuals();
            
        elseif strcmp(sel_type, 'alt') % RMB
            if is_finalized
                is_finalized = false; is_empty_finalized = false; polan_profile = [];
            end
            if ~isempty(f_clicks)
                f_clicks(end) = []; h_clicks(end) = [];
            end
            update_visuals();
        end
    end

    function on_scroll_wheel(~, event)
        if gca ~= ax4, return; end
        if is_finalized
            is_finalized = false; is_empty_finalized = false; polan_profile = [];
        end
        mask_radius = max(1, min(10, mask_radius - sign(event.VerticalScrollCount)));
        update_visuals();
    end

    function on_key_press(~, event)
        switch event.Key
            case 'space'
                % Add a NaN to separate trace segments
                if ~isempty(f_clicks) && ~isnan(f_clicks(end))
                    if is_finalized
                        is_finalized = false; is_empty_finalized = false; polan_profile = [];
                    end
                    f_clicks(end+1) = NaN;
                    h_clicks(end+1) = NaN;
                    update_visuals();
                end

            case 'return'
                valid_idx = ~isnan(f_clicks);
                if sum(valid_idx) >= 3
                    is_finalized = true;
                    is_empty_finalized = false;
                    compute_polan();
                else
                    is_finalized = true;
                    is_empty_finalized = true; 
                    f_clicks = []; h_clicks = []; polan_profile = [];
                    Y_mask_current = false(length(h_grid_cadi), length(f_grid_cadi));
                end
                update_visuals();
            
            case 'escape'
                f_clicks = []; h_clicks = [];
                is_finalized = false; is_empty_finalized = false; polan_profile = [];
                Y_mask_current = false(length(h_grid_cadi), length(f_grid_cadi));
                update_visuals();
                
            case 'rightarrow'
                if is_finalized
                    save_current_file();
                    if current_file_idx < num_files
                        current_file_idx = current_file_idx + 1;
                        load_file(current_file_idx);
                    else
                        beep; disp('End of file list reached.');
                    end
                else
                    beep; disp('File NOT finalized! Press Enter to finalize before moving next.');
                end
                
            case 'leftarrow'
                if is_finalized
                    save_current_file();
                    if current_file_idx > 1
                        current_file_idx = current_file_idx - 1;
                        load_file(current_file_idx);
                    else
                        beep; disp('Already at the first file.');
                    end
                else
                    beep; disp('File NOT finalized! Press Enter to finalize before moving back.');
                end
        end
    end

    % =====================================================================
    % 6. VISUALS & POLAN CALCULATION
    % =====================================================================
    function update_visuals()
        if ~isempty(h_contour_ax1), delete(h_contour_ax1); h_contour_ax1 = []; end
        if ~isempty(h_contour_ax4), delete(h_contour_ax4); h_contour_ax4 = []; end

        if isempty(f_clicks) || all(isnan(f_clicks))
            set(h_scatter_vert, 'XData', [], 'YData', []);
            set(h_spline_vert, 'XData', NaN, 'YData', NaN);
            set(h_spline_ax1, 'XData', NaN, 'YData', NaN);
            set(h_scatter_ob, 'XData', [], 'YData', []);
            set(h_spline_ob, 'XData', NaN, 'YData', NaN);
            set(h_polan_vert, 'XData', NaN, 'YData', NaN);
            Y_mask_current = false(length(h_grid_cadi), length(f_grid_cadi));
            
            if is_empty_finalized
                set(h_pcolor_ax2, 'CData', zeros(size(X_norm_2d)));
                title(ax2, '2. Masked Tensor (EMPTY)');
                title(ax4, '4. FINALIZED (EMPTY) | -> Next');
            else
                set(h_pcolor_ax2, 'CData', zeros(size(X_norm_2d)));
                title(ax2, '2. Masked Tensor (Waiting for Enter...)');
                title(ax4, '4. Interac. (LMB:Add, RMB:Undo, Space:Gap, Enter:POLAN)');
            end
            return;
        end
        
        set(h_scatter_vert, 'XData', f_clicks, 'YData', h_clicks);
        
        % Rebuild multi-segment splines and mask
        f_dense_all = []; h_dense_all = [];
        f_ob_dense_all = []; h_ob_dense_all = [];
        Y_mask_current = false(length(h_grid_cadi), length(f_grid_cadi));
        
        idx_nan = find(isnan(f_clicks));
        seg_starts = [1, idx_nan + 1];
        seg_ends = [idx_nan - 1, length(f_clicks)];
        
        for k = 1:length(seg_starts)
            s = seg_starts(k); e = seg_ends(k);
            if e >= s
                f_seg = f_clicks(s:e); h_seg = h_clicks(s:e);
                [f_sort, sort_idx] = unique(f_seg);
                h_sort = h_seg(sort_idx);
                
                if length(f_sort) >= 2
                    f_d = linspace(min(f_sort), max(f_sort), 200);
                    h_d = interp1(f_sort, h_sort, f_d, 'pchip');
                    f_dense_all = [f_dense_all, f_d, NaN];
                    h_dense_all = [h_dense_all, h_d, NaN];
                    
                    [f_ob_d, R_ob_d, ~] = vertical_to_oblique_1d(f_d, h_d, D_km, mode_str, k_corr, is_half_path);
                    f_ob_dense_all = [f_ob_dense_all, f_ob_d, NaN];
                    h_ob_dense_all = [h_ob_dense_all, R_ob_d, NaN];

                    % Mask continuous path
                    f_m = linspace(min(f_sort), max(f_sort), 1500);
                    h_m = interp1(f_sort, h_sort, f_m, 'pchip');
                    for p = 1:length(f_m)
                        [~, c] = min(abs(f_grid_cadi - f_m(p)));
                        [~, r] = min(abs(h_grid_cadi - h_m(p)));
                        Y_mask_current(r, c) = true;
                    end
                elseif length(f_sort) == 1
                    % Single isolated dot
                    [~, c] = min(abs(f_grid_cadi - f_sort));
                    [~, r] = min(abs(h_grid_cadi - h_sort));
                    Y_mask_current(r, c) = true;
                end
            end
        end
        
        set(h_spline_vert, 'XData', f_dense_all, 'YData', h_dense_all);
        set(h_spline_ax1, 'XData', f_dense_all, 'YData', h_dense_all);
        
        [f_ob_pts, R_ob_pts, ~] = vertical_to_oblique_1d(f_clicks, h_clicks, D_km, mode_str, k_corr, is_half_path);
        set(h_scatter_ob, 'XData', f_ob_pts, 'YData', R_ob_pts);
        set(h_spline_ob, 'XData', f_ob_dense_all, 'YData', h_ob_dense_all);

        if mask_radius > 0
            Y_mask_current = movmax(Y_mask_current, 2*mask_radius + 1, 1); 
            Y_mask_current = movmax(Y_mask_current, 2*ceil(mask_radius/2) + 1, 2); 
        end
        
        hold(ax1, 'on');
        [~, h_contour_ax1] = contour(ax1, f_grid_cadi, h_grid_cadi, double(Y_mask_current), [0.5 0.5], 'w--', 'LineWidth', 1.5, 'HandleVisibility', 'off');
        hold(ax4, 'on');
        [~, h_contour_ax4] = contour(ax4, f_grid_cadi, h_grid_cadi, double(Y_mask_current), [0.5 0.5], 'w--', 'LineWidth', 1.5, 'HandleVisibility', 'off');
        
        if is_finalized
            set(h_pcolor_ax2, 'CData', double(X_norm_2d .* Y_mask_current));
            title(ax2, '2. Masked Tensor (FINALIZED)');
            if ~isempty(h_contour_ax1), set(h_contour_ax1, 'LineColor', 'y'); end
            if ~isempty(h_contour_ax4), set(h_contour_ax4, 'LineColor', 'y'); end
            
            if ~isempty(polan_profile) && ~isempty(polan_profile.f_real_all)
                set(h_polan_vert, 'XData', polan_profile.f_real_all, 'YData', polan_profile.h_real_all);
                title(ax4, sprintf('4. FINALIZED | POLAN: foF2=%.2f MHz | -> Next', polan_profile.foF2));
            else
                set(h_polan_vert, 'XData', NaN, 'YData', NaN);
                title(ax4, '4. FINALIZED | -> Next');
            end
        else
            set(h_pcolor_ax2, 'CData', zeros(size(X_norm_2d)));
            title(ax2, '2. Masked Tensor (Waiting for Enter...)');
            set(h_polan_vert, 'XData', NaN, 'YData', NaN);
            title(ax4, sprintf('4. Mask Rad: %d px (LMB:Add, RMB:Undo, Space:Gap)', mask_radius));
        end
    end

    function compute_polan()
        valid_idx = ~isnan(f_clicks);
        f_valid = f_clicks(valid_idx);
        h_valid = h_clicks(valid_idx);
        [f_sorted, sort_idx] = unique(f_valid);
        h_sorted = h_valid(sort_idx);
        if numel(f_sorted) >= 3
            f_in_range = f_grid_cadi(f_grid_cadi >= min(f_sorted) & f_grid_cadi <= max(f_sorted));
            h_in_range = interp1(f_sorted, h_sorted, f_in_range, 'pchip');
            if exist('polan_fortran_exact', 'file') == 2
                polan_profile = run_polan_fortran_wrapper(f_in_range, h_in_range, polan_params);
            end
        end
    end

    function build_gui()
        fig = figure('Name', 'Interactive Scaler Step 5', 'Color', 'w', 'Units', 'normalized', ...
                     'OuterPosition', [0.1, 0.1, 0.8, 0.8], 'MenuBar', 'none', 'ToolBar', 'none');
        set(fig, 'WindowButtonDownFcn', @on_mouse_click, 'WindowKeyPressFcn', @on_key_press, 'WindowScrollWheelFcn', @on_scroll_wheel);
        tl = tiledlayout(fig, 2, 2, 'TileSpacing', 'compact', 'Padding', 'compact');
        ax1 = nexttile(tl, 1); hold(ax1, 'on'); ax2 = nexttile(tl, 2); hold(ax2, 'on');
        ax3 = nexttile(tl, 3); hold(ax3, 'on'); ax4 = nexttile(tl, 4); hold(ax4, 'on');
    end
end

% =========================================================================
% HELPER FUNCTIONS
% =========================================================================
function format_axes(ax, f_vec, h_vec, clim_range)
    f_ticks_cand = [1, 1.5, 2, 3, 4, 5, 7, 10, 15, 20];
    set(ax, 'XScale', 'log', 'YDir', 'normal', 'TickDir', 'out', 'FontSize', 9.5, 'LineWidth', 1.0, 'Box', 'on', 'Layer', 'top');
    xlim(ax, [min(f_vec), max(f_vec)]); ylim(ax, [min(h_vec), max(h_vec)]); pbaspect(ax, [1 1 1]);
    f_ticks = f_ticks_cand(f_ticks_cand >= min(f_vec) & f_ticks_cand <= max(f_vec));
    xticks(ax, f_ticks); xticklabels(ax, arrayfun(@(x) sprintf('%g', x), f_ticks, 'UniformOutput', false));
    grid(ax, 'on'); colormap(ax, jet(256)); clim(ax, clim_range); disableDefaultInteractivity(ax);
end

function f_grid_cadi = get_standard_cadi_f_grid()
    f_grid_cadi = [1.50, 1.56, 1.58, 1.62, 1.67, 1.71, 1.76, 1.81, 1.86, 1.91, 1.96, 2.01, 2.07, 2.13, 2.20, 2.24, 2.31, 2.37, 2.43, 2.51, 2.57, 2.64, 2.71, 2.79, 2.86, 2.94, 3.02, 3.11, 3.19, 3.28, 3.37, 3.46, 3.56, 3.65, 3.75, 3.86, 3.96, 4.07, 4.18, 4.30, 4.41, 4.53, 4.66, 4.79, 4.93, 5.05, 5.20, 5.33, 5.48, 5.63, 5.78, 5.94, 6.11, 6.27, 6.44, 6.62, 6.81, 6.99, 7.18, 7.38, 7.58, 7.79, 8.00, 8.22, 8.44, 8.68, 8.91, 9.16, 9.39, 10.20, 10.48, 10.77, 11.06, 11.37, 11.58, 12.11, 12.33, 12.67, 13.01, 13.50, 13.84, 14.11, 14.50, 14.89, 15.82, 16.15, 16.59, 17.05, 17.42, 18.00, 18.49, 19.03, 19.55, 20.09, 20.65, 21.22];
end

function img_vert = cadi_warp_oblique_core(img_ob, f_ob_vec, p_ob_vec, f_vert_grid, h_vert_grid, D_km, mode_str, k_corr, is_half_path)
    R_E = 6371.2; [F_V, H_V] = meshgrid(double(f_vert_grid(:)'), double(h_vert_grid(:)));
    theta = D_km / (2.0 * R_E); r_v = R_E + H_V;
    L_half = sqrt(R_E^2 + r_v.^2 - 2.0 .* R_E .* r_v .* cos(theta));
    sin_phi0 = (R_E * sin(theta)) ./ L_half;
    cos_eff = sqrt(max(1e-4, 1.0 - (k_corr .* sin_phi0).^2));
    f_ob_map = F_V ./ cos_eff;
    if is_half_path, p_ob_map = L_half; else, p_ob_map = 2.0 .* L_half; end
    [F_OB_GRID, P_OB_GRID] = meshgrid(double(f_ob_vec(:)'), double(p_ob_vec(:)));
    fill_val = min(double(img_ob(:)));
    img_vert = interp2(F_OB_GRID, P_OB_GRID, double(img_ob), f_ob_map, p_ob_map, 'linear', fill_val);
    img_vert((k_corr .* sin_phi0) >= 0.995) = fill_val;
end

function [f_ob, p_ob, phi0_deg] = vertical_to_oblique_1d(f_vert, h_vert, D_km, mode_str, k_corr, is_half_path)
    if isempty(f_vert), f_ob = []; p_ob = []; phi0_deg = []; return; end
    R_E = 6371.2; fv = double(f_vert(:)'); hv = double(h_vert(:)');
    nan_mask = isnan(fv) | isnan(hv);
    if strcmpi(mode_str, 'flat')
        L_half   = sqrt((0.5 * D_km)^2 + hv.^2);
        cos_phi0 = hv ./ max(1e-4, L_half);
        sin_phi0 = (0.5 * D_km) ./ max(1e-4, L_half);
        f_ob     = fv ./ max(1e-4, cos_phi0);
        phi0_deg = asind(min(1.0, max(0.0, sin_phi0)));
    else
        theta    = D_km / (2.0 * R_E);
        r_v      = R_E + hv;
        L_half   = sqrt(R_E^2 + r_v.^2 - 2.0 .* R_E .* r_v .* cos(theta));
        sin_phi0 = (R_E * sin(theta)) ./ L_half;
        cos_eff  = sqrt(max(1e-4, 1.0 - (k_corr .* sin_phi0).^2));
        f_ob     = fv ./ cos_eff;
        phi0_deg = asind(min(1.0, max(0.0, sin_phi0)));
    end
    if is_half_path, p_ob = L_half; else, p_ob = 2.0 .* L_half; end
    f_ob(nan_mask)     = NaN;
    p_ob(nan_mask)     = NaN;
    phi0_deg(nan_mask) = NaN;
end

function [f_ob_seg, R_ob_seg] = build_segmented_oblique_trace(f_clicks, h_clicks, D_km, mode_str, k_corr, is_half_path)
    f_ob_seg = [];
    R_ob_seg = [];
    if isempty(f_clicks), return; end
    idx_nan    = find(isnan(f_clicks) | isnan(h_clicks));
    seg_starts = [1, idx_nan + 1];
    seg_ends   = [idx_nan - 1, numel(f_clicks)];
    for k = 1:numel(seg_starts)
        s = seg_starts(k); e = seg_ends(k);
        if e < s, continue; end
        [f_sort, s_idx] = unique(f_clicks(s:e));
        h_sort = h_clicks(s + s_idx - 1);
        if numel(f_sort) >= 2
            f_d = linspace(min(f_sort), max(f_sort), 200);
            h_d = interp1(f_sort, h_sort, f_d, 'pchip');
        else
            f_d = f_sort;
            h_d = h_sort;
        end
        [f_ob_d, R_ob_d, ~] = vertical_to_oblique_1d(f_d, h_d, D_km, mode_str, k_corr, is_half_path);
        if ~isempty(f_ob_seg)
            f_ob_seg = [f_ob_seg, NaN, f_ob_d]; %#ok<AGROW>
            R_ob_seg = [R_ob_seg, NaN, R_ob_d]; %#ok<AGROW>
        else
            f_ob_seg = f_ob_d;
            R_ob_seg = R_ob_d;
        end
    end
end

function sp = build_manual_scaled_params(is_empty, f_ob, R_ob, f_vert, h_vert, real_profile)
    sp = struct('is_empty', logical(is_empty), ...
                'MOF_oblique_MHz', NaN, 'R_min_oblique_km', NaN, ...
                'foF2_virt_max_MHz', NaN, 'hpF_min_km', NaN, ...
                'foF2_MHz', NaN, 'hmF2_km', NaN, 'ScaleHt_km', NaN, ...
                'SlabT_km', NaN, 'TEC_1e14', NaN, 'TEC_TECU', NaN, 'NmF2_el_m3', NaN);
    if is_empty, return; end
    if ~isempty(f_ob)
        sp.MOF_oblique_MHz  = max(f_ob);
        sp.R_min_oblique_km = min(R_ob);
    end
    if ~isempty(f_vert)
        sp.foF2_virt_max_MHz = max(f_vert);
        sp.hpF_min_km        = min(h_vert);
    end
    if isstruct(real_profile) && isfield(real_profile, 'foF2') && ~isempty(real_profile.foF2) && ...
            isfinite(real_profile.foF2) && real_profile.foF2 > 0
        sp.foF2_MHz   = real_profile.foF2;
        sp.NmF2_el_m3 = 1.24e10 * (real_profile.foF2 ^ 2);
        if isfield(real_profile, 'hmF2') && ~isempty(real_profile.hmF2)
            sp.hmF2_km = real_profile.hmF2;
        end
        if isfield(real_profile, 'H_scale') && ~isempty(real_profile.H_scale)
            sp.ScaleHt_km = real_profile.H_scale;
        end
        if isfield(real_profile, 'TEC') && ~isempty(real_profile.TEC) && isfinite(real_profile.TEC)
            sp.TEC_1e14 = real_profile.TEC;
            sp.TEC_TECU = real_profile.TEC / 100.0;
            sp.SlabT_km = (real_profile.TEC / 0.124) / (real_profile.foF2 ^ 2);
        end
    else
        sp.foF2_MHz = sp.foF2_virt_max_MHz;
    end
end

function real_profile = run_polan_fortran_wrapper(f_vert, h_vert, polan_params)
    real_profile = struct('N_out', 0, 'QQ', [], 'f_virt', double(f_vert(:)), 'h_virt', double(h_vert(:)), ...
        'f_real', [], 'h_real', [], 'foF2', NaN, 'hmF2', NaN, 'f_topside', [], 'h_topside', [], ...
        'dev_f', NaN, 'dev_h', NaN, 'TEC', NaN, 'H_scale', NaN, 'status', 'INSUFFICIENT_POINTS', ...
        'f_real_all', [], 'h_real_all', [], 'Ne_cm3', [], 'FV_raw', [], 'HT_raw', []);
    if numel(f_vert) < 4, return; end
    fb = polan_params(1); dip = polan_params(2); start_val = polan_params(3);
    amode = polan_params(4); valley = polan_params(5); list_flag = polan_params(6);
    fv_in = double(f_vert(:)); ht_in = double(h_vert(:));
    keep_mask = [true; diff(fv_in) > 1e-4]; fv_in = fv_in(keep_mask); ht_in = ht_in(keep_mask);
    if numel(fv_in) < 4, return; end
    if exist('polan_fortran_exact', 'file') == 2
        [outStruct, FV, HT, ~, ~] = polan_fortran_exact(fv_in, ht_in, fb, dip, start_val, amode, valley, list_flag);
        real_profile = outStruct; real_profile.FV_raw = FV; real_profile.HT_raw = HT;
    end
end