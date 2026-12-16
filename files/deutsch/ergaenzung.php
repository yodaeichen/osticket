<?php
// Ergänzt fehlende Übersetzungen im Sprachpaket (Dashboard-Legende, Zeitspannen ...).
// Aufruf: php -d phar.readonly=0 ergaenzung.php <de.phar | Verzeichnis> [--dry-run]
// Vorhandene Übersetzungen bleiben unverändert; nur fehlende bzw. unübersetzte Texte werden ergänzt.
$pack = $argv[1] ?? '';
$dry = in_array('--dry-run', $argv, true);
$extra = array(
    'created' => 'erstellt', 'closed' => 'geschlossen', 'collab' => 'Mitbearbeiter',
    'deleted' => 'gelöscht', 'edited' => 'bearbeitet', 'linked' => 'verknüpft',
    'merged' => 'zusammengeführt', 'overdue' => 'überfällig', 'referred' => 'weitergeleitet',
    'reopened' => 'wieder geöffnet', 'unlinked' => 'Verknüpfung gelöst',
    'assigned' => 'zugewiesen', 'transferred' => 'transferiert',
    'Up to today' => 'Bis heute', 'One Week' => 'Eine Woche', 'Two Weeks' => 'Zwei Wochen',
    'One Month' => 'Ein Monat', 'One Quarter' => 'Ein Quartal',
);
$sub = 'LC_MESSAGES/messages.mo.php';
$isPhar = is_file($pack);
$path = $isPhar ? 'phar://' . $pack . '/' . $sub : rtrim($pack, '/') . '/' . $sub;
$src = @file_get_contents($path);
if ($src === false) { fwrite(STDERR, "Übersetzungsdatei nicht gefunden: $sub\n"); exit(2); }
$table = eval('?>' . $src);
if (!is_array($table)) { fwrite(STDERR, "Übersetzungsdatei nicht lesbar.\n"); exit(2); }
$n = 0;
foreach ($extra as $k => $v) {
    if (!isset($table[$k]) || $table[$k] === '' || $table[$k] === $k) { $table[$k] = $v; $n++; }
}
if ($n && !$dry) {
    $out = sprintf('<?php return %s;', var_export($table, true));
    if ($isPhar) { $p = new Phar($pack); $p[$sub] = $out; }
    else file_put_contents($path, $out);
}
echo $n, "\n";
