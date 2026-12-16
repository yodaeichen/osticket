<?php
/*
 * Zeiterfassung für osTicket (Agentenbereich: /scp/zeit.php)
 * Teil von yodaeichen/osticket – wird von "osticket-zeit --apply" installiert.
 * Eigene Tabellen: <Präfix>zeit_project, zeit_entry, zeit_timer (werden angelegt bzw. automatisch erweitert).
 * Hilfethemen von osTicket werden automatisch als Projekte/Aufgaben übernommen.
 */
require('staff.inc.php');
if (!$thisstaff || !$thisstaff->isStaff()) { Http::redirect('login.php'); exit; }
@date_default_timezone_set(($cfg && $cfg->getTimezone()) ? $cfg->getTimezone() : 'Europe/Berlin');

/* ---------- Hilfsfunktionen ---------- */
function zt($n) { return TABLE_PREFIX . 'zeit_' . $n; }
function h($s) { return htmlspecialchars((string)$s, ENT_QUOTES, 'UTF-8'); }
function q($s) { return db_input((string)$s); }
function rows($sql) { $o = array(); $r = db_query($sql); while ($r && ($x = db_fetch_array($r))) $o[] = $x; return $o; }
function row1($sql) { $r = rows($sql); return $r ? $r[0] : null; }
function hm($min) { $min = (int)$min; return sprintf('%d:%02d', intdiv($min, 60), $min % 60); }
function dec($min) { return number_format($min / 60, 2, ',', '.'); }
function eur($v) { return number_format((float)$v, 2, ',', '.') . ' €'; }
function de_date($d) { return $d ? date('d.m.Y', strtotime($d)) : ''; }
function flash($m, $ok = true) { $_SESSION['zeit_msg'] = array($m, $ok); }
function go($qs = '') { Http::redirect('zeit.php' . ($qs ? '?' . $qs : '')); exit; }
function short($s, $n = 60) { return mb_strimwidth(trim(preg_replace('/\s+/', ' ', (string)$s)), 0, $n, '…'); }
function places() { return array('remote' => 'Remote', 'vorort' => 'Vor Ort', 'telefon' => 'Telefon', 'buero' => 'Büro / intern'); }

function parse_minutes($s) {
    $s = strtolower(trim($s)); $s = str_replace(',', '.', $s);
    if ($s === '') return 0;
    if (preg_match('/^(\d+):(\d{1,2})$/', $s, $m)) return $m[1] * 60 + $m[2];
    if (preg_match('/^(\d+(?:\.\d+)?)\s*h(?:\s*(\d+)\s*(?:m|min)?)?$/', $s, $m)) return (int)round($m[1] * 60) + (isset($m[2]) ? (int)$m[2] : 0);
    if (preg_match('/^(\d+)\s*(m|min)$/', $s, $m)) return (int)$m[1];
    if (preg_match('/^\d+(\.\d+)?$/', $s)) return strpos($s, '.') !== false ? (int)round($s * 60) : (int)$s; // "1.5" = Stunden, "90" = Minuten
    return 0;
}
function valid_date($d) { return preg_match('/^\d{4}-\d{2}-\d{2}$/', $d) && checkdate((int)substr($d, 5, 2), (int)substr($d, 8, 2), (int)substr($d, 0, 4)); }
function csv_cell($v) { $v = (string)$v; if ($v !== '' && strpos("=+-@\t\r", $v[0]) !== false) $v = "'" . $v; return '"' . str_replace('"', '""', $v) . '"'; }

function ticket_by_number($nr) {
    $nr = trim($nr, " #\t");
    if ($nr === '') return null;
    return row1("SELECT ticket_id, number FROM " . TICKET_TABLE . " WHERE number=" . q($nr) . " LIMIT 1");
}
function tdisp($e) {   // Ticket-Anzeige: "#Nr – Kurztitel" oder freier Text
    if (!empty($e['tnum'])) return '#' . $e['tnum'] . (!empty($e['tsubject']) ? ' – ' . short($e['tsubject'], 50) : '');
    return (string)@$e['ticket_text'];
}

/* ---------- Datenbank anlegen / erweitern ---------- */
function col_exists($t, $c) { $r = db_query("SHOW COLUMNS FROM $t LIKE '$c'"); return $r && db_num_rows($r) > 0; }
function add_col($t, $c, $def) { if (!col_exists($t, $c)) db_query("ALTER TABLE $t ADD COLUMN $c $def"); }

function zeit_schema() {
    if (!empty($_SESSION['zeit_schema']) && $_SESSION['zeit_schema'] == 3) return;
    $r = db_query("SHOW TABLES LIKE '" . str_replace('_', '\\_', zt('entry')) . "'");
    $fresh = !($r && db_num_rows($r));
    db_query("CREATE TABLE IF NOT EXISTS " . zt('project') . " (id INT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
        name VARCHAR(120) NOT NULL, customer VARCHAR(120) NOT NULL DEFAULT '', rate DECIMAL(8,2) NOT NULL DEFAULT 0,
        billable TINYINT(1) NOT NULL DEFAULT 0, active TINYINT(1) NOT NULL DEFAULT 1, created DATETIME NOT NULL
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");
    db_query("CREATE TABLE IF NOT EXISTS " . zt('entry') . " (id INT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
        staff_id INT UNSIGNED NOT NULL, project_id INT UNSIGNED NOT NULL, ticket_id INT UNSIGNED NULL,
        work_date DATE NOT NULL, minutes INT UNSIGNED NOT NULL, billable TINYINT(1) NOT NULL DEFAULT 0,
        rate DECIMAL(8,2) NOT NULL DEFAULT 0, place VARCHAR(20) NOT NULL DEFAULT 'remote', note TEXT NULL,
        created DATETIME NOT NULL, KEY k_date (work_date), KEY k_proj (project_id), KEY k_staff (staff_id), KEY k_ticket (ticket_id)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");
    db_query("CREATE TABLE IF NOT EXISTS " . zt('timer') . " (staff_id INT UNSIGNED NOT NULL PRIMARY KEY,
        project_id INT UNSIGNED NOT NULL, ticket_id INT UNSIGNED NULL, place VARCHAR(20) NOT NULL DEFAULT 'remote',
        note VARCHAR(255) NOT NULL DEFAULT '', started_ts BIGINT UNSIGNED NOT NULL
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");
    // Erweiterungen ab 1.6.0 (bestehende Daten bleiben erhalten)
    add_col(zt('project'), 'topic_id', 'INT UNSIGNED NULL');
    add_col(zt('entry'), 'project_text', "VARCHAR(160) NOT NULL DEFAULT ''");
    add_col(zt('entry'), 'ticket_text', "VARCHAR(160) NOT NULL DEFAULT ''");
    add_col(zt('timer'), 'billable', 'TINYINT(1) NOT NULL DEFAULT 0');
    add_col(zt('timer'), 'project_text', "VARCHAR(160) NOT NULL DEFAULT ''");
    add_col(zt('timer'), 'ticket_text', "VARCHAR(160) NOT NULL DEFAULT ''");
    if ($fresh) db_query("INSERT INTO " . zt('project') . " (name, customer, rate, billable, active, created) VALUES ('Support / Tickets', '', 0, 0, 1, NOW())");
    // Online-Zeit (ab 1.9.0): Sekunden aktiver Nutzung je Agent und Tag
    db_query("CREATE TABLE IF NOT EXISTS " . zt('presence') . " (staff_id INT UNSIGNED NOT NULL, day DATE NOT NULL,
        seconds INT UNSIGNED NOT NULL DEFAULT 0, first_ts BIGINT UNSIGNED NOT NULL DEFAULT 0, last_ts BIGINT UNSIGNED NOT NULL DEFAULT 0,
        PRIMARY KEY (staff_id, day)) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");
    $_SESSION['zeit_schema'] = 3;
}
zeit_schema();

/* ---------- Schnittstellen für die Ticketübersicht (Herzschlag und Wochenübersicht) ---------- */
if (isset($_GET['api'])) {
    $meId = (int)$thisstaff->getId();
    if ($_GET['api'] == 'hb') {            // Herzschlag: zählt aktive Nutzungszeit (max. 150 s pro Schlag)
        $now = time(); $day = date('Y-m-d');
        $p = row1("SELECT seconds, last_ts FROM " . zt('presence') . " WHERE staff_id=$meId AND day='$day'");
        if (!$p) db_query("INSERT IGNORE INTO " . zt('presence') . " (staff_id, day, seconds, first_ts, last_ts) VALUES ($meId, '$day', 0, $now, $now)");
        else {
            $gap = $now - (int)$p['last_ts'];
            $add = ($gap > 0 && $gap <= 150) ? $gap : 0;
            db_query("UPDATE " . zt('presence') . " SET seconds=seconds+$add, last_ts=$now WHERE staff_id=$meId AND day='$day'");
        }
        header('Cache-Control: no-store'); http_response_code(204); exit;
    }
    if ($_GET['api'] == 'week') {          // HTML-Baustein: gebuchte Zeit und Online-Zeit je Agent
        $mon = date('Y-m-d', strtotime('monday this week')); $sun = date('Y-m-d', strtotime('sunday this week')); $today = date('Y-m-d');
        $book = array(); $on = array();
        foreach (rows("SELECT staff_id, SUM(minutes) m, SUM(CASE WHEN work_date='$today' THEN minutes ELSE 0 END) t FROM " . zt('entry') . " WHERE work_date BETWEEN '$mon' AND '$sun' GROUP BY staff_id") as $r) $book[$r['staff_id']] = $r;
        foreach (rows("SELECT staff_id, SUM(seconds) s, SUM(CASE WHEN day='$today' THEN seconds ELSE 0 END) t FROM " . zt('presence') . " WHERE day BETWEEN '$mon' AND '$sun' GROUP BY staff_id") as $r) $on[$r['staff_id']] = $r;
        $first = row1("SELECT MIN(day) d FROM " . zt('presence'));
        $out = '<h3 style="margin:0 0 6px">Zeiten diese Woche <span style="font-weight:normal;font-size:12px;color:#666">(' . de_date($mon) . ' – ' . de_date($sun) . ')</span></h3>'
            . '<div style="overflow-x:auto"><table class="list" width="100%" style="margin:0"><thead><tr><th>Agent</th><th style="text-align:right">Gebucht heute</th><th style="text-align:right">Gebucht Woche</th><th style="text-align:right">Online heute</th><th style="text-align:right">Online Woche</th></tr></thead><tbody>';
        $sumB = $sumO = 0;
        foreach (rows("SELECT staff_id, CONCAT(firstname,' ',lastname) AS name FROM " . STAFF_TABLE . " WHERE isactive=1" . ($thisstaff->isAdmin() ? "" : " AND staff_id=$meId") . " ORDER BY firstname, lastname") as $st) {
            $id = $st['staff_id']; $bm = (int)@$book[$id]['m']; $bt = (int)@$book[$id]['t']; $os = (int)@$on[$id]['s']; $ot = (int)@$on[$id]['t'];
            if (!$bm && !$os && $id != $meId) continue;
            $sumB += $bm; $sumO += $os;
            $out .= '<tr' . ($id == $meId ? ' style="font-weight:bold"' : '') . '><td>' . h($st['name']) . '</td><td style="text-align:right">' . ($bt ? hm($bt) . ' h' : '–') . '</td><td style="text-align:right">' . ($bm ? hm($bm) . ' h' : '–')
                . '</td><td style="text-align:right">' . ($ot ? hm(intdiv($ot, 60)) . ' h' : '–') . '</td><td style="text-align:right">' . ($os ? hm(intdiv($os, 60)) . ' h' : '–') . '</td></tr>';
        }
        if ($thisstaff->isAdmin()) $out .= '<tr style="background:#f2f2f2"><td><b>Summe</b></td><td></td><td style="text-align:right"><b>' . hm($sumB) . ' h</b></td><td></td><td style="text-align:right"><b>' . hm(intdiv($sumO, 60)) . ' h</b></td></tr>';
        $out .= '</tbody></table></div>'
            . '<p style="margin:4px 0 0;font-size:12px;color:#666">Online = aktive Nutzung des Ticketsystems (Seite offen und bedient)'
            . ($first && $first['d'] ? ', gemessen seit ' . de_date($first['d']) : '') . '. <a href="zeit.php?tab=report">Zur Auswertung</a></p>';
        header('Content-Type: text/html; charset=utf-8'); header('Cache-Control: no-store'); echo $out; exit;
    }
    http_response_code(404); exit;
}

/* Hilfethemen von osTicket automatisch als Projekte/Aufgaben übernehmen */
function topic_path($t, $id, $depth = 0) {
    if (!isset($t[$id]) || $depth > 6) return '';
    $p = $t[$id]['topic_pid'] ? topic_path($t, $t[$id]['topic_pid'], $depth + 1) : '';
    return ($p !== '' ? $p . ' / ' : '') . $t[$id]['topic'];
}
function sync_topics() {
    $t = array();
    foreach (rows("SELECT topic_id, topic_pid, topic, flags FROM " . TOPIC_TABLE) as $r) $t[$r['topic_id']] = $r;
    $have = array();
    foreach (rows("SELECT id, name, active, topic_id FROM " . zt('project') . " WHERE topic_id IS NOT NULL") as $p) $have[$p['topic_id']] = $p;
    foreach ($t as $id => $r) {
        $name = mb_substr(topic_path($t, $id), 0, 120);
        $active = (($r['flags'] & 2) && !($r['flags'] & 4)) ? 1 : 0;
        if (!isset($have[$id])) {
            db_query("INSERT INTO " . zt('project') . " (name, customer, rate, billable, active, created, topic_id) VALUES (" . q($name) . ", '', 0, 0, $active, NOW(), " . (int)$id . ")");
        } else {
            if ($have[$id]['name'] !== $name) db_query("UPDATE " . zt('project') . " SET name=" . q($name) . " WHERE id=" . (int)$have[$id]['id']);
            if (!$active && $have[$id]['active']) db_query("UPDATE " . zt('project') . " SET active=0 WHERE id=" . (int)$have[$id]['id']);
        }
    }
    foreach ($have as $id => $p) if (!isset($t[$id]) && $p['active']) db_query("UPDATE " . zt('project') . " SET active=0 WHERE id=" . (int)$p['id']);
}

$me = (int)$thisstaff->getId();
$isAdmin = $thisstaff->isAdmin();
$ztab = isset($_GET['tab']) ? $_GET['tab'] : 'book';
if (!in_array($ztab, array('book', 'report', 'projects'))) $ztab = 'book';
if (!isset($_GET['csv'])) sync_topics();

/* Projekt und Ticket aus dem Formular lesen (Auswahl oder Freifeld; das Freifeld hat Vorrang) */
function read_target() {
    $o = array('err' => '', 'pid' => 0, 'ptxt' => '', 'proj' => null, 'tid' => 0, 'ttxt' => '');
    $ptxt = trim($_POST['project_text']);
    if ($ptxt !== '') { $o['ptxt'] = mb_substr($ptxt, 0, 160); }
    else {
        $o['pid'] = (int)$_POST['project_id'];
        $o['proj'] = $o['pid'] ? row1("SELECT * FROM " . zt('project') . " WHERE id=" . $o['pid']) : null;
        if (!$o['proj']) $o['err'] = 'Bitte ein Projekt / eine Aufgabe wählen oder frei eintragen.';
    }
    $ttxt = trim($_POST['ticket_text']);
    if ($ttxt !== '') {
        $tk = ticket_by_number($ttxt);
        if ($tk) $o['tid'] = (int)$tk['ticket_id']; else $o['ttxt'] = mb_substr($ttxt, 0, 160);
    } elseif ((int)$_POST['ticket_id']) {
        $tk = row1("SELECT ticket_id FROM " . TICKET_TABLE . " WHERE ticket_id=" . (int)$_POST['ticket_id']);
        if ($tk) $o['tid'] = (int)$tk['ticket_id'];
    }
    return $o;
}

/* ---------- Aktionen (POST) ---------- */
if ($_SERVER['REQUEST_METHOD'] == 'POST') {
    $do = isset($_POST['do']) ? $_POST['do'] : '';
    foreach (array('id', 'work_date', 'project_id', 'project_text', 'ticket_id', 'ticket_text', 'place', 'note', 'duration', 'name', 'customer', 'rate') as $k) if (!isset($_POST[$k])) $_POST[$k] = '';
    if ($do == 'save_entry') {
        $id = (int)$_POST['id'];
        $date = $_POST['work_date'];
        $place = array_key_exists($_POST['place'], places()) ? $_POST['place'] : 'remote';
        $note = trim($_POST['note']);
        $billable = !empty($_POST['billable']) ? 1 : 0;
        $minutes = parse_minutes($_POST['duration']);
        $T = read_target();
        $err = $T['err'];
        if (!valid_date($date)) $err = $err ?: 'Ungültiges Datum.';
        if ($minutes < 1 || $minutes > 1440) $err = $err ?: 'Bitte eine Dauer angeben, z. B. 1:30, 90 oder 1,5 (Stunden).';
        if ($err) { flash($err, false); go($id ? 'edit=' . $id : ''); }
        $tid = $T['tid'] ? $T['tid'] : 'NULL';
        if ($id) {
            $old = row1("SELECT * FROM " . zt('entry') . " WHERE id=" . $id);
            if (!$old || ($old['staff_id'] != $me && !$isAdmin)) { flash('Keine Berechtigung.', false); go(); }
            $rate = $T['proj'] ? (($old['project_id'] == $T['pid']) ? $old['rate'] : $T['proj']['rate']) : 0;
            db_query("UPDATE " . zt('entry') . " SET project_id=" . $T['pid'] . ", project_text=" . q($T['ptxt']) . ", ticket_id=$tid, ticket_text=" . q($T['ttxt']) . ",
                work_date=" . q($date) . ", minutes=$minutes, billable=$billable, rate=" . (float)$rate . ", place=" . q($place) . ", note=" . q($note) . " WHERE id=$id");
            flash('Buchung gespeichert.');
        } else {
            db_query("INSERT INTO " . zt('entry') . " (staff_id, project_id, project_text, ticket_id, ticket_text, work_date, minutes, billable, rate, place, note, created)
                VALUES ($me, " . $T['pid'] . ", " . q($T['ptxt']) . ", $tid, " . q($T['ttxt']) . ", " . q($date) . ", $minutes, $billable, " . ($T['proj'] ? (float)$T['proj']['rate'] : 0) . ", " . q($place) . ", " . q($note) . ", NOW())");
            flash('Gebucht: ' . hm($minutes) . ' h.');
        }
        go();
    } elseif ($do == 'timer_start') {
        $T = read_target();
        if ($T['err']) { flash($T['err'], false); go(); }
        $place = array_key_exists($_POST['place'], places()) ? $_POST['place'] : 'remote';
        db_query("REPLACE INTO " . zt('timer') . " (staff_id, project_id, project_text, ticket_id, ticket_text, place, note, billable, started_ts)
            VALUES ($me, " . $T['pid'] . ", " . q($T['ptxt']) . ", " . ($T['tid'] ? $T['tid'] : 'NULL') . ", " . q($T['ttxt']) . ", " . q($place) . ", " . q(mb_substr(trim($_POST['note']), 0, 255)) . ", " . (!empty($_POST['billable']) ? 1 : 0) . ", " . time() . ")");
        flash('Timer gestartet.');
        go();
    } elseif ($do == 'timer_stop') {
        $t = row1("SELECT * FROM " . zt('timer') . " WHERE staff_id=" . $me);
        if (!$t) { flash('Es läuft kein Timer.', false); go(); }
        $minutes = max(1, (int)ceil((time() - $t['started_ts']) / 60));
        $rate = 0;
        if ($t['project_id']) { $pr = row1("SELECT rate FROM " . zt('project') . " WHERE id=" . (int)$t['project_id']); $rate = $pr ? (float)$pr['rate'] : 0; }
        db_query("INSERT INTO " . zt('entry') . " (staff_id, project_id, project_text, ticket_id, ticket_text, work_date, minutes, billable, rate, place, note, created)
            VALUES ($me, " . (int)$t['project_id'] . ", " . q($t['project_text']) . ", " . ($t['ticket_id'] ? (int)$t['ticket_id'] : 'NULL') . ", " . q($t['ticket_text']) . ", " .
            q(date('Y-m-d', $t['started_ts'])) . ", $minutes, " . (int)$t['billable'] . ", $rate, " . q($t['place']) . ", " . q($t['note']) . ", NOW())");
        db_query("DELETE FROM " . zt('timer') . " WHERE staff_id=" . $me);
        flash('Gebucht: ' . hm($minutes) . ' h.');
        go();
    } elseif ($do == 'timer_cancel') {
        db_query("DELETE FROM " . zt('timer') . " WHERE staff_id=" . $me);
        flash('Timer verworfen.');
        go();
    } elseif ($do == 'del_entry') {
        $id = (int)$_POST['id'];
        $old = row1("SELECT staff_id FROM " . zt('entry') . " WHERE id=" . $id);
        if ($old && ($old['staff_id'] == $me || $isAdmin)) { db_query("DELETE FROM " . zt('entry') . " WHERE id=" . $id); flash('Buchung gelöscht.'); }
        else flash('Keine Berechtigung.', false);
        go();
    } elseif ($do == 'save_project') {
        if (!$isAdmin) { flash('Nur Administratoren dürfen Projekte verwalten.', false); go('tab=projects'); }
        $id = (int)$_POST['id'];
        $old = $id ? row1("SELECT * FROM " . zt('project') . " WHERE id=$id") : null;
        $name = trim($_POST['name']);
        if ($old && $old['topic_id'] !== null) $name = $old['name'];   // Name von Hilfethemen kommt aus osTicket
        $rate = (float)str_replace(',', '.', $_POST['rate']);
        if ($name === '') { flash('Bitte einen Namen eingeben.', false); go('tab=projects'); }
        $vals = "name=" . q(mb_substr($name, 0, 120)) . ", customer=" . q(mb_substr(trim($_POST['customer']), 0, 120)) .
                ", rate=" . max(0, $rate) . ", active=" . (!empty($_POST['active']) ? 1 : 0);
        if ($id) db_query("UPDATE " . zt('project') . " SET $vals WHERE id=$id");
        else db_query("INSERT INTO " . zt('project') . " SET $vals, billable=0, created=NOW()");
        flash('Gespeichert. Der Stundensatz gilt für neue Buchungen; bestehende behalten ihren Satz.');
        go('tab=projects');
    }
    go();
}

/* ---------- Auswertung: Filter und Abfragen ---------- */
function report_filter() {
    $from = isset($_GET['from']) && valid_date($_GET['from']) ? $_GET['from'] : date('Y') . '-01-01';
    $to = isset($_GET['to']) && valid_date($_GET['to']) ? $_GET['to'] : date('Y') . '-12-31';
    $w = array("e.work_date BETWEEN " . q($from) . " AND " . q($to));
    $p = (int)@$_GET['project'];
    if ($p > 0) $w[] = "e.project_id=$p"; elseif ($p < 0) $w[] = "e.project_id=0";
    global $isAdmin, $me;
    $s = $isAdmin ? (int)@$_GET['staff'] : (int)$me; if ($s) $w[] = "e.staff_id=$s";
    $b = isset($_GET['billable']) ? $_GET['billable'] : '';
    if ($b === '1' || $b === '0') $w[] = "e.billable=" . (int)$b;
    return array($from, $to, $p, $s, $b, implode(' AND ', $w));
}
function entry_sql($where, $order = 'e.work_date DESC, e.id DESC', $limit = '') {
    return "SELECT e.*, IF(e.project_id=0, e.project_text, p.name) AS project, COALESCE(p.customer,'') AS customer,
        CONCAT(s.firstname,' ',s.lastname) AS person, t.number AS tnum, c.subject AS tsubject
        FROM " . zt('entry') . " e LEFT JOIN " . zt('project') . " p ON p.id=e.project_id
        LEFT JOIN " . STAFF_TABLE . " s ON s.staff_id=e.staff_id
        LEFT JOIN " . TICKET_TABLE . " t ON t.ticket_id=e.ticket_id
        LEFT JOIN " . TABLE_PREFIX . "ticket__cdata c ON c.ticket_id=e.ticket_id
        WHERE $where ORDER BY $order $limit";
}
if ($ztab == 'report' && isset($_GET['csv'])) {
    list($from, $to, $p, $s, $b, $where) = report_filter();
    header('Content-Type: text/csv; charset=utf-8');
    header('Content-Disposition: attachment; filename="zeiterfassung_' . $from . '_' . $to . '.csv"');
    echo "\xEF\xBB\xBF";
    echo implode(';', array('Datum', 'Person', 'Projekt / Aufgabe', 'Kunde', 'Ticket', 'Ticket-Betreff', 'Ort', 'Dauer (h:mm)', 'Stunden (dezimal)', 'Abrechenbar', 'Stundensatz', 'Betrag', 'Notiz')) . "\r\n";
    $pl = places();
    foreach (rows(entry_sql($where, 'e.work_date, e.id')) as $e) {
        $amount = $e['billable'] ? $e['minutes'] / 60 * $e['rate'] : 0;
        echo implode(';', array(csv_cell(de_date($e['work_date'])), csv_cell($e['person']), csv_cell($e['project']), csv_cell($e['customer']),
            csv_cell($e['tnum'] ? $e['tnum'] : $e['ticket_text']), csv_cell($e['tsubject']), csv_cell(isset($pl[$e['place']]) ? $pl[$e['place']] : $e['place']), csv_cell(hm($e['minutes'])),
            csv_cell(dec($e['minutes'])), csv_cell($e['billable'] ? 'ja' : 'nein'), csv_cell(number_format($e['rate'], 2, ',', '')),
            csv_cell(number_format($amount, 2, ',', '')), csv_cell(preg_replace('/\s+/', ' ', $e['note'])))) . "\r\n";
    }
    exit;
}

/* ---------- Seite ---------- */
require(STAFFINC_DIR . 'header.inc.php');
$projects = rows("SELECT * FROM " . zt('project') . " ORDER BY active DESC, name");
$pl = places();
function project_options($projects, $sel = 0, $withFree = false) {
    $o = '<option value="">– wählen –</option>';
    if ($withFree) $o .= '<option value="-1"' . ($sel < 0 ? ' selected' : '') . '>(nur freie Einträge)</option>';
    foreach (array(0 => 'Projekte / Aufgaben', 1 => 'Hilfethemen') as $isTopic => $label) {
        $g = '';
        foreach ($projects as $p) {
            if ((($p['topic_id'] !== null) ? 1 : 0) != $isTopic) continue;
            if (!$p['active'] && $p['id'] != $sel) continue;
            $g .= '<option value="' . $p['id'] . '"' . ($p['id'] == $sel ? ' selected' : '') . '>' . h($p['name'] . ($p['customer'] ? ' (' . $p['customer'] . ')' : '') . ($p['active'] ? '' : ' [inaktiv]')) . '</option>';
        }
        if ($g !== '') $o .= '<optgroup label="' . $label . '">' . $g . '</optgroup>';
    }
    return $o;
}
function place_options($pl, $sel = 'remote') {
    $o = '';
    foreach ($pl as $k => $v) $o .= '<option value="' . $k . '"' . ($k == $sel ? ' selected' : '') . '>' . h($v) . '</option>';
    return $o;
}
?>
<style>
 .zeit-tabs a { display:inline-block; padding:7px 14px; margin:0 4px 8px 0; border:1px solid #ccc; border-radius:3px; background:#f5f5f5; text-decoration:none; }
 .zeit-tabs a.on { background:#1f4e79; color:#fff; border-color:#1f4e79; }
 .zeit-box { background:#f9f9f9; border:1px solid #ddd; border-radius:4px; padding:12px 14px; margin:0 0 16px; }
 .zeit-grid { display:grid; grid-template-columns:repeat(auto-fit,minmax(220px,1fr)); gap:10px 14px; }
 .zeit-grid label { display:block; font-weight:bold; font-size:12px; margin-bottom:3px; }
 .zeit-grid input[type=text], .zeit-grid input[type=date], .zeit-grid select, .zeit-grid textarea { width:100%; box-sizing:border-box; }
 .zeit-grid .hint { font-weight:normal; color:#777; }
 .zeit-msg { padding:9px 12px; margin:0 0 14px; border-radius:3px; }
 .zeit-msg.ok { background:#e8f5e9; border:1px solid #a5d6a7; } .zeit-msg.err { background:#fdecea; border:1px solid #f5a8a0; }
 .zeit-scroll { overflow-x:auto; } .zeit table.list td, .zeit table.list th { white-space:nowrap; }
 .zeit td.num, .zeit th.num { text-align:right; } .zeit tr.sub td { background:#eef3f8; font-weight:bold; } .zeit tr.tot td { background:#dfe8f1; font-weight:bold; }
 .zeit .btnrow { display:flex; flex-wrap:wrap; gap:8px; margin-top:10px; align-items:stretch; }
 .zeit .btnrow .button, .zeit .btnrow a.button, .zeit .btnrow button { margin:0 !important; min-height:40px; display:inline-flex; align-items:center; justify-content:center; box-sizing:border-box; padding:0 14px; text-decoration:none; }
 .zeit table.list { background:#fff; width:auto; min-width:100%; }
 .zeit table.zwrap { display:table !important; width:100% !important; min-width:0; table-layout:auto; overflow:visible; }
 .zeit table.zwrap td, .zeit table.zwrap th { white-space:normal !important; overflow-wrap:break-word; vertical-align:top; padding:5px 6px; font-size:13px; }
 .zeit table.zwrap td.nw, .zeit table.zwrap th.nw { white-space:nowrap !important; overflow-wrap:normal; }
 @media (max-width:720px) {
  .zeit table.zwrap thead { display:none; }
  .zeit table.zwrap, .zeit table.zwrap tbody { display:block !important; }
  .zeit table.zwrap tr { display:block; margin:0 0 10px; border:1px solid #cfd8e3; border-radius:4px; background:#fff; padding:4px 0; }
  .zeit table.zwrap td { display:block; background:transparent !important; border:0 !important; padding:2px 10px; white-space:normal !important; text-align:left !important; }
  .zeit table.zwrap td[data-l]::before { content:attr(data-l) ": "; color:#777; font-weight:normal; }
  .zeit table.zwrap td:empty { display:none; }
 }
 .zeit-timer { background:#fff8e1; border-color:#f0d58a; }
</style>
<div class="zeit">
<h2>Zeiterfassung</h2>
<div class="zeit-tabs">
 <a href="zeit.php" class="<?php echo $ztab == 'book' ? 'on' : ''; ?>">Buchen</a>
 <a href="zeit.php?tab=report" class="<?php echo $ztab == 'report' ? 'on' : ''; ?>">Auswertung</a>
 <?php if ($isAdmin) { ?><a href="zeit.php?tab=projects" class="<?php echo $ztab == 'projects' ? 'on' : ''; ?>">Projekte</a><?php } ?>
</div>
<?php
if (!empty($_SESSION['zeit_msg'])) {
    list($m, $ok) = $_SESSION['zeit_msg']; unset($_SESSION['zeit_msg']);
    echo '<div class="zeit-msg ' . ($ok ? 'ok' : 'err') . '">' . h($m) . '</div>';
}

/* ===== Tab: Buchen ===== */
if ($ztab == 'book') {
    $edit = null;
    if (!empty($_GET['edit'])) {
        $edit = row1(entry_sql("e.id=" . (int)$_GET['edit']));
        if ($edit && $edit['staff_id'] != $me && !$isAdmin) $edit = null;
    }
    $prefTid = $edit ? (int)$edit['ticket_id'] : (int)@$_GET['tid'];
    $timer = row1("SELECT t.*, IF(t.project_id=0, t.project_text, p.name) AS pname, tk.number AS tnum, c.subject AS tsubject
        FROM " . zt('timer') . " t LEFT JOIN " . zt('project') . " p ON p.id=t.project_id
        LEFT JOIN " . TICKET_TABLE . " tk ON tk.ticket_id=t.ticket_id LEFT JOIN " . TABLE_PREFIX . "ticket__cdata c ON c.ticket_id=t.ticket_id WHERE t.staff_id=" . $me);
    // Tickets zur Auswahl: die zuletzt aktiven Tickets aus Abteilungen mit Zugriff (Admins: alle) plus die eigenen
    $cond = '1=1';
    if (!$isAdmin) {
        $depts = method_exists($thisstaff, 'getDepts') ? array_map('intval', (array)$thisstaff->getDepts()) : array();
        $cond = "t.staff_id=$me" . ($depts ? " OR t.dept_id IN (" . implode(',', $depts) . ")" : '');
    }
    $tickets = rows("SELECT t.ticket_id, t.number, t.topic_id, c.subject, s.state FROM " . TICKET_TABLE . " t
        LEFT JOIN " . TABLE_PREFIX . "ticket__cdata c ON c.ticket_id=t.ticket_id LEFT JOIN " . TABLE_PREFIX . "ticket_status s ON s.id=t.status_id
        WHERE ($cond) ORDER BY (s.state='open') DESC, t.lastupdate DESC LIMIT 200");
    $ticketIds = array(); foreach ($tickets as $t) $ticketIds[$t['ticket_id']] = 1;
    if ($prefTid && !isset($ticketIds[$prefTid])) {
        $x = row1("SELECT t.ticket_id, t.number, t.topic_id, c.subject, s.state FROM " . TICKET_TABLE . " t LEFT JOIN " . TABLE_PREFIX . "ticket__cdata c ON c.ticket_id=t.ticket_id
            LEFT JOIN " . TABLE_PREFIX . "ticket_status s ON s.id=t.status_id WHERE t.ticket_id=$prefTid");
        if ($x) array_unshift($tickets, $x);
    }
    $topicProj = array(); foreach ($projects as $p) if ($p['topic_id'] !== null) $topicProj[$p['topic_id']] = $p['id'];
    $projSel = $edit ? (int)$edit['project_id'] : 0;
    if (!$edit && $prefTid) foreach ($tickets as $t) if ($t['ticket_id'] == $prefTid && isset($topicProj[$t['topic_id']])) $projSel = $topicProj[$t['topic_id']];
    if ($timer) { ?>
<form method="post" action="zeit.php" class="zeit-box zeit-timer"><?php csrf_token(); ?>
 <input type="hidden" name="do" value="timer_stop">
 <strong>⏱ Timer läuft</strong> seit <?php echo date('H:i', $timer['started_ts']); ?> Uhr –
 <?php echo h($timer['pname']); $td = tdisp(array('tnum' => $timer['tnum'], 'tsubject' => $timer['tsubject'], 'ticket_text' => $timer['ticket_text'])); if ($td !== '') echo ', Ticket ' . h($td); ?>
 (<span id="zeit-elapsed" data-start="<?php echo (int)$timer['started_ts']; ?>"></span>)
 <div class="btnrow"><button type="submit" class="button">Stoppen und buchen</button>
 <button type="submit" name="do" value="timer_cancel" class="button" onclick="return confirm('Timer verwerfen, ohne zu buchen?');">Verwerfen</button></div>
</form>
<script>(function(){var e=document.getElementById('zeit-elapsed');if(!e)return;var s=+e.dataset.start;function t(){var d=Math.max(0,Math.floor(Date.now()/1000)-s),h=Math.floor(d/3600),m=Math.floor(d%3600/60);e.textContent=h+':'+('0'+m).slice(-2)+' h';}t();setInterval(t,15000);})();</script>
<?php } ?>
<form method="post" action="zeit.php" class="zeit-box"><?php csrf_token(); ?>
 <input type="hidden" name="do" value="save_entry"><input type="hidden" name="id" value="<?php echo $edit ? (int)$edit['id'] : 0; ?>">
 <h3 style="margin-top:0"><?php echo $edit ? 'Buchung bearbeiten' : 'Zeit buchen'; ?></h3>
 <div class="zeit-grid">
  <div><label>Datum</label><input type="date" name="work_date" value="<?php echo h($edit ? $edit['work_date'] : date('Y-m-d')); ?>" required></div>
  <div><label>Dauer <span class="hint">(1:30 · 90 · 1,5)</span></label><input type="text" name="duration" inputmode="decimal" autocomplete="off" placeholder="z. B. 1:30"
      value="<?php echo $edit ? h(hm($edit['minutes'])) : ''; ?>"></div>
  <div><label>Projekt / Aufgabe</label><select name="project_id" id="zt-project"><?php echo project_options($projects, $projSel); ?></select></div>
  <div><label>… oder frei eintragen <span class="hint">(hat Vorrang)</span></label><input type="text" name="project_text" maxlength="160" autocomplete="off" placeholder="z. B. Vereinsarbeit, Fahrzeit"
      value="<?php echo h($edit && !$edit['project_id'] ? $edit['project_text'] : ''); ?>"></div>
  <div><label>Ticket</label><select name="ticket_id" id="zt-ticket"><option value="">– kein Ticket –</option>
   <?php foreach ($tickets as $t) echo '<option value="' . (int)$t['ticket_id'] . '" data-pid="' . (int)@$topicProj[$t['topic_id']] . '"' . ($t['ticket_id'] == $prefTid ? ' selected' : '') . '>#' . h($t['number']) . ($t['subject'] ? ' – ' . h(short($t['subject'], 55)) : '') . ($t['state'] && $t['state'] != 'open' ? ' (' . h($t['state']) . ')' : '') . '</option>'; ?>
  </select></div>
  <div><label>… oder Nummer / Text frei <span class="hint">(hat Vorrang)</span></label><input type="text" name="ticket_text" maxlength="160" autocomplete="off" placeholder="z. B. 874265 oder Beschreibung"
      value="<?php echo h($edit ? $edit['ticket_text'] : ''); ?>"></div>
  <div><label>Ort</label><select name="place"><?php echo place_options($pl, $edit ? $edit['place'] : 'remote'); ?></select></div>
  <div><label>&nbsp;</label><label style="font-weight:normal"><input type="checkbox" name="billable" value="1" <?php echo ($edit && $edit['billable']) ? 'checked' : ''; ?>> abrechenbar</label></div>
  <div style="grid-column:1/-1"><label>Notiz / was wurde gemacht</label><textarea name="note" rows="2"><?php echo h($edit ? $edit['note'] : ''); ?></textarea></div>
 </div>
 <div class="btnrow">
  <button type="submit" class="button"><?php echo $edit ? 'Speichern' : 'Buchen'; ?></button>
  <?php if (!$edit && !$timer) { ?><button type="submit" name="do" value="timer_start" class="button" title="Startet die Uhr mit den oben gewählten Angaben (die Dauer wird beim Stoppen berechnet)">⏱ Timer starten</button><?php } ?>
  <?php if ($edit) { ?><a href="zeit.php" class="button">Abbrechen</a><?php } ?>
 </div>
 <p style="margin:8px 0 0;color:#777;font-size:12px">Beim Ticket wird das passende Hilfethema automatisch als Projekt vorgeschlagen. Freie Einträge haben keinen Stundensatz (Betrag 0 €).</p>
</form>
<script>(function(){var p=document.getElementById('zt-project'),t=document.getElementById('zt-ticket');if(!p||!t)return;
 p.addEventListener('change',function(){p.dataset.auto='0';});
 t.addEventListener('change',function(){var o=t.options[t.selectedIndex],id=o&&o.dataset?o.dataset.pid:'';if(id&&id!=='0'&&(!p.value||p.dataset.auto==='1')){p.value=id;p.dataset.auto='1';}});})();</script>
<h3>Letzte Buchungen</h3>
<?php
    $mine = !$isAdmin || !isset($_GET['all']);
    $list = rows(entry_sql($mine ? "e.staff_id=$me" : '1=1', 'e.work_date DESC, e.id DESC', 'LIMIT 40'));
    if ($isAdmin) echo '<p><a href="zeit.php' . ($mine ? '?all=1' : '') . '">' . ($mine ? 'Alle Buchungen des Teams zeigen' : 'Nur meine zeigen') . '</a></p>';
    if (!$list) echo '<p><em>Noch keine Buchungen.</em></p>'; else { ?>
<div><table class="list zwrap" width="100%"><thead><tr><th>Datum</th><?php if (!$mine) echo '<th>Person</th>'; ?><th>Projekt / Aufgabe</th><th>Ticket</th><th class="num nw">Dauer</th><th class="nw">Ort</th><th class="nw">Abr.</th><th>Notiz</th><th></th></tr></thead><tbody>
<?php foreach ($list as $e) { $can = ($e['staff_id'] == $me || $isAdmin); ?>
<tr><td data-l="Datum" class="nw"><?php echo de_date($e['work_date']); ?></td><?php if (!$mine) echo '<td data-l="Person">' . h($e['person']) . '</td>'; ?>
 <td data-l="Projekt"><?php echo h($e['project']); ?></td><td data-l="Ticket"><?php echo h(tdisp($e)); ?></td>
 <td data-l="Dauer" class="num nw"><?php echo hm($e['minutes']); ?></td><td data-l="Ort" class="nw"><?php echo h(isset($pl[$e['place']]) ? $pl[$e['place']] : $e['place']); ?></td>
 <td data-l="Abrechenbar" class="nw"><?php echo $e['billable'] ? 'ja' : 'nein'; ?></td>
 <td data-l="Notiz"><?php echo h(short($e['note'], 120)); ?></td>
 <td class="nw"><?php if ($can) { ?><a href="zeit.php?edit=<?php echo (int)$e['id']; ?>">ändern</a>
  <form method="post" action="zeit.php" style="display:inline" onsubmit="return confirm('Buchung löschen?');"><?php csrf_token(); ?>
  <input type="hidden" name="do" value="del_entry"><input type="hidden" name="id" value="<?php echo (int)$e['id']; ?>">
  <button type="submit" style="background:none;border:0;color:#b00;cursor:pointer;padding:0 0 0 8px">löschen</button></form><?php } ?></td></tr>
<?php } ?></tbody></table></div>
<?php } }

/* ===== Tab: Auswertung ===== */
if ($ztab == 'report') {
    list($from, $to, $p, $s, $b, $where) = report_filter();
    $staffList = rows("SELECT staff_id, CONCAT(firstname,' ',lastname) AS name FROM " . STAFF_TABLE . " ORDER BY firstname, lastname");
    $qs = http_build_query(array('tab' => 'report', 'from' => $from, 'to' => $to, 'project' => $p, 'staff' => $s, 'billable' => $b));
    ?>
<form method="get" action="zeit.php" class="zeit-box"><input type="hidden" name="tab" value="report">
 <div class="zeit-grid">
  <div><label>Von</label><input type="date" name="from" value="<?php echo h($from); ?>"></div>
  <div><label>Bis</label><input type="date" name="to" value="<?php echo h($to); ?>"></div>
  <div><label>Projekt / Aufgabe</label><select name="project"><option value="0">alle</option><?php echo preg_replace('/^<option value="">[^<]*<\/option>/', '', project_options($projects, $p, true)); ?></select></div>
  <?php if ($isAdmin) { ?><div><label>Person</label><select name="staff"><option value="0">alle</option><?php foreach ($staffList as $st) echo '<option value="' . $st['staff_id'] . '"' . ($st['staff_id'] == $s ? ' selected' : '') . '>' . h($st['name']) . '</option>'; ?></select></div><?php } ?>
  <div><label>Abrechenbar</label><select name="billable"><option value="">alle</option><option value="1"<?php echo $b === '1' ? ' selected' : ''; ?>>nur abrechenbar</option><option value="0"<?php echo $b === '0' ? ' selected' : ''; ?>>nur intern</option></select></div>
 </div>
 <div class="btnrow"><button type="submit" class="button">Auswerten</button>
  <a class="button" href="zeit.php?<?php echo h($qs); ?>&amp;csv=1">CSV-Export (Excel)</a>
  <a class="button" href="zeit.php?tab=report&amp;from=<?php echo date('Y'); ?>-01-01&amp;to=<?php echo date('Y'); ?>-12-31">Dieses Jahr</a>
  <a class="button" href="zeit.php?tab=report&amp;from=<?php echo date('Y') - 1; ?>-01-01&amp;to=<?php echo date('Y') - 1; ?>-12-31">Letztes Jahr</a></div>
</form>
<?php
    // Online-Zeit (aktive Nutzung) im gewählten Zeitraum; Nicht-Admins nur eigene Werte (s. report_filter)
    $pw = "p.day BETWEEN " . q($from) . " AND " . q($to) . ($s ? " AND p.staff_id=$s" : "");
    $bw = "work_date BETWEEN " . q($from) . " AND " . q($to) . ($s ? " AND staff_id=$s" : '');
    $onl = rows("SELECT p.staff_id, CONCAT(s.firstname,' ',s.lastname) AS person, SUM(p.seconds) AS sec, COUNT(*) AS days
        FROM " . zt('presence') . " p LEFT JOIN " . STAFF_TABLE . " s ON s.staff_id=p.staff_id WHERE $pw GROUP BY p.staff_id, person ORDER BY person");
    $bk = array(); foreach (rows("SELECT staff_id, SUM(minutes) AS m FROM " . zt('entry') . " WHERE $bw GROUP BY staff_id") as $r) $bk[$r['staff_id']] = (int)$r['m'];
    $pfirst = row1("SELECT MIN(day) AS d FROM " . zt('presence'));
    echo '<h3>Online-Zeit (aktive Nutzung des Ticketsystems)</h3>';
    if (!$onl) echo '<p><em>Im gewählten Zeitraum liegen keine Online-Zeiten vor' . ($pfirst && $pfirst['d'] ? ' (gemessen seit ' . de_date($pfirst['d']) . ')' : '') . '.</em></p>'; else { $to_s = 0; $to_b = 0; ?>
<div><table class="list zwrap" width="100%"><thead><tr><th>Person</th><th class="num nw">Aktive Tage</th><th class="num nw">Online</th><th class="num nw">Ø je Tag</th><th class="num nw">Gebucht</th><th class="num nw">Gebucht / Online</th></tr></thead><tbody>
<?php foreach ($onl as $r) { $mins = intdiv((int)$r['sec'], 60); $bb = (int)@$bk[$r["staff_id"]]; $to_s += $mins; $to_b += $bb; ?>
<tr><td data-l="Person"><?php echo h($r['person']); ?></td><td data-l="Aktive Tage" class="num nw"><?php echo (int)$r['days']; ?></td><td data-l="Online" class="num nw"><?php echo hm($mins); ?> h</td><td data-l="Ø je Tag" class="num nw"><?php echo hm($r['days'] ? intdiv($mins, $r['days']) : 0); ?> h</td><td data-l="Gebucht" class="num nw"><?php echo hm($bb); ?> h</td><td data-l="Gebucht / Online" class="num nw"><?php echo $mins ? round($bb * 100 / $mins) . ' %' : '–'; ?></td></tr>
<?php } if (count($onl) > 1) { ?><tr class="tot"><td>Gesamt</td><td></td><td class="num nw"><?php echo hm($to_s); ?> h</td><td></td><td class="num nw"><?php echo hm($to_b); ?> h</td><td class="num nw"><?php echo $to_s ? round($to_b * 100 / $to_s) . ' %' : '–'; ?></td></tr><?php } ?>
</tbody></table></div>
<p style="font-size:12px;color:#666;margin:4px 0 0">Online = Seite sichtbar und in den letzten 2 Minuten bedient; gemessen seit <?php echo $pfirst && $pfirst['d'] ? de_date($pfirst['d']) : '–'; ?>. „Gebucht“ zählt alle Buchungen der Person im Zeitraum (Projekt- und Abrechenbar-Filter gelten dafür nicht).</p>
<?php $days = rows("SELECT p.day, p.seconds, p.first_ts, p.last_ts, CONCAT(s.firstname,' ',s.lastname) AS person FROM " . zt('presence') . " p LEFT JOIN " . STAFF_TABLE . " s ON s.staff_id=p.staff_id WHERE $pw ORDER BY p.day DESC, person LIMIT 120"); ?>
<h4>Online je Tag</h4>
<div><table class="list zwrap" width="100%"><thead><tr><th>Datum</th><?php if ($isAdmin) echo '<th>Person</th>'; ?><th class="nw">Erste Aktivität</th><th class="nw">Letzte Aktivität</th><th class="num nw">Online</th></tr></thead><tbody>
<?php foreach ($days as $d) { ?><tr><td data-l="Datum" class="nw"><?php echo de_date($d['day']); ?></td><?php if ($isAdmin) echo '<td data-l="Person">' . h($d['person']) . '</td>'; ?><td data-l="Erste Aktivität" class="nw"><?php echo date('H:i', (int)$d['first_ts']); ?></td><td data-l="Letzte Aktivität" class="nw"><?php echo date('H:i', (int)$d['last_ts']); ?></td><td data-l="Online" class="num nw"><?php echo hm(intdiv((int)$d['seconds'], 60)); ?> h</td></tr>
<?php } ?></tbody></table></div>
<?php } ?>
<?php
    $sum = rows("SELECT e.project_id, IF(e.project_id=0, e.project_text, '') AS ptxt, e.staff_id,
        IF(e.project_id=0, CONCAT('Frei: ', e.project_text), p.name) AS project, COALESCE(p.customer,'') AS customer, CONCAT(s.firstname,' ',s.lastname) AS person,
        SUM(e.minutes) AS min, SUM(IF(e.billable,e.minutes,0)) AS bmin, SUM(IF(e.billable,e.minutes*e.rate/60,0)) AS amount
        FROM " . zt('entry') . " e LEFT JOIN " . zt('project') . " p ON p.id=e.project_id LEFT JOIN " . STAFF_TABLE . " s ON s.staff_id=e.staff_id
        WHERE $where GROUP BY e.project_id, ptxt, e.staff_id ORDER BY project, person");
    if (!$sum) echo '<p><em>Keine Buchungen im gewählten Zeitraum.</em></p>'; else {
        $byProj = array(); foreach ($sum as $r) $byProj[$r['project_id'] . '|' . $r['ptxt']][] = $r;
        $tm = $tb = 0; $ta = 0.0; ?>
<h3>Summen je Projekt / Aufgabe und Person</h3>
<div class="zeit-scroll"><table class="list" width="100%"><thead><tr><th>Projekt / Person</th><th class="num">Stunden</th><th class="num">h:mm</th><th class="num">davon abrechenbar</th><th class="num">Betrag</th></tr></thead><tbody>
<?php foreach ($byProj as $rowsP) { $pm = $pb = 0; $pa = 0.0; foreach ($rowsP as $r) { $pm += $r['min']; $pb += $r['bmin']; $pa += $r['amount']; } $tm += $pm; $tb += $pb; $ta += $pa; ?>
<tr class="sub"><td><?php echo h($rowsP[0]['project'] . ($rowsP[0]['customer'] ? ' (' . $rowsP[0]['customer'] . ')' : '')); ?></td><td class="num"><?php echo dec($pm); ?></td><td class="num"><?php echo hm($pm); ?></td><td class="num"><?php echo dec($pb); ?></td><td class="num"><?php echo eur($pa); ?></td></tr>
<?php foreach ($rowsP as $r) { ?><tr><td style="padding-left:24px"><?php echo h($r['person']); ?></td><td class="num"><?php echo dec($r['min']); ?></td><td class="num"><?php echo hm($r['min']); ?></td><td class="num"><?php echo dec($r['bmin']); ?></td><td class="num"><?php echo eur($r['amount']); ?></td></tr><?php } } ?>
<tr class="tot"><td>Gesamt</td><td class="num"><?php echo dec($tm); ?></td><td class="num"><?php echo hm($tm); ?></td><td class="num"><?php echo dec($tb); ?></td><td class="num"><?php echo eur($ta); ?></td></tr>
</tbody></table></div>
<?php
        $mon = rows("SELECT DATE_FORMAT(e.work_date,'%Y-%m') AS m, SUM(e.minutes) AS min, SUM(IF(e.billable,e.minutes*e.rate/60,0)) AS amount
            FROM " . zt('entry') . " e WHERE $where GROUP BY m ORDER BY m"); ?>
<h3>Je Monat</h3>
<div class="zeit-scroll"><table class="list"><thead><tr><th>Monat</th><th class="num">Stunden</th><th class="num">Betrag</th></tr></thead><tbody>
<?php foreach ($mon as $r) echo '<tr><td>' . h(substr($r['m'], 5, 2) . '/' . substr($r['m'], 0, 4)) . '</td><td class="num">' . dec($r['min']) . '</td><td class="num">' . eur($r['amount']) . '</td></tr>'; ?>
</tbody></table></div>
<h3>Einzelbuchungen</h3>
<?php $det = rows(entry_sql($where, 'e.work_date DESC, e.id DESC', 'LIMIT 300')); ?>
<div><table class="list zwrap" width="100%"><thead><tr><th>Datum</th><th>Person</th><th>Projekt / Aufgabe</th><th>Ticket</th><th class="num nw">Dauer</th><th class="nw">Ort</th><th class="nw">Abr.</th><th>Notiz</th></tr></thead><tbody>
<?php foreach ($det as $e) { ?><tr><td data-l="Datum" class="nw"><?php echo de_date($e['work_date']); ?></td><td data-l="Person"><?php echo h($e['person']); ?></td><td data-l="Projekt"><?php echo h($e['project']); ?></td><td data-l="Ticket"><?php echo h(tdisp($e)); ?></td><td data-l="Dauer" class="num nw"><?php echo hm($e['minutes']); ?></td><td data-l="Ort" class="nw"><?php echo h(isset($pl[$e['place']]) ? $pl[$e['place']] : $e['place']); ?></td><td data-l="Abrechenbar" class="nw"><?php echo $e['billable'] ? 'ja' : 'nein'; ?></td><td data-l="Notiz"><?php echo h(short($e['note'], 120)); ?></td></tr><?php } ?>
</tbody></table></div>
<?php if (count($det) == 300) echo '<p><em>Es werden die letzten 300 Buchungen gezeigt – der CSV-Export enthält alle.</em></p>'; } }

/* ===== Tab: Projekte (nur Admin) ===== */
if ($ztab == 'projects') {
    if (!$isAdmin) echo '<p>Nur Administratoren dürfen Projekte verwalten.</p>'; else {
        $ep = !empty($_GET['edit']) ? row1("SELECT * FROM " . zt('project') . " WHERE id=" . (int)$_GET['edit']) : null;
        $isTopic = $ep && $ep['topic_id'] !== null; ?>
<form method="post" action="zeit.php" class="zeit-box"><?php csrf_token(); ?>
 <input type="hidden" name="do" value="save_project"><input type="hidden" name="id" value="<?php echo $ep ? (int)$ep['id'] : 0; ?>">
 <h3 style="margin-top:0"><?php echo $ep ? 'Bearbeiten' : 'Neues Projekt / neue Aufgabe'; ?></h3>
 <div class="zeit-grid">
  <div><label>Name <?php if ($isTopic) echo '<span class="hint">(kommt vom Hilfethema)</span>'; ?></label><input type="text" name="name" value="<?php echo h($ep ? $ep['name'] : ''); ?>" <?php echo $isTopic ? 'readonly' : 'required'; ?>></div>
  <div><label>Kunde / Auftraggeber</label><input type="text" name="customer" value="<?php echo h($ep ? $ep['customer'] : ''); ?>"></div>
  <div><label>Stundensatz (€)</label><input type="text" name="rate" inputmode="decimal" value="<?php echo $ep ? h(number_format($ep['rate'], 2, ',', '')) : '0,00'; ?>"></div>
  <div><label>&nbsp;</label><label style="font-weight:normal"><input type="checkbox" name="active" value="1" <?php echo (!$ep || $ep['active']) ? 'checked' : ''; ?>> aktiv (auswählbar)</label></div>
 </div>
 <div class="btnrow"><button type="submit" class="button">Speichern</button><?php if ($ep) echo '<a href="zeit.php?tab=projects" class="button">Abbrechen</a>'; ?></div>
</form>
<p><em>Alle Hilfethemen aus osTicket erscheinen hier automatisch als Aufgaben (neue Themen sofort, nach Umbenennen angepasst). Dort kannst du Stundensatz und Kunde pflegen. Eigene Projekte legst du oben an.</em></p>
<div class="zeit-scroll"><table class="list" width="100%"><thead><tr><th>Projekt / Aufgabe</th><th>Herkunft</th><th>Kunde</th><th class="num">Satz</th><th>Aktiv</th><th class="num">Gebucht</th><th></th></tr></thead><tbody>
<?php foreach (rows("SELECT p.*, COALESCE(SUM(e.minutes),0) AS min FROM " . zt('project') . " p LEFT JOIN " . zt('entry') . " e ON e.project_id=p.id GROUP BY p.id ORDER BY p.active DESC, (p.topic_id IS NOT NULL), p.name") as $r) { ?>
<tr><td><?php echo h($r['name']); ?></td><td><?php echo $r['topic_id'] !== null ? 'Hilfethema' : 'eigenes Projekt'; ?></td><td><?php echo h($r['customer']); ?></td><td class="num"><?php echo eur($r['rate']); ?></td><td><?php echo $r['active'] ? 'ja' : 'nein'; ?></td><td class="num"><?php echo hm($r['min']); ?> h</td><td><a href="zeit.php?tab=projects&amp;edit=<?php echo (int)$r['id']; ?>">ändern</a></td></tr>
<?php } ?></tbody></table></div>
<p><em>Hinweis: Ändert man den Stundensatz, gilt er nur für neue Buchungen. Alte Buchungen behalten den Satz vom Buchungstag, damit bereits erstellte Abrechnungen stimmig bleiben.</em></p>
<?php } }
echo '</div>';
include(STAFFINC_DIR . 'footer.inc.php');
