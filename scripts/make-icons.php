<?php
// Erzeugt PWA-Icons mit PHP GD.
// Aufruf: php make-icons.php <zielordner> <logo-oder-leer> <name> <hintergrundfarbe-hex>
if ($argc < 5) { fwrite(STDERR, "Aufruf: make-icons.php <ziel> <logo|-> <name> <farbe>\n"); exit(1); }
[$_, $dir, $logo, $name, $hex] = $argv;
if (!is_dir($dir) && !mkdir($dir, 0755, true)) { fwrite(STDERR, "Ordner nicht anlegbar\n"); exit(1); }
$hex = ltrim($hex, '#');
$rgb = [hexdec(substr($hex, 0, 2)), hexdec(substr($hex, 2, 2)), hexdec(substr($hex, 4, 2))];

$src = null;
if ($logo !== '-' && is_file($logo)) {
    $src = @imagecreatefromstring(file_get_contents($logo));
    if (!$src) { fwrite(STDERR, "Logo nicht lesbar: $logo\n"); exit(1); }
}

function make($size, $rgb, $src, $name, $pad) {
    $im = imagecreatetruecolor($size, $size);
    imagealphablending($im, true);
    imagefill($im, 0, 0, imagecolorallocate($im, $rgb[0], $rgb[1], $rgb[2]));
    if ($src) {
        $inner = (int)($size * (1 - 2 * $pad));
        $sw = imagesx($src); $sh = imagesy($src);
        $k = min($inner / $sw, $inner / $sh);
        $w = (int)($sw * $k); $h = (int)($sh * $k);
        imagecopyresampled($im, $src, (int)(($size - $w) / 2), (int)(($size - $h) / 2), 0, 0, $w, $h, $sw, $sh);
    } else {
        // Ohne Logo: weißer Anfangsbuchstabe, groß skaliert
        $ch = strtoupper(mb_substr($name, 0, 1)) ?: 'T';
        $font = 5; $cw = imagefontwidth($font); $chh = imagefontheight($font);
        $tmp = imagecreatetruecolor($cw, $chh);
        imagefill($tmp, 0, 0, imagecolorallocate($tmp, $rgb[0], $rgb[1], $rgb[2]));
        imagestring($tmp, $font, 0, 0, $ch, imagecolorallocate($tmp, 255, 255, 255));
        $k = $size * 0.5 / $chh; $w = (int)($cw * $k); $h = (int)($chh * $k);
        imagecopyresized($im, $tmp, (int)(($size - $w) / 2), (int)(($size - $h) / 2), 0, 0, $w, $h, $cw, $chh);
    }
    return $im;
}
foreach ([['icon-192.png', 192, 0.15], ['icon-512.png', 512, 0.15],
          ['apple-touch-icon.png', 180, 0.12], ['icon-maskable-512.png', 512, 0.28]] as [$f, $s, $p]) {
    imagepng(make($s, $rgb, $src, $name, $p), "$dir/$f");
}
echo "Icons erzeugt in $dir\n";
