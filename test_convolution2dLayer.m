% Analyze first Conv2D layer channel weights and training history across all 6 U-Net models
clear; clc;

models = {
    '6ch_combined',   'N:\cadi_proc\cadi_unet_6ch_combined.mat';
    '3ch_noisy_only', 'N:\cadi_proc\cadi_unet_3ch_noisy_only.mat';
    '3ch_mixed',      'N:\cadi_proc\cadi_unet_3ch_mixed.mat';
    '3ch_filtered',   'N:\cadi_proc\cadi_unet_3ch_filtered.mat';
    '1ch_noisy_only', 'N:\cadi_proc\cadi_unet_1ch_noisy_only.mat';
    '1ch_mixed',      'N:\cadi_proc\cadi_unet_1ch_mixed.mat'
    };

for i = 1:size(models, 1)
    mName = models{i, 1};
    mPath = models{i, 2};
    if ~isfile(mPath)
        fprintf('=== %s: FILE NOT FOUND ===\n', mName);
        continue;
    end

    S = load(mPath, 'trainedNet', 'trainInfo', 'splitData', 'strategy', 'input_size');
    netObj = S.trainedNet;

    % 1. Find the first Convolution2DLayer and extract weights
    W = [];
    firstConvName = '';
    layers = netObj.Layers;
    for l = 1:numel(layers)
        if isa(layers(l), 'nnet.cnn.layer.Convolution2DLayer')
            W = gather(extractdata(layers(l).Weights));
            firstConvName = layers(l).Name;
            break;
        end
    end

    fprintf('\n============================================================\n');
    fprintf('MODEL: %s | Strategy: %s | InputSize: %s\n', ...
        mName, S.strategy, mat2str(S.input_size));
    % fprintf('Split (sessions): Train=%d | Val=%d | Test=%d\n', ...
    %     numel(S.splitData.train_orig), numel(S.splitData.val_orig), numel(S.splitData.test_orig));

    if isfield(S.splitData, 'train_orig')
        fprintf('Split (sessions): Train=%d | Val=%d | Test=%d\n', ...
            numel(S.splitData.train_orig), numel(S.splitData.val_orig), numel(S.splitData.test_orig));
    else
        fn_sp = fieldnames(S.splitData);
        fprintf('Split fields: %s\n', strjoin(fn_sp, ', '));
        for k_sp = 1:numel(fn_sp)
            val_sp = S.splitData.(fn_sp{k_sp});
            if iscell(val_sp) || isnumeric(val_sp)
                fprintf('  %s = %d\n', fn_sp{k_sp}, numel(val_sp));
            end
        end
    end

    % 2. Extract training history metrics from deep.TrainingInfo
    ti = S.trainInfo;
    if isprop(ti, 'StopReason')
        fprintf('StopReason: %s\n', string(ti.StopReason));
    end
    if isprop(ti, 'TrainingHistory') && ~isempty(ti.TrainingHistory)
        th = ti.TrainingHistory;
        maxEp = max(th.Epoch);
        maxIt = max(th.Iteration);
        finalTrainLoss = th.Loss(end);
        fprintf('Training  : Epochs=%d | Iterations=%d | Final Train Loss=%.5f\n', ...
            maxEp, maxIt, finalTrainLoss);
    end
    % if isprop(ti, 'ValidationHistory') && ~isempty(ti.ValidationHistory)
    %     vh = ti.ValidationHistory;
    %     [bestValLoss, bestIdx] = min(vh.Loss);
    %     bestEp = vh.Epoch(bestIdx);
    %     bestIt = vh.Iteration(bestIdx);
    %     fprintf('Validation: Best Val Loss=%.5f (at Epoch %d, Iter %d) | Final Val Loss=%.5f\n', ...
    %         bestValLoss, bestEp, bestIt, vh.Loss(end));
    % end

    if isprop(ti, 'ValidationHistory') && ~isempty(ti.ValidationHistory)
        vh = ti.ValidationHistory;
        [bestValLoss, bestIdx] = min(vh.Loss);
        bestIt = vh.Iteration(bestIdx);
        if ismember('Epoch', vh.Properties.VariableNames)
            bestEp = vh.Epoch(bestIdx);
        elseif isprop(ti, 'TrainingHistory') && ~isempty(ti.TrainingHistory)
            [~, epIdx] = min(abs(ti.TrainingHistory.Iteration - bestIt));
            bestEp = ti.TrainingHistory.Epoch(epIdx);
        else
            bestEp = NaN;
        end
        fprintf('Validation: Best Val Loss=%.5f (at Epoch %g, Iter %d) | Final Val Loss=%.5f\n', ...
            bestValLoss, bestEp, bestIt, vh.Loss(end));
    end

    % 3. Compute per-channel weight norms (L2, L1, RMS)
    if isempty(W)
        fprintf('WARNING: Convolution2DLayer not found.\n');
        continue;
    end

    % W size: [kh, kw, nChIn, nFilt]
    nCh = size(W, 3);
    chL2  = zeros(1, nCh);
    chL1  = zeros(1, nCh);
    chRMS = zeros(1, nCh);
    for c = 1:nCh
        wc = double(W(:, :, c, :));
        chL2(c)  = norm(wc(:), 2);
        chL1(c)  = norm(wc(:), 1);
        chRMS(c) = rms(wc(:));
    end

    chShareL2 = 100 * chL2 / sum(chL2);
    chShareL1 = 100 * chL1 / sum(chL1);

    fprintf('First Conv Layer: %s | W size: %s\n', firstConvName, mat2str(size(W)));
    for c = 1:nCh
        fprintf('  Ch %d: L2=%.4f (%5.1f%%) | L1=%.4f (%5.1f%%) | RMS=%.5f\n', ...
            c, chL2(c), chShareL2(c), chL1(c), chShareL1(c), chRMS(c));
    end
    if nCh == 6
        fprintf('  --> Group Ch 1-3 (Filtered): L2=%.1f%% | L1=%.1f%%\n', ...
            sum(chShareL2(1:3)), sum(chShareL1(1:3)));
        fprintf('  --> Group Ch 4-6 (Raw/Orig): L2=%.1f%% | L1=%.1f%%\n', ...
            sum(chShareL2(4:6)), sum(chShareL1(4:6)));
    end
end