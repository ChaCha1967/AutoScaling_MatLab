function summaryDataArray = cadi_analyze_annual_stats(outBaseDir, sStation, targetYear, opts)
% CADI_ANALYZE_ANNUAL_STATS Compiles/loads read-only flat (-v7.3) annual Base
% Summaries in <outBaseDir>/<Station>/base_<polanTag>/, computes C1-C6 quality
% classification into lightweight QC Sidecar files in
% <outBaseDir>/<Station>/<Year>_stat_<polanTag>_<qcTag>/, and exports
% multi-model diurnal and pairwise comparison PNGs into <statDir>/metrics/.
% (Standalone foF2 U-Net vs. POLAN correlation & 2D density plots are
% generated separately by cadi_analyze_annual_stats_correlation.m.)

    if nargin < 4 || isempty(opts), opts = struct(); end
    polanTag = normalize_tag(get_opt(opts, 'polanTag', 'p1'), 'p1');
    qcTag    = normalize_tag(get_opt(opts, 'qcTag',    'qc2'), 'qc2');
    runTag   = sprintf('%s_%s', polanTag, qcTag);

    % Separate flag for rebuilding heavy Base Summary from *_ion.mat
    if isfield(opts, 'forceRebuildBase') && ~isempty(opts.forceRebuildBase)
        forceRebuildBase = logical(opts.forceRebuildBase);
    elseif isfield(opts, 'forceRebuild') && ~isempty(opts.forceRebuild)
        forceRebuildBase = logical(opts.forceRebuild);
    else
        forceRebuildBase = false;
    end

    tecScaleFactor = get_opt(opts, 'tecScaleFactor', 1.0);
    skipPlot       = logical(get_opt(opts, 'skipPlot', false));

    if ~isfield(opts, 'models') || isempty(opts.models)
        opts.models(1).netID = '';
        opts.models(1).label = 'base-model';
    end

    % Resolve complete C1-C6 QC thresholds from qcTag preset + user overrides
    [qcOpts, qcVersion] = resolve_qc_opts(qcTag, opts);

    qcFlagNames = { ...
        'NoR', 'LegacyGeom', 'LegacyPolan', 'ShortV', 'FewFreqBins', ...
        'FoF2Diff', 'ShortR', 'E_as_F2', 'BlanketedEs', 'WeakIono', 'MissedF2'};

    numModels  = length(opts.models);
    sYear      = sprintf('%04d', targetYear);
    yearDir    = fullfile(outBaseDir, sStation, sYear);
    baseDir    = fullfile(outBaseDir, sStation, sprintf('base_%s', polanTag));
    statDir    = fullfile(outBaseDir, sStation, sprintf('%s_stat_%s', sYear, runTag));
    metricsDir = fullfile(statDir, 'metrics');

    if ~exist(statDir, 'dir'), mkdir(statDir); end
    if ~skipPlot && ~exist(metricsDir, 'dir'), mkdir(metricsDir); end

    summaryDataArray = cell(numModels, 1);
    basePaths        = cell(numModels, 1);
    qcPaths          = cell(numModels, 1);
    allBaseExist     = true;

    for m = 1:numModels
        safeLabel    = strrep(strrep(opts.models(m).label, '-', '_'), ' ', '_');
        basePaths{m} = fullfile(baseDir, sprintf('CADI_Summary_%s_%s_%s.mat', sStation, sYear, safeLabel));
        qcPaths{m}   = fullfile(statDir, sprintf('CADI_QC_%s_%s_%s_%s.mat', sStation, sYear, safeLabel, runTag));
        if ~isfile(basePaths{m})
            allBaseExist = false;
        end
    end

    fprintf('====================================================================\n');
    fprintf('  CADI %s %s ANNUAL STATS | polanTag=%s | qcTag=%s (QC %s)\n', ...
        sStation, sYear, polanTag, qcTag, qcVersion);
    fprintf('  Base Summary Dir : %s\n', baseDir);
    fprintf('  Stat / QC Dir    : %s\n', statDir);
    fprintf('  Metrics PNG Dir  : %s\n', metricsDir);
    fprintf('  forceRebuildBase=%d | skipPlot=%d | tecScaleFactor=%g\n', ...
        forceRebuildBase, skipPlot, tecScaleFactor);
    fprintf('====================================================================\n');

    % =====================================================================
    % STEP 1: LOAD OR BUILD READ-ONLY BASE SUMMARIES (FLAT -v7.3 VARIABLES)
    % =====================================================================
    if allBaseExist && ~forceRebuildBase
        fprintf('Loading read-only Base Summaries from %s for all %d models...\n', baseDir, numModels);
        for m = 1:numModels
            sD = load(basePaths{m});
            if ~isfield(sD, 'dt') || ~isfield(sD, 'fNames')
                error('cadi_analyze_annual_stats:InvalidBaseSchema', ...
                      'Base Summary %s must be flat -v7.3 format (no summaryData wrapper). Rebuild with forceRebuildBase=true.', ...
                      basePaths{m});
            end
            sD.fNames = string(sD.fNames(:));
            summaryDataArray{m} = sD;
            fprintf('  [%d/%d] Base (read-only): %s (N=%d)\n', m, numModels, basePaths{m}, numel(sD.fNames));
        end
    else
        % Safety guard: never scan Stage 1 *_ion.mat into a non-p1 base_<polanTag> folder
        if ~strcmpi(polanTag, 'p1')
            error('cadi_analyze_annual_stats:MissingPolanBase', ...
                  ['Base Summaries for polanTag="%s" not found in %s.\n' ...
                   'Automatic *_ion.mat scanning is restricted to polanTag="p1" to prevent mixing Stage 1 POLAN into base_%s.'], ...
                  polanTag, baseDir, polanTag);
        end

        if ~exist(baseDir, 'dir'), mkdir(baseDir); end

        fprintf('Scanning directory: %s for %d models -> %s\n', yearDir, numModels, baseDir);
        allFiles = dir(fullfile(yearDir, '*_ion.mat'));

        baseNames    = erase({allFiles.name}, '_ion.mat');
        isMinuteFile = cellfun(@(s) length(s) == 10, baseNames);
        matFiles     = allFiles(isMinuteFile);
        N            = numel(matFiles);

        fprintf('Found %d minute *_ion.mat files. Extracting metrics...\n', N);

        fNames = string({matFiles.name}');
        dtNums = nan(N, 1);

        MData = repmat(struct(), numModels, 1);
        for m = 1:numModels
            MData(m).nPtsV            = zeros(N, 1);
            MData(m).nFreqBinsV       = zeros(N, 1);
            MData(m).nPtsR            = zeros(N, 1);
            MData(m).foF2_unet        = nan(N, 1);
            MData(m).foF2             = nan(N, 1);
            MData(m).hmF2             = nan(N, 1);
            MData(m).TEC              = nan(N, 1);
            MData(m).H_scale          = nan(N, 1);
            MData(m).SlabT            = nan(N, 1);
            MData(m).devH             = nan(N, 1);
            MData(m).polStatus        = strings(N, 1);
            MData(m).v_hMin           = nan(N, 1);
            MData(m).v_hMax           = nan(N, 1);
            MData(m).v_hMean          = nan(N, 1);
            MData(m).v_maxJumpUp      = nan(N, 1);
            MData(m).v_maxJumpDn      = nan(N, 1);
            MData(m).v_roughness      = nan(N, 1);
            MData(m).v_fMin           = nan(N, 1);
            MData(m).v_fMax           = nan(N, 1);
            MData(m).v_maxFreqGap     = nan(N, 1);
            MData(m).v_maxRunLen      = zeros(N, 1);
            MData(m).v_meanAmp        = nan(N, 1);
            MData(m).v_minAmp         = nan(N, 1);
            MData(m).polanOpts        = struct();
            MData(m).polanOptsSet     = false;
            MData(m).polanOptsUniform = true;
        end

        eRegionPx   = zeros(N, 1);
        fRegionPx   = zeros(N, 1);
        eMaxFreqMHz = nan(N, 1);

        varsToLoad = {'DT', 'X_tensor_filt', 'f_grid', 'h_grid'};
        for m = 1:numModels
            netID = opts.models(m).netID;
            varsToLoad = [varsToLoad, ...
                {['ScaleV_unet', netID], ['ScaleR_polan', netID], ...
                 ['foF2_unet', netID], ['polanRes', netID], ['polanOpts', netID]}]; %#ok<AGROW>
        end

        tTimer = tic;
        w = warning('off', 'MATLAB:load:variableNotFound');

        for i = 1:N
            fPath = fullfile(matFiles(i).folder, matFiles(i).name);
            try
                d = load(fPath, varsToLoad{:});

                if isfield(d, 'DT') && numel(d.DT) >= 6
                    dtNums(i) = datenum(double(d.DT(1:6)));
                end

                hasAmpFilt = isfield(d, 'X_tensor_filt') && ~isempty(d.X_tensor_filt);
                hasFGrid   = isfield(d, 'f_grid') && ~isempty(d.f_grid);
                hasHGrid   = isfield(d, 'h_grid') && ~isempty(d.h_grid);

                if hasAmpFilt
                    ampFilt = double(d.X_tensor_filt(1:171, 1:92, 1));
                    eMask = ampFilt(30:49, :) > 0.15;
                    fMask = ampFilt(60:160, :) > 0.12;
                    eRegionPx(i) = nnz(eMask);
                    fRegionPx(i) = nnz(fMask);
                    if any(eMask(:)) && hasFGrid && numel(d.f_grid) >= 92
                        colsE = find(any(eMask, 1));
                        eMaxFreqMHz(i) = double(d.f_grid(max(colsE)));
                    end
                else
                    ampFilt = [];
                end

                if hasFGrid
                    fGridRow = double(d.f_grid(:)');
                else
                    fGridRow = [];
                end
                if hasHGrid
                    hGridCol = double(d.h_grid(:));
                else
                    hGridCol = [];
                end

                for m = 1:numModels
                    netID   = opts.models(m).netID;
                    vScaleV = ['ScaleV_unet',  netID];
                    vScaleR = ['ScaleR_polan', netID];
                    vfoF2   = ['foF2_unet',    netID];
                    vRes    = ['polanRes',     netID];
                    vPOpts  = ['polanOpts',    netID];

                    if isfield(d, vPOpts) && isstruct(d.(vPOpts)) && ~isempty(fieldnames(d.(vPOpts)))
                        po = d.(vPOpts);
                        if ~MData(m).polanOptsSet
                            MData(m).polanOpts    = po;
                            MData(m).polanOptsSet = true;
                        elseif MData(m).polanOptsUniform && ~isequaln(MData(m).polanOpts, po)
                            MData(m).polanOptsUniform = false;
                        end
                    end

                    if isfield(d, vScaleV) && ~isempty(d.(vScaleV))
                        sv = double(d.(vScaleV));
                        MData(m).nPtsV(i)      = size(sv, 1);
                        fValsV                 = sv(:, 1);
                        hValsV                 = sv(:, 2);
                        finF                   = fValsV(isfinite(fValsV));
                        uF                     = unique(round(finF, 6));
                        MData(m).nFreqBinsV(i) = numel(uF);
                        MData(m).v_hMin(i)     = min(hValsV);
                        MData(m).v_hMax(i)     = max(hValsV);
                        MData(m).v_hMean(i)    = mean(hValsV);

                        if ~isempty(uF)
                            MData(m).v_fMin(i) = uF(1);
                            MData(m).v_fMax(i) = uF(end);
                            if numel(uF) >= 2
                                MData(m).v_maxFreqGap(i) = max(diff(uF));
                            else
                                MData(m).v_maxFreqGap(i) = 0;
                            end
                        end

                        if size(sv, 1) >= 2
                            dh = diff(hValsV);
                            MData(m).v_maxJumpUp(i) = max(dh);
                            MData(m).v_maxJumpDn(i) = min(dh);
                            MData(m).v_roughness(i) = sum(abs(dh(dh < 0)));
                        else
                            MData(m).v_maxJumpUp(i) = 0;
                            MData(m).v_maxJumpDn(i) = 0;
                            MData(m).v_roughness(i) = 0;
                        end

                        % Contiguous frequency-grid run length & along-trace amplitude
                        if ~isempty(fGridRow)
                            finBoth = isfinite(fValsV) & isfinite(hValsV);
                            if any(finBoth)
                                fPt = fValsV(finBoth);
                                hPt = hValsV(finBoth);
                                [~, cIdx] = min(abs(fGridRow - fPt(:)), [], 2);
                                uCols = unique(cIdx);
                                if numel(uCols) == 1
                                    MData(m).v_maxRunLen(i) = 1;
                                elseif numel(uCols) > 1
                                    dCols = diff(uCols(:)');
                                    brk   = [0, find(dCols > 1), numel(uCols)];
                                    MData(m).v_maxRunLen(i) = max(diff(brk));
                                end

                                if ~isempty(ampFilt) && ~isempty(hGridCol)
                                    [~, rIdx] = min(abs(hGridCol(:)' - hPt(:)), [], 2);
                                    inBnd = (rIdx >= 1 & rIdx <= size(ampFilt, 1) & ...
                                             cIdx >= 1 & cIdx <= size(ampFilt, 2));
                                    if any(inBnd)
                                        linIdx = sub2ind(size(ampFilt), rIdx(inBnd), cIdx(inBnd));
                                        ampVals = ampFilt(linIdx);
                                        MData(m).v_meanAmp(i) = mean(ampVals);
                                        MData(m).v_minAmp(i)  = min(ampVals);
                                    end
                                end
                            end
                        end
                    end

                    if isfield(d, vfoF2) && ~isempty(d.(vfoF2))
                        MData(m).foF2_unet(i) = double(d.(vfoF2));
                    end

                    if isfield(d, vScaleR) && ~isempty(d.(vScaleR))
                        MData(m).nPtsR(i) = size(d.(vScaleR), 1);
                    end

                    if isfield(d, vRes) && isstruct(d.(vRes))
                        pr = d.(vRes);
                        if isfield(pr, 'foF2')    && ~isempty(pr.foF2),    MData(m).foF2(i)      = double(pr.foF2);    end
                        if isfield(pr, 'hmF2')    && ~isempty(pr.hmF2),    MData(m).hmF2(i)      = double(pr.hmF2);    end
                        if isfield(pr, 'H_scale') && ~isempty(pr.H_scale), MData(m).H_scale(i)   = double(pr.H_scale); end
                        if isfield(pr, 'dev_h')   && ~isempty(pr.dev_h),   MData(m).devH(i)      = double(pr.dev_h);   end
                        if isfield(pr, 'status')  && ~isempty(pr.status),  MData(m).polStatus(i) = string(pr.status);  end

                        % Physically robust TEC recalculation
                        if isfield(pr, 'SlabT') && ~isempty(pr.SlabT)
                            MData(m).SlabT(i) = double(pr.SlabT);
                            if pr.SlabT > 0 && pr.foF2 > 0
                                MData(m).TEC(i) = 0.00124 * double(pr.SlabT) * (double(pr.foF2)^2);
                            end
                        end
                    end
                end

            catch
                % Keep NaNs if file is corrupted
            end

            if mod(i, 5000) == 0 || i == N
                el = toc(tTimer);
                eta = (N - i) / max(eps, i / el);
                fprintf('  Scanned %d / %d files (%.1f%%) | Elapsed: %.1f s | ETA: %.1f s\n', ...
                    i, N, 100*i/max(1, N), el, eta);
            end
        end
        warning(w);

        dtVec = datetime(dtNums, 'ConvertFrom', 'datenum');
        nowStr = char(datetime('now', 'Format', 'yyyy-MM-dd HH:mm:ss'));

        for m = 1:numModels
            if ~MData(m).polanOptsUniform
                warning('cadi_analyze_annual_stats:NonUniformPolanOpts', ...
                        'Model "%s" had non-uniform polanOpts across *_ion.mat files in %s %s.', ...
                        opts.models(m).label, sStation, sYear);
            end

            baseData = struct();
            baseData.station           = sStation;
            baseData.year              = targetYear;
            baseData.modelLabel        = opts.models(m).label;
            baseData.netID             = opts.models(m).netID;
            baseData.polanTag          = polanTag;
            baseData.baseSchemaVersion = 'v2';
            baseData.createdAt         = nowStr;
            baseData.polanOpts         = MData(m).polanOpts;
            baseData.polanOptsUniform  = MData(m).polanOptsUniform;

            baseData.fNames       = fNames;
            baseData.dt           = dtVec;
            baseData.nPtsV        = MData(m).nPtsV;
            baseData.nFreqBinsV   = MData(m).nFreqBinsV;
            baseData.nPtsR        = MData(m).nPtsR;
            baseData.foF2_unet    = MData(m).foF2_unet;
            baseData.foF2         = MData(m).foF2;
            baseData.hmF2         = MData(m).hmF2;
            baseData.TEC          = MData(m).TEC;
            baseData.H_scale      = MData(m).H_scale;
            baseData.SlabT        = MData(m).SlabT;
            baseData.devH         = MData(m).devH;
            baseData.polStatus    = MData(m).polStatus;

            baseData.eRegionPx    = eRegionPx;
            baseData.fRegionPx    = fRegionPx;
            baseData.eMaxFreqMHz  = eMaxFreqMHz;

            baseData.v_hMin       = MData(m).v_hMin;
            baseData.v_hMax       = MData(m).v_hMax;
            baseData.v_hMean      = MData(m).v_hMean;
            baseData.v_maxJumpUp  = MData(m).v_maxJumpUp;
            baseData.v_maxJumpDn  = MData(m).v_maxJumpDn;
            baseData.v_roughness  = MData(m).v_roughness;
            baseData.v_fMin       = MData(m).v_fMin;
            baseData.v_fMax       = MData(m).v_fMax;
            baseData.v_maxFreqGap = MData(m).v_maxFreqGap;
            baseData.v_maxRunLen  = MData(m).v_maxRunLen;
            baseData.v_meanAmp    = MData(m).v_meanAmp;
            baseData.v_minAmp     = MData(m).v_minAmp;

            % Save flat -v7.3 Base Summary (immutable read-only base; no qualityCategory)
            save(basePaths{m}, '-struct', 'baseData', '-v7.3');
            fprintf('  [Base Saved] %s (N=%d, polanTag=%s, polanOptsUniform=%d)\n', ...
                basePaths{m}, N, polanTag, MData(m).polanOptsUniform);

            summaryDataArray{m} = baseData;
        end
    end

    % Apply user-defined TEC Scale Factor in memory
    if tecScaleFactor ~= 1.0
        fprintf('Applying user-defined TEC Scale Factor in memory: %g\n', tecScaleFactor);
        for m = 1:numModels
            summaryDataArray{m}.TEC = summaryDataArray{m}.TEC * tecScaleFactor;
        end
    end

    colors = [
        0.85, 0.15, 0.15; % Model 1: Red
        0.15, 0.35, 0.85; % Model 2: Blue
        0.15, 0.65, 0.15; % Model 3: Green
        0.70, 0.20, 0.70; % Model 4: Purple / Magenta
        0.10, 0.80, 0.80; % Model 5: Cyan
        0.10, 0.10, 0.10; % Model 6: Black
        0.92, 0.69, 0.10; % Model 7: Golden Yellow
        0.50, 0.50, 0.50; % Model 8: Gray
        0.55, 0.27, 0.07; % Model 9: Brown
        0.55, 0.90, 0.15  % Model 10: Lime
    ];

    % =====================================================================
    % STEP 2 & 3: COVERAGE STATISTICS & AUTOMATIC QUALITY CLASSIFICATION
    % Saves lightweight QC Sidecar (flat -v7.3) into <statDir>
    % =====================================================================
    nowQcStr = char(datetime('now', 'Format', 'yyyy-MM-dd HH:mm:ss'));

    for m = 1:numModels
        sD      = summaryDataArray{m};
        N_total = numel(sD.nPtsV);
        hasV    = sD.nPtsV > 0;
        hasR    = sD.nPtsR > 0;

        fprintf('\n====================================================================\n');
        fprintf('   MODEL: %s | CADI %s %d [%s | QC %s]\n', ...
            opts.models(m).label, sStation, targetYear, runTag, qcVersion);
        fprintf('====================================================================\n');
        fprintf('1. Total Processed Sessions (*.mat)       : %7d (100.00%%)\n', N_total);
        fprintf('2. Virtual Profile Extracted (ScaleV > 0) : %7d (%6.2f%%)\n', nnz(hasV), 100*nnz(hasV)/max(1, N_total));
        fprintf('3. Real Profile Inverted (ScaleR > 0)     : %7d (%6.2f%%)\n', nnz(hasR), 100*nnz(hasR)/max(1, N_total));

        catID = zeros(N_total, 1, 'uint8');
        isNoV = ~hasV;
        isBlanketedEs = isNoV & (sD.eRegionPx >= qcOpts.esMinPixels | sD.eMaxFreqMHz >= qcOpts.esMinMaxFreqMHz) & ...
                        (sD.fRegionPx < qcOpts.fRegionMinPixels);
        isMissedF2    = isNoV & (sD.fRegionPx >= qcOpts.fRegionMinPixels);
        isWeakIono    = isNoV & ~isBlanketedEs & ~isMissedF2;

        catID(isBlanketedEs) = 4;
        catID(isWeakIono)    = 5;
        catID(isMissedF2)    = 6;

        isE_as_F2 = hasV & ((sD.hmF2 < qcOpts.eAsF2_maxHmF2) | ...
                    (sD.v_hMean < qcOpts.eAsF2_maxVMean & (sD.v_hMax - sD.v_hMin) < qcOpts.eAsF2_maxVSpan));

        usedFreqBinProxy = false;
        if isfield(sD, 'nFreqBinsV') && numel(sD.nFreqBinsV) == N_total
            nFreqBinsV = double(sD.nFreqBinsV(:));
        else
            nFreqBinsV = double(sD.nPtsV(:));
            usedFreqBinProxy = true;
        end

        % Per-session diagnostic flags across all C2-C6 rules
        flagNoR         = hasV & ~hasR;
        flagLegacyGeom  = hasV & (sD.v_maxJumpUp > qcOpts.maxJumpUp | ...
                                  sD.v_maxJumpDn < qcOpts.maxJumpDn | ...
                                  sD.v_roughness > qcOpts.maxRoughness);
        flagLegacyPolan = hasV & (sD.hmF2 > qcOpts.maxHmF2 | ...
                                  sD.H_scale < qcOpts.minHScale | sD.H_scale > qcOpts.maxHScale | ...
                                  sD.SlabT   < qcOpts.minSlabT  | sD.SlabT   > qcOpts.maxSlabT);
        flagShortV      = hasV & (sD.nPtsV < qcOpts.minPtsV);

        if qcOpts.enableFreqBinCheck
            flagFewFreqBins = hasV & (nFreqBinsV < qcOpts.minFreqBins);
        else
            flagFewFreqBins = false(N_total, 1);
        end

        if qcOpts.enableFoF2DiffCheck && isfinite(qcOpts.maxFoF2DiffMHz)
            flagFoF2Diff = hasV & isfinite(sD.foF2_unet) & isfinite(sD.foF2) & ...
                           (abs(sD.foF2_unet - sD.foF2) > qcOpts.maxFoF2DiffMHz);
        else
            flagFoF2Diff = false(N_total, 1);
        end

        if ~isempty(qcOpts.minPtsR)
            flagShortR = hasV & (sD.nPtsR < qcOpts.minPtsR);
        else
            flagShortR = false(N_total, 1);
        end

        isJaggedOrBad_legacy = hasV & ~isE_as_F2 & (flagNoR | flagLegacyGeom | flagLegacyPolan);
        isGoodF2_legacy      = hasV & ~isE_as_F2 & ~isJaggedOrBad_legacy;

        isJaggedOrBad = hasV & ~isE_as_F2 & ( ...
            flagNoR | flagLegacyGeom | flagLegacyPolan | ...
            flagShortV | flagFewFreqBins | flagFoF2Diff | flagShortR);

        isGoodF2 = hasV & ~isE_as_F2 & ~isJaggedOrBad;

        catID(isGoodF2)      = 1;
        catID(isE_as_F2)     = 2;
        catID(isJaggedOrBad) = 3;

        % Pack full 11-bit diagnostic reason mask (uint32)
        qcFlags = uint32(flagNoR)         * uint32(1)    + ...
                  uint32(flagLegacyGeom)  * uint32(2)    + ...
                  uint32(flagLegacyPolan) * uint32(4)    + ...
                  uint32(flagShortV)      * uint32(8)    + ...
                  uint32(flagFewFreqBins) * uint32(16)   + ...
                  uint32(flagFoF2Diff)    * uint32(32)   + ...
                  uint32(flagShortR)      * uint32(64)   + ...
                  uint32(isE_as_F2)       * uint32(128)  + ...
                  uint32(isBlanketedEs)   * uint32(256)  + ...
                  uint32(isWeakIono)      * uint32(512)  + ...
                  uint32(isMissedF2)      * uint32(1024);

        % Build lightweight QC Sidecar (flat -v7.3) with Base Summary signature
        fNamesStr = string(sD.fNames(:));
        qcData = struct();
        qcData.station         = sStation;
        qcData.year            = targetYear;
        qcData.modelLabel      = opts.models(m).label;
        qcData.netID           = opts.models(m).netID;
        qcData.polanTag        = polanTag;
        qcData.qcTag           = qcTag;
        qcData.runTag          = runTag;
        qcData.qcVersion       = qcVersion;
        qcData.createdAt       = nowQcStr;
        qcData.sourceBaseFile  = basePaths{m};
        qcData.N_total         = N_total;
        if N_total > 0
            qcData.dtFirst     = sD.dt(1);
            qcData.dtLast      = sD.dt(end);
            qcData.fNameFirst  = char(fNamesStr(1));
            qcData.fNameLast   = char(fNamesStr(end));
            qcData.fNamesHash  = compute_fnames_hash(fNamesStr);
        else
            qcData.dtFirst     = NaT;
            qcData.dtLast      = NaT;
            qcData.fNameFirst  = '';
            qcData.fNameLast   = '';
            qcData.fNamesHash  = 0;
        end
        qcData.qualityCategory = catID;
        qcData.qcFlags         = qcFlags;
        qcData.qcFlagNames     = qcFlagNames;
        qcData.qcOpts          = qcOpts;

        save(qcPaths{m}, '-struct', 'qcData', '-v7.3');

        % Attach QC fields in memory for plotting & return value
        summaryDataArray{m}.qualityCategory = double(catID);
        summaryDataArray{m}.qcFlags         = qcFlags;
        summaryDataArray{m}.qcFlagNames     = qcFlagNames;
        summaryDataArray{m}.qcVersion       = qcVersion;
        summaryDataArray{m}.qcTag           = qcTag;
        summaryDataArray{m}.polanTag        = polanTag;
        summaryDataArray{m}.runTag          = runTag;
        summaryDataArray{m}.qcOpts          = qcOpts;

        catNames = {
            '1. Realistic F2 Profile (Good)', ...
            '2. E / Es Misidentified as F2', ...
            '3. Jagged / Unrealistic Profile', ...
            '4. No Profile: Blanketing Es', ...
            '5. No Profile: Weak Ionosphere / Blackout', ...
            '6. No Profile: Missed Valid F-Region Trace'
        };

        fprintf('--- AUTOMATIC CLASSIFICATION (%s | QC %s) ---\n', runTag, qcVersion);
        for c = 1:6
            cnt = nnz(catID == c);
            fprintf('  %-44s : %7d (%6.2f%%)\n', catNames{c}, cnt, 100*cnt/max(1, N_total));
        end

        migrC1toC3 = isGoodF2_legacy & isJaggedOrBad;
        fprintf('--- QC %s AUDIT (Legacy C1 -> C3 Migration) ---\n', qcVersion);
        fprintf('  Total Legacy C1 -> C3                      : %7d (of %d legacy C1)\n', ...
            nnz(migrC1toC3), nnz(isGoodF2_legacy));
        fprintf('    - Short profile (nPtsV < %d)              : %7d\n', ...
            qcOpts.minPtsV, nnz(migrC1toC3 & flagShortV));
        if qcOpts.enableFreqBinCheck
            proxyNote = '';
            if usedFreqBinProxy, proxyNote = ' [proxy=nPtsV]'; end
            fprintf('    - Few freq bins (nFreqBinsV < %d)%s : %7d\n', ...
                qcOpts.minFreqBins, proxyNote, nnz(migrC1toC3 & flagFewFreqBins));
        end
        if qcOpts.enableFoF2DiffCheck && isfinite(qcOpts.maxFoF2DiffMHz)
            fprintf('    - |foF2_unet - foF2| > %.2f MHz          : %7d\n', ...
                qcOpts.maxFoF2DiffMHz, nnz(migrC1toC3 & flagFoF2Diff));
        end
        if ~isempty(qcOpts.minPtsR)
            fprintf('    - Short real profile (nPtsR < %d)        : %7d\n', ...
                qcOpts.minPtsR, nnz(migrC1toC3 & flagShortR));
        end
        fprintf('  [QC Sidecar Saved] %s\n', qcPaths{m});
    end

    if skipPlot
        fprintf('\nopts.skipPlot = true -> skipping figure generation.\n');
        return;
    end

    % =====================================================================
    % SETUP FOR MULTI-GROUP PLOTTING
    % =====================================================================
    plotGroups = struct();
    plotGroups(1).name        = '';
    plotGroups(1).allowedCats = 1;
    plotGroups(1).titleStr    = '(Filtered: Good F2 Only)';

    plotGroups(2).name        = '_AllExtracted';
    plotGroups(2).allowedCats = [1, 2, 3];
    plotGroups(2).titleStr    = '(Raw: All Extracted Profiles)';

    paramsToPlot = {
        'foF2',  'foF2 (POLAN Real Profile, MHz)';
        'hmF2',  'hmF2 (km)';
        'TEC',   'TEC (TECU, 10^{16} m^{-2})';
        'SlabT', 'Slab Thickness (km)'
    };

    monthNames = {'Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'};
    dtValid    = summaryDataArray{1}.dt;
    mVec       = month(dtValid);
    utHours    = hour(dtValid) + minute(dtValid)/60 + second(dtValid)/3600;

    binStep    = 0.25;
    t_edges    = 0 : binStep : 24;
    t_centers  = t_edges(1:end-1) + binStep/2;

    % =====================================================================
    % STEP 4: MULTI-MODEL DIURNAL PLOTS (OVERALL COMPARISON)
    % =====================================================================
    for g = 1:length(plotGroups)
        grpName  = plotGroups(g).name;
        grpCats  = plotGroups(g).allowedCats;
        grpTitle = plotGroups(g).titleStr;

        fprintf('\nGenerating Multi-Model Diurnal Plots for Group%s...\n', grpName);

        for pIdx = 1:size(paramsToPlot, 1)
            pField = paramsToPlot{pIdx, 1};
            pLabel = paramsToPlot{pIdx, 2};

            plotData = cell(12, numModels);
            all_y_bounds = [];

            for mo = 1:12
                idx_m = (mVec == mo);
                for m = 1:numModels
                    sD = summaryDataArray{m};
                    valid_idx = idx_m & ismember(sD.qualityCategory, grpCats);
                    t_vals = utHours(valid_idx);
                    y_vals = sD.(pField)(valid_idx);

                    if isempty(t_vals), continue; end

                    [~, bins] = histc(t_vals, t_edges);
                    p25 = nan(1, length(t_centers));
                    p50 = nan(1, length(t_centers));
                    p75 = nan(1, length(t_centers));

                    for b = 1:length(t_centers)
                        y_b = y_vals(bins == b);
                        if ~isempty(y_b)
                            p25(b) = prctile(y_b, 25);
                            p50(b) = median(y_b);
                            p75(b) = prctile(y_b, 75);
                        end
                    end

                    valid_b = ~isnan(p50);
                    plotData{mo, m} = struct('tc', t_centers(valid_b), 'p25', p25(valid_b), ...
                                             'p50', p50(valid_b), 'p75', p75(valid_b), 'valid', valid_b);

                    if any(valid_b)
                        all_y_bounds = [all_y_bounds, p25(valid_b), p75(valid_b)]; %#ok<AGROW>
                    end
                end
            end

            if ~isempty(all_y_bounds)
                y_min_bound = prctile(all_y_bounds, 2);
                y_max_bound = prctile(all_y_bounds, 98);
                y_span = y_max_bound - y_min_bound;
                if y_span == 0, y_span = 1; end

                calc_min = y_min_bound - y_span * 0.10;
                calc_max = y_max_bound + y_span * 0.15;

                if strcmp(pField, 'hmF2') || strcmp(pField, 'SlabT')
                    pYLim = [calc_min, calc_max];
                else
                    pYLim = [max(0, calc_min), calc_max];
                end
            else
                pYLim = [0, 1];
            end

            hFig = figure('Visible', 'off', 'Position', [50, 50, 2000, 1200], 'Color', 'w');
            sgtitle(sprintf('CADI %s %d - Multi-Model Diurnal Variation: %s\n%s [%s | QC %s]', ...
                sStation, targetYear, pLabel, grpTitle, runTag, qcVersion), ...
                'FontSize', 16, 'FontWeight', 'bold', 'Interpreter', 'none');

            for mo = 1:12
                ax = subplot(3, 4, mo, 'Parent', hFig);
                hold(ax, 'on'); grid(ax, 'on'); box(ax, 'on');
                title(ax, monthNames{mo}, 'Interpreter', 'none');

                for m = 1:numModels
                    if isempty(plotData{mo, m}), continue; end
                    pd = plotData{mo, m};
                    if ~any(pd.valid), continue; end

                    c_idx = mod(m-1, size(colors,1)) + 1;

                    x_patch = [pd.tc, fliplr(pd.tc)];
                    y_patch = [pd.p25, fliplr(pd.p75)];
                    patch(ax, x_patch, y_patch, colors(c_idx,:), 'FaceAlpha', 0.15, 'EdgeColor', 'none', 'HandleVisibility', 'off');
                    plot(ax, pd.tc, pd.p50, 'Color', colors(c_idx,:), 'LineWidth', 2.0, 'DisplayName', opts.models(m).label);
                end

                xlim(ax, [0, 24]);
                xticks(ax, 0:2:24);
                ylim(ax, pYLim);
                if mo == 1 || mo == 5 || mo == 9, ylabel(ax, pLabel, 'Interpreter', 'tex'); end
                if mo > 8, xlabel(ax, 'Time (UT, hours)'); end
            end
            subplot(3,4,1); legend('Location', 'best', 'Interpreter', 'none');

            outPlotPath = fullfile(metricsDir, sprintf('CADI_%s_%d_MultiModel_Diurnal_%s%s_%s.png', ...
                sStation, targetYear, pField, grpName, runTag));
            exportgraphics(hFig, outPlotPath, 'Resolution', 150);
            close(hFig);
        end
    end

    % =====================================================================
    % STEP 5: PAIRWISE COMPARISONS (BASE MODEL VS ALL OTHER MODELS)
    % =====================================================================
    if numModels > 1
        fprintf('\n====================================================================\n');
        fprintf('   STEP 5: PAIRWISE COMPARISONS (Base Model vs Others)\n');
        fprintf('====================================================================\n');

        base_sD    = summaryDataArray{1};
        base_label = opts.models(1).label;
        catNamesShort = {'C1 (Good)', 'C2 (E/Es)', 'C3 (Jagged)', 'C4 (Es Block)', 'C5 (Weak)', 'C6 (Missed)', 'TOTAL'};

        for m = 2:numModels
            comp_sD    = summaryDataArray{m};
            comp_label = opts.models(m).label;
            fprintf('Processing Pairwise: %s vs %s...\n', base_label, comp_label);

            % --- 5.1 Heatmap (Quality Category Matrix) ---
            cat_base = base_sD.qualityCategory;
            cat_comp = comp_sD.qualityCategory;

            confMat = zeros(7, 7);
            for i = 1:6
                for j = 1:6
                    confMat(i, j) = sum(cat_base == i & cat_comp == j);
                end
            end
            confMat(7, 1:6) = sum(confMat(1:6, 1:6), 1);
            confMat(1:6, 7) = sum(confMat(1:6, 1:6), 2);
            confMat(7, 7)   = sum(confMat(7, 1:6));

            hFigHM = figure('Visible', 'off', 'Position', [100, 100, 1200, 1000], 'Color', 'w');
            imagesc(confMat);
            colormap('parula'); colorbar;

            max_val = max(confMat(:));
            for i = 1:7
                for j = 1:7
                    val = confMat(i,j);
                    txtColor = 'w';
                    if val > max_val * 0.5, txtColor = 'k'; end
                    if val == 0, txtColor = [0.8 0.8 0.8]; end
                    text(j, i, num2str(val), 'HorizontalAlignment', 'center', ...
                        'Color', txtColor, 'FontWeight', 'bold', 'FontSize', 12);
                end
            end

            xticks(1:7); yticks(1:7);
            xticklabels(catNamesShort); yticklabels(catNamesShort);
            xlabel(sprintf('Compared Model: %s', comp_label), 'FontSize', 14, 'FontWeight', 'bold', 'Interpreter', 'none');
            ylabel(sprintf('Base Model: %s', base_label), 'FontSize', 14, 'FontWeight', 'bold', 'Interpreter', 'none');
            title(sprintf('Quality Category Matrix: %s vs %s [%s | QC %s]', base_label, comp_label, runTag, qcVersion), ...
                'FontSize', 16, 'Interpreter', 'none');

            hold on;
            for k = 0.5:1:7.5
                plot([0.5, 7.5], [k, k], 'k-', 'LineWidth', 0.5);
                plot([k, k], [0.5, 7.5], 'k-', 'LineWidth', 0.5);
            end
            hold off;

            outHM = fullfile(metricsDir, sprintf('Heatmap_Cat_%s_vs_%s_%s.png', base_label, comp_label, runTag));
            exportgraphics(hFigHM, outHM, 'Resolution', 150);
            close(hFigHM);

            validPair = (cat_base == 1) & (cat_comp == 1);

            % --- 5.2 ErrorHist (Histograms of Delta) ---
            hFigEH = figure('Visible', 'off', 'Position', [100, 100, 1400, 1200], 'Color', 'w');
            sgtitle(sprintf('Error Distribution: %s vs %s [%s | QC %s]', base_label, comp_label, runTag, qcVersion), ...
                'FontSize', 18, 'Interpreter', 'none');

            for pIdx = 1:size(paramsToPlot, 1)
                pField = paramsToPlot{pIdx, 1};
                pLabel = paramsToPlot{pIdx, 2};
                unitStr = regexp(pLabel, '\((.*?)\)', 'tokens');
                if ~isempty(unitStr), unitStr = ['[', unitStr{1}{1}, ']']; else, unitStr = ''; end
                if contains(unitStr, 'POLAN'), unitStr = '[MHz]'; end

                b_val = base_sD.(pField)(validPair);
                c_val = comp_sD.(pField)(validPair);

                valid_pts = isfinite(b_val) & isfinite(c_val);
                delta = b_val(valid_pts) - c_val(valid_pts);

                subplot(2, 2, pIdx);
                if ~isempty(delta)
                    histogram(delta, 100, 'FaceColor', [0.4 0.6 0.9], 'EdgeColor', 'none');
                    hold on;
                    xline(0, 'k-', 'LineWidth', 1.5);
                    xline(mean(delta), 'r--', 'LineWidth', 2.0);
                    hold off;
                    title(sprintf('\\Delta %s (Bias=%+.2f, MAE=%.2f)', pField, mean(delta), mean(abs(delta))), 'FontSize', 14);
                else
                    title(sprintf('\\Delta %s (No Valid Data)', pField), 'FontSize', 14);
                end
                xlabel(sprintf('%s - %s %s', base_label, comp_label, unitStr), 'FontSize', 12, 'Interpreter', 'none');
                ylabel('Count', 'FontSize', 12);
                grid on;
            end
            outEH = fullfile(metricsDir, sprintf('ErrorHist_%s_vs_%s_%s.png', base_label, comp_label, runTag));
            exportgraphics(hFigEH, outEH, 'Resolution', 150);
            close(hFigEH);

            % --- 5.3 Scatter (Pearson Regression) ---
            hFigScat = figure('Visible', 'off', 'Position', [100, 100, 1400, 1200], 'Color', 'w');
            sgtitle(sprintf('Regression Analysis: %s vs %s [%s | QC %s]', base_label, comp_label, runTag, qcVersion), ...
                'FontSize', 18, 'Interpreter', 'none');

            for pIdx = 1:size(paramsToPlot, 1)
                pField = paramsToPlot{pIdx, 1};
                pLabel = paramsToPlot{pIdx, 2};
                unitStr = regexp(pLabel, '\((.*?)\)', 'tokens');
                if ~isempty(unitStr), unitStr = ['[', unitStr{1}{1}, ']']; else, unitStr = ''; end
                if contains(unitStr, 'POLAN'), unitStr = '[MHz]'; end

                Y = base_sD.(pField)(validPair);
                X = comp_sD.(pField)(validPair);

                valid_pts = isfinite(X) & isfinite(Y);
                X = X(valid_pts); Y = Y(valid_pts);

                subplot(2, 2, pIdx);
                if numel(X) >= 2
                    scatter(X, Y, 4, [0.3 0.5 0.9], 'filled', 'MarkerFaceAlpha', 0.25);
                    hold on;

                    min_val = min([X; Y]); max_val = max([X; Y]);
                    plot([min_val, max_val], [min_val, max_val], '--k', 'LineWidth', 1.5);

                    p_fit = polyfit(X, Y, 1);
                    x_fit = linspace(min_val, max_val, 100);
                    plot(x_fit, polyval(p_fit, x_fit), '-r', 'LineWidth', 2.0);

                    r_val = corr(X, Y);
                    rmse_val = sqrt(mean((Y - X).^2));

                    title(sprintf('%s (R=%.3f, RMSE=%.2f)', pField, r_val, rmse_val), 'FontSize', 14);
                    xlim([min_val, max_val]); ylim([min_val, max_val]);
                    axis equal;
                else
                    title(sprintf('%s (No Valid Data)', pField), 'FontSize', 14);
                end
                xlabel(sprintf('%s %s', comp_label, unitStr), 'FontSize', 12, 'Interpreter', 'none');
                ylabel(sprintf('%s %s', base_label, unitStr), 'FontSize', 12, 'Interpreter', 'none');
                grid on;
            end
            outScat = fullfile(metricsDir, sprintf('Scatter_%s_vs_%s_%s.png', base_label, comp_label, runTag));
            exportgraphics(hFigScat, outScat, 'Resolution', 150);
            close(hFigScat);

            % --- 5.4 Pairwise Diurnal (IQR Corridors) ---
            for pIdx = 1:size(paramsToPlot, 1)
                pField = paramsToPlot{pIdx, 1};
                pLabel = paramsToPlot{pIdx, 2};

                plotData = cell(12, 2);
                all_y_bounds = [];

                for mo = 1:12
                    idx_m = (mVec == mo);
                    for pairIdx = 1:2
                        if pairIdx == 1, current_sD = base_sD; else, current_sD = comp_sD; end

                        v_idx = idx_m & (current_sD.qualityCategory == 1);
                        t_vals = utHours(v_idx);
                        y_vals = current_sD.(pField)(v_idx);

                        if isempty(t_vals), continue; end

                        [~, bins] = histc(t_vals, t_edges);
                        p25 = nan(1, length(t_centers));
                        p50 = nan(1, length(t_centers));
                        p75 = nan(1, length(t_centers));

                        for b = 1:length(t_centers)
                            y_b = y_vals(bins == b);
                            if ~isempty(y_b)
                                p25(b) = prctile(y_b, 25);
                                p50(b) = median(y_b);
                                p75(b) = prctile(y_b, 75);
                            end
                        end

                        valid_b = ~isnan(p50);
                        plotData{mo, pairIdx} = struct('tc', t_centers(valid_b), 'p25', p25(valid_b), ...
                                                 'p50', p50(valid_b), 'p75', p75(valid_b), 'valid', valid_b);

                        if any(valid_b)
                            all_y_bounds = [all_y_bounds, p25(valid_b), p75(valid_b)]; %#ok<AGROW>
                        end
                    end
                end

                if ~isempty(all_y_bounds)
                    y_min_bound = prctile(all_y_bounds, 2);
                    y_max_bound = prctile(all_y_bounds, 98);
                    y_span = y_max_bound - y_min_bound;
                    if y_span == 0, y_span = 1; end

                    calc_min = y_min_bound - y_span * 0.10;
                    calc_max = y_max_bound + y_span * 0.15;

                    if strcmp(pField, 'hmF2') || strcmp(pField, 'SlabT')
                        pYLim = [calc_min, calc_max];
                    else
                        pYLim = [max(0, calc_min), calc_max];
                    end
                else
                    pYLim = [0, 1];
                end

                hFigPD = figure('Visible', 'off', 'Position', [50, 50, 2000, 1200], 'Color', 'w');
                sgtitle(sprintf('Pairwise Diurnal %s: %s (Base) vs %s [%s | QC %s]', ...
                    pField, base_label, comp_label, runTag, qcVersion), ...
                    'FontSize', 16, 'FontWeight', 'bold', 'Interpreter', 'none');

                pairColors = [0.85 0.15 0.15; 0.15 0.35 0.85];
                pairLabels = {base_label, comp_label};

                for mo = 1:12
                    ax = subplot(3, 4, mo, 'Parent', hFigPD);
                    hold(ax, 'on'); grid(ax, 'on'); box(ax, 'on');
                    title(ax, monthNames{mo}, 'Interpreter', 'none');

                    for pairIdx = 1:2
                        if isempty(plotData{mo, pairIdx}), continue; end
                        pd = plotData{mo, pairIdx};
                        if ~any(pd.valid), continue; end

                        x_patch = [pd.tc, fliplr(pd.tc)];
                        y_patch = [pd.p25, fliplr(pd.p75)];
                        patch(ax, x_patch, y_patch, pairColors(pairIdx,:), 'FaceAlpha', 0.15, 'EdgeColor', 'none', 'HandleVisibility', 'off');
                        plot(ax, pd.tc, pd.p50, 'Color', pairColors(pairIdx,:), 'LineWidth', 2.0, 'DisplayName', pairLabels{pairIdx});
                    end

                    xlim(ax, [0, 24]);
                    xticks(ax, 0:2:24);
                    ylim(ax, pYLim);
                    if mo == 1 || mo == 5 || mo == 9, ylabel(ax, pLabel, 'Interpreter', 'tex'); end
                    if mo > 8, xlabel(ax, 'Time (UT, hours)'); end
                end
                subplot(3,4,1); legend('Location', 'best', 'Interpreter', 'none');

                outPD = fullfile(metricsDir, sprintf('Diurnal_%s_%s_vs_%s_%s.png', ...
                    pField, base_label, comp_label, runTag));
                exportgraphics(hFigPD, outPD, 'Resolution', 150);
                close(hFigPD);
            end
        end
    end

    fprintf('All metrics plots saved successfully to %s.\n', metricsDir);
end

% =========================================================================
% LOCAL HELPERS
% =========================================================================
function [qcOpts, qcVersion] = resolve_qc_opts(qcTag, opts)
    % Full set of C1-C6 thresholds (explicitly recorded in every QC Sidecar)
    qcOpts = struct( ...
        'esMinPixels',         18,   ... % C4 blanketing Es: min E-region pixels
        'esMinMaxFreqMHz',     3.2,  ... % C4 blanketing Es: min max E-region freq (MHz)
        'fRegionMinPixels',    35,   ... % C6 vs C4/C5: min F-region pixels
        'eAsF2_maxHmF2',       165,  ... % C2 E/Es-as-F2: max hmF2 (km)
        'eAsF2_maxVMean',      160,  ... % C2 E/Es-as-F2: max mean virtual height (km)
        'eAsF2_maxVSpan',      30,   ... % C2 E/Es-as-F2: max virtual height span (km)
        'maxJumpUp',           45,   ... % C3 geometry: max upward jump (km)
        'maxJumpDn',           -18,  ... % C3 geometry: max downward jump (km)
        'maxRoughness',        30,   ... % C3 geometry: max negative-diff sum (km)
        'maxHmF2',             520,  ... % C3 POLAN: max hmF2 (km)
        'minHScale',           5,    ... % C3 POLAN: min scale height (km)
        'maxHScale',           120,  ... % C3 POLAN: max scale height (km)
        'minSlabT',            10,   ... % C3 POLAN: min slab thickness (km)
        'maxSlabT',            600,  ... % C3 POLAN: max slab thickness (km)
        'minPtsV',             4,    ... % C3 QC v2.0: min ScaleV points
        'minFreqBins',         3,    ... % C3 QC v2.0: min unique frequency bins
        'maxFoF2DiffMHz',      0.5,  ... % C3 QC v2.0: max |foF2_unet - foF2| (MHz)
        'minPtsR',             [],   ... % C3 optional: min ScaleR points ([] = disabled)
        'enableFreqBinCheck',  true, ...
        'enableFoF2DiffCheck', true);

    if strcmpi(qcTag, 'qc1')
        qcVersion = 'v1.0';
        qcOpts.minPtsV             = 1;
        qcOpts.minFreqBins         = 1;
        qcOpts.maxFoF2DiffMHz      = Inf;
        qcOpts.enableFreqBinCheck  = false;
        qcOpts.enableFoF2DiffCheck = false;
    elseif strcmpi(qcTag, 'qc2')
        qcVersion = 'v2.0';
    else
        qcVersion = sprintf('custom-%s', qcTag);
    end

    if isfield(opts, 'qcVersion') && ~isempty(opts.qcVersion)
        qcVersion = char(string(opts.qcVersion));
    end

    % Apply any user-supplied field overrides in opts.qc
    if isfield(opts, 'qc') && isstruct(opts.qc)
        flds = fieldnames(opts.qc);
        for k = 1:numel(flds)
            fn = flds{k};
            if isfield(qcOpts, fn)
                if strcmp(fn, 'minPtsR') || ~isempty(opts.qc.(fn))
                    qcOpts.(fn) = opts.qc.(fn);
                end
            else
                qcOpts.(fn) = opts.qc.(fn);
            end
        end
    end
end

function val = get_opt(opts, name, defaultVal)
    if isfield(opts, name) && ~isempty(opts.(name))
        val = opts.(name);
    else
        val = defaultVal;
    end
end

function tag = normalize_tag(rawTag, defaultTag)
    tag = strtrim(char(string(rawTag)));
    while ~isempty(tag) && tag(1) == '_'
        tag = tag(2:end);
    end
    if isempty(tag)
        tag = defaultTag;
    end
end

function h = compute_fnames_hash(fNames)
    if isempty(fNames)
        h = 0;
        return;
    end
    cAll = double(char(strjoin(string(fNames(:)), '|')));
    idx  = 1:numel(cAll);
    h    = mod(sum(cAll .* mod(idx, 1000003)), 9007199254740991);
end
