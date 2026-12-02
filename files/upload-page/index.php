<?php
// Temporäre Upload-Seite für osTicket-Plugins und Sprachpakete (.phar).
// Wird nur mit "osticket-upload on" aktiv, nur im internen Netz erreichbar und schaltet sich selbst ab.
declare(strict_types=1);
header('X-Frame-Options: DENY');
header('Cache-Control: no-store');

$statePath = getenv('UPLOAD_STATE') ?: ($_SERVER['UPLOAD_STATE'] ?? '/var/lib/osticket-upload/state.php');
if (function_exists('opcache_invalidate')) @opcache_invalidate($statePath, true);   // Zustand nie aus dem Cache lesen
$state = is_file($statePath) ? (include $statePath) : null;
$ip = $_SERVER['REMOTE_ADDR'] ?? '?';

function page(string $body, int $code = 200): never {
    http_response_code($code);
    echo '<!doctype html><html lang="de"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">'
       . '<title>osTicket Upload</title><style>body{font:16px system-ui,sans-serif;max-width:34rem;margin:2rem auto;padding:0 1rem}'
       . 'label{display:block;margin:.8rem 0 .2rem}input,select,button{font:inherit;padding:.5rem;width:100%;box-sizing:border-box}'
       . 'button{margin-top:1rem;cursor:pointer}.ok{background:#e6f4ea;padding:.7rem}.err{background:#fde8e8;padding:.7rem}</style></head><body>'
       . '<h1>osTicket Upload</h1>' . $body . '</body></html>';
    exit;
}
function logline(array $st, string $msg): void {
    @file_put_contents($st['log'] ?? '/var/log/osticket-upload.log',
        date('c') . ' ' . ($_SERVER['REMOTE_ADDR'] ?? '?') . ' ' . $msg . "\n", FILE_APPEND);
}

if (!$state || ($state['expires'] ?? 0) < time()) {
    page('<p class="err">Der Upload ist deaktiviert. Im Container mit <code>osticket-upload on</code> einschalten.</p>', 403);
}

$failFile = dirname($statePath) . '/fails.json';
$fails = is_file($failFile) ? (json_decode((string)file_get_contents($failFile), true) ?: []) : [];
$locked = ($fails['count'] ?? 0) >= 5 && (time() - ($fails['last'] ?? 0)) < 600;

$form = '<form method="post" enctype="multipart/form-data">'
      . '<label>Passwort</label><input type="password" name="pw" required autocomplete="off">'
      . '<label>Ziel</label><select name="target"><option value="plugins">Plugin (include/plugins)</option>'
      . '<option value="i18n">Sprachpaket (include/i18n)</option></select>'
      . '<label>Datei (.phar)</label><input type="file" name="file" accept=".phar" required>'
      . '<button type="submit">Hochladen</button></form>'
      . '<p><small>Gültig noch ' . max(1, (int)ceil((($state['expires']) - time()) / 60)) . ' Minuten.</small></p>';

if ($_SERVER['REQUEST_METHOD'] !== 'POST') page($form);

if ($locked) {
    logline($state, 'GESPERRT (zu viele Fehlversuche)');
    page('<p class="err">Zu viele Fehlversuche. Bitte 10 Minuten warten.</p>' . $form, 429);
}
if (!password_verify((string)($_POST['pw'] ?? ''), (string)$state['hash'])) {
    $fails = ['count' => ($fails['count'] ?? 0) + 1, 'last' => time()];
    @file_put_contents($failFile, json_encode($fails));
    logline($state, 'Falsches Passwort');
    sleep(2);
    page('<p class="err">Falsches Passwort.</p>' . $form, 403);
}
@unlink($failFile);

$target = ($_POST['target'] ?? '') === 'i18n' ? 'i18n' : 'plugins';
$dir = $state[$target];
$f = $_FILES['file'] ?? null;
$fail = function (string $m) use ($state, $form): never {
    logline($state, 'Abgelehnt: ' . $m);
    page('<p class="err">' . htmlspecialchars($m) . '</p>' . $form, 400);
};
if (!$f || $f['error'] !== UPLOAD_ERR_OK) $fail('Upload fehlgeschlagen (Fehlercode ' . ($f['error'] ?? '?') . '; evtl. Datei zu groß).');
$name = basename((string)$f['name']);
if (!preg_match('/^[A-Za-z0-9][A-Za-z0-9._-]{0,100}\.phar$/', $name)) $fail('Ungültiger Dateiname. Erlaubt: Buchstaben, Ziffern, . _ - und Endung .phar');
if ($f['size'] < 100) $fail('Datei ist leer oder zu klein.');

$tmp = dirname($statePath) . '/tmp-' . bin2hex(random_bytes(6)) . '.phar';
if (!move_uploaded_file($f['tmp_name'], $tmp)) $fail('Datei konnte nicht zwischengespeichert werden.');
try {
    $p = new Phar($tmp);
    if (count($p) < 1) throw new Exception('Archiv ist leer');
} catch (Throwable $e) {
    @unlink($tmp);
    $fail('Keine gültige Phar-Datei.');
}
unset($p);

$dest = rtrim($dir, '/') . '/' . $name;
$note = '';
if (file_exists($dest)) {
    $bak = $dest . '.bak-' . date('Ymd-His');
    if (!@rename($dest, $bak)) { @unlink($tmp); $fail('Vorhandene Datei konnte nicht gesichert werden.'); }
    $note = ' Die vorherige Datei wurde als ' . htmlspecialchars(basename($bak)) . ' aufgehoben.';
}
if (!@copy($tmp, $dest)) { @unlink($tmp); $fail('Schreiben in den Zielordner fehlgeschlagen (Rechte?).'); }
@unlink($tmp);
@chmod($dest, 0644);
logline($state, "OK $target/$name (" . $f['size'] . ' Bytes)');
page('<p class="ok">' . htmlspecialchars($name) . ' wurde nach ' . htmlspecialchars($target) . ' hochgeladen.' . $note
   . '</p><p>Nächster Schritt in osTicket: Admin-Bereich → Verwalten → Plugins bzw. Sprachen.</p>' . $form);
