clear; clc;

dataset_dir = 'N:\cadi_synced_out';
strategy    = '3ch_noisy_only';
model_out   = fullfile(dataset_dir, 'cadi_unet_3ch_noisy_only.mat');

[trainedNet, trainInfo, splitData] = cadi_train_unet(dataset_dir, model_out, strategy);

evalResults = cadi_evaluate_model_profile('N:/cadi_synced_out/cadi_unet_3ch_noisy_only.mat',0.5,15,'center');