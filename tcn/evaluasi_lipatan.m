function metrik = evaluasi_lipatan(yBenar, yPred)
% Hitung confusion matrix, accuracy, precision/recall/F1 per kelas, dan
% balanced accuracy dari label kategorikal (kelas sama & urutan sama).

kelas = categories(yBenar);
nKelas = numel(kelas);

C = confusionmat(yBenar, yPred, 'Order', kelas);

precision = zeros(nKelas, 1);
recall = zeros(nKelas, 1);
f1 = zeros(nKelas, 1);
for k = 1:nKelas
    TP = C(k,k);
    FP = sum(C(:,k)) - TP;
    FN = sum(C(k,:)) - TP;
    precision(k) = TP / max(TP + FP, eps);
    recall(k) = TP / max(TP + FN, eps);
    f1(k) = 2 * precision(k) * recall(k) / max(precision(k) + recall(k), eps);
end

metrik = struct();
metrik.kelas = kelas;
metrik.confusion_matrix = C;
metrik.accuracy = sum(diag(C)) / sum(C(:));
metrik.precision = precision;
metrik.recall = recall;
metrik.f1 = f1;
metrik.balanced_accuracy = mean(recall);

end
