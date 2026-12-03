function gambar_lapisan_tcn(berkasModel)
M = load(berkasModel, 'netTerlatih');
figure('Position', [100 100 520 900]);
plot(M.netTerlatih);
title('Arsitektur TCN (model final)');
end
