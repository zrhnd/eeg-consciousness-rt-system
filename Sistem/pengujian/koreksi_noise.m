function [y, dikoreksi] = koreksi_noise(t, y, batasS)
% Label yang berpindah lalu kembali ke label semula dalam < batasS detik
% dianggap noise dan dikembalikan ke label semula
y = y(:); dikoreksi = false(size(y));
for i = 2:numel(y)
    j = find(y(1:i-1) == y(i), 1, 'last');              % keputusan terakhir berlabel sama
    if ~isempty(j) && j < i - 1 && t(i) - t(j+1) < batasS - 1e-6   % toleransi pembulatan
        y(j+1:i-1) = y(i);
        dikoreksi(j+1:i-1) = true;
    end
end
end
