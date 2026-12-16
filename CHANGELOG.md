# Änderungen

Die Versionsnummer steht in `VERSION` – bei jeder Veröffentlichung dort und hier erhöhen.
Die getestete osTicket-Version steht in `OSTICKET_VERSION`.

## 1.11.0

- Neu: `osticket-hilfe` – Kontexthilfe im Agentenbereich. F1 oder der Link „Hilfe“ (Kopfzeile) öffnet in einem neuen Tab den FAQ-Bereich zur aktuellen Seite (Ticketliste, Ticket, Neues Ticket, Zeit buchen/Auswertung/Projekte, Dashboard, Benutzer, Aufgaben, Wissensdatenbank, Profil, Verzeichnis, Administration). Standard ist die FAQ-Suche nach dem Seitennamen; per `osticket-hilfe --set SEITE ZIEL` lässt sich eine feste FAQ-Nummer, Adresse oder ein Suchbegriff festlegen.

## 1.10.0

- Neu: Die Auswertung der Zeiterfassung zeigt auch die Online-Zeit: je Person (aktive Tage, Online, Ø je Tag, gebucht, Verhältnis gebucht/online) und je Tag (erste/letzte Aktivität). Es gilt der gewählte Zeitraum.
- Rechte: Normale Agenten sehen in Auswertung, Buchungsliste und CSV nur ihre eigenen Daten (Personenfilter und „Alle Buchungen des Teams“ entfallen). Admins sehen alles.
- Fix: Spalten „Dauer“/„Ort“ in den Buchungslisten brechen nicht mehr mitten im Wort um.

## 1.9.3

- Fix: Die Wochenübersicht unter der Ticketliste erscheint sofort beim Aufruf und wird nach jedem Neuaufbau der Seite durch osTicket wieder eingesetzt.

## 1.9.2

- Änderung: Die Wochenübersicht unter der Ticketliste zeigt normalen Agenten nur die eigenen Werte; Admins sehen alle Agenten und die Summe.

## 1.9.1

- Fix: Buchungslisten der Zeiterfassung (Letzte Buchungen, Auswertung-Detail) brechen Text um und passen ohne Scrollbalken auf die Seite; auf dem Handy werden sie als Karten dargestellt.

## 1.9.0

- Neu: Unter der Ticketliste (Tickets → Offen/Meine Tickets/...) erscheint eine Wochenübersicht je Agent: gebuchte Zeit heute und in der Woche (aus der Zeiterfassung) sowie Online-Zeit heute und in der Woche.
- Online-Zeit = aktive Nutzung: Die Seite muss sichtbar sein und in den letzten 2 Minuten bedient worden sein (Herzschlag je Minute an `zeit.php?api=hb`, Tabelle `zeit_presence`). Gemessen wird ab dem Update.

## 1.8.1

- Fix: osticket-dashboard erkennt auch `ThreadEventType::getIds()` (osTicket 1.18.x).

## 1.8.0

- Neu: `osticket-dashboard` blendet im Dashboard-Diagramm „Ticket-Aktivität“ (Linien und Legende) unwichtige Ereignisse aus. Standard: erstellt, zugewiesen, geschlossen, wieder geöffnet, überfällig, transferiert. Auswahl per `--events`, `--remove` stellt den Originalzustand her. Wird nach `osticket-update` automatisch wieder angewendet.

## 1.7.5

- Neu: `osticket-deutsch` ergänzt fehlende Übersetzungen im Sprachpaket (Dashboard-Legende created/closed/overdue ..., Zeitspannen wie "Up to today") und installiert bei Bedarf php-intl für deutsche Datumsangaben. Das Paket wird vorher als `de.phar.bak-vor-deutsch` gesichert.

## 1.7.4

- Fix: Spaltenüberschriften der Ticket-Warteschlangen (Last Updated, Assigned To ...) werden ebenfalls übersetzt.

## 1.7.3

- Fix: Das echte deutsche Sprachpaket ist kein gültiges YAML (Kommentare und `---` mitten in Listeneinträgen); es wird jetzt bereinigt gelesen.

## 1.7.2

- Fix: Sprachpaket-Dateien mit Kopfteil ohne Kommentarzeichen werden trotzdem gelesen.

## 1.7.1

- Fix: mehrteilige YAML-Dateien des echten Sprachpakets werden gelesen; alle Abteilungen nutzen die deutsche Vorlagengruppe.

## 1.7.0

- Neu: `osticket-deutsch` stellt osTicket vollständig auf Deutsch um – Hilfethemen, Formulare, Warteschlangen, Status, Prioritäten, Abteilungen, Rollen, Teams, Antwortvorlagen und Seiten aus dem Sprachpaket, dazu eine deutsche E-Mail-Vorlagengruppe als Standard und die Systemsprache. Nur unveränderte englische Standardtexte werden ersetzt; vorher wird gesichert. `--dry-run` zeigt vorab die Änderungen.

## 1.6.0

- Zeiterfassung: Menüpunkt „Zeit“ steht direkt hinter „Tickets“ und zusätzlich in der Kopfzeile; er wird auch ergänzt, wenn osTicket das Menü nachträglich neu aufbaut.
- Hilfethemen von osTicket werden automatisch als Aufgaben übernommen (inklusive Umbenennung); Stundensatz und Kunde sind dort pflegbar.
- Ticket-Auswahl mit „#Nummer – Kurztitel“; die Auswahl eines Tickets schlägt das passende Projekt vor.
- Freifelder für Projekt/Aufgabe und Ticket für alles, was nicht in der Liste steht.
- „abrechenbar“ ist nicht mehr vorausgewählt, sondern optional. Die Datenbank wird beim ersten Aufruf automatisch erweitert, vorhandene Buchungen bleiben erhalten.
- CSV-Export um Spalte „Ticket-Betreff“ ergänzt.

## 1.5.0

- Neu: Zeiterfassung (`osticket-zeit --apply`). Menüpunkt „Zeit“ im Agentenbereich mit Buchen (Dauer, Projekt, optional Ticket, Ort, abrechenbar, Notiz, Timer), Projektverwaltung mit Stundensatz, Auswertung je Projekt/Person/Monat mit Beträgen und CSV-Export. Eigene Datenbanktabellen, in der Sicherung enthalten, wird bei Updates automatisch erneut eingebunden.
- `osticket-update` erneuert Handy-Ansicht und Zeiterfassung jetzt zuverlässig an einer Stelle.

## 1.4.0

- Handy-Ansicht: Warteschlangen als gleich breite Kacheln (3 pro Zeile), Werkzeugleiste mit gleich hohen Tasten in einer Reihe, kompaktere Tabelle mit mehr Platz für den Betreff.

## 1.3.3

- Fix: `osticket-update` spielte das Handy-CSS nicht ein, wenn osTicket schon aktuell war. Das Stylesheet wird jetzt immer erneuert und mit Prüfsumme eingebunden, damit der Browser nie die alte Datei aus dem Zwischenspeicher nimmt.

## 1.3.2

- Handy-Ansicht überarbeitet nach Test auf echtem Android-Gerät: Kopfzeile (Logo oben, Links darunter), Warteschlangen-Menü kompakt in zwei Zeilen statt drei, kleinere Symbol-Schaltflächen, Betreff-Spalte bricht um, kein seitliches Überlaufen der Seite.

## 1.3.1

- Handy-Ansicht: Schrift in Text, Menüs, Tabellen und Schaltflächen eine Stufe (1 px) kleiner. Eingabefelder bleiben bei 16 px, damit iOS-Safari beim Antippen nicht hineinzoomt.

## 1.3.0

- Handy-Ansicht für den Agentenbereich: `osticket-pwa` ergänzt jetzt `viewport`-Angabe (fehlte auf allen Seiten außer der Anmeldung, deshalb war alles winzig) und ein Stylesheet `files/pwa/mobile.css` für schmale Bildschirme. Menüs sind wischbar, die Warteschlangen (Open, My Tickets, Closed) stehen direkt sichtbar, Tabellen scrollen seitlich, Formulare und Pop-ups passen sich der Breite an, Tippflächen sind größer. Der Desktop bleibt unverändert.
- Das Stylesheet wird bei jedem `osticket-pwa --apply` und damit bei jedem `osticket-update` neu eingespielt.

## 1.2.2

- `osticket-pwa --logo` akzeptiert jetzt auch SVG-Dateien (werden automatisch in PNG umgewandelt, `librsvg2-bin` wird bei Bedarf installiert). Zuvor kam bei SVG „Logo nicht lesbar“.

## 1.2.1

- Fehler behoben: Die Upload-Seite lieferte „Forbidden“, weil `/opt/osticket` nur für root lesbar war. `osticket-upload on` setzt die nötigen Leserechte jetzt selbst.

## 1.2.0

- Neu: `osticket-upload on` schaltet eine temporäre Upload-Seite (Port 8088) für Plugins und Sprachpakete (`.phar`) ein. Nur im internen Netz erreichbar (private Adressbereiche, z. B. über WireGuard), zufälliges Passwort, schaltet sich nach 15 Minuten selbst ab (`off` oder `status` ebenfalls möglich). Prüft Dateiname und Phar-Gültigkeit, sichert vorhandene Dateien, sperrt nach 5 Fehlversuchen und schreibt ein Protokoll nach `/var/log/osticket-upload.log`.

## 1.1.1

- Getestete osTicket-Version jetzt v1.18.5 (Sicherheitsupdate vom 02.12.2026). Neuinstallationen und `osticket-update` verwenden sie.
- Neu: `osticket-proxy <IP>` trägt den Reverse Proxy (z. B. Nginx Proxy Manager) in `TRUSTED_PROXIES` ein. Ab osTicket 1.18.5 wird HTTPS hinter einem Proxy nur noch erkannt, wenn dessen IP dort steht; sonst entsteht eine Weiterleitungsschleife („Seite kann nicht angezeigt werden“).
- Der Installer kennt dafür `TRUSTED_PROXY=<IP>`, und `osticket-update` warnt nach dem Update, wenn `TRUSTED_PROXIES` leer ist.

## 1.1.0

- Sicherungs-Zeitplan wird jetzt automatisch und einheitlich angelegt (`/etc/cron.d/osticket-backup`): täglich 02:30 Uhr lokal sichern, sonntags zusätzlich per E-Mail. Bei Installation und bei jedem `osticket-update` wird er neu geschrieben.
- Neue Einstellungen in `/etc/osticket-backup.conf`: `BACKUP_TIME` (Uhrzeit) und `MAIL_DAYS` (Wochentage mit Mailversand). Neue Optionen `--scheduled` und `--install-cron`.

## 1.0.1

- Fehler behoben: Die Befehle `osticket-backup`, `osticket-restore`, `osticket-update` und `osticket-pwa` fanden `lib.sh` nicht, wenn sie über den Symlink in `/usr/local/bin` aufgerufen wurden.

## 1.0.0

- Erste Veröffentlichung als GitHub-Projekt.
- Proxmox-Installer (`proxmox/install.sh`): legt einen LXC-Container an und installiert osTicket vollautomatisch (Apache, MariaDB, PHP), inklusive Web-Installation, Cron und täglicher Sicherung.
- Sicherung (`osticket-backup`): Datenbank, Konfiguration, Plugins, Sprachpakete und PWA-Daten in einer Datei; Aufbewahrung der letzten 14; optional per E-Mail versenden und mit Passwort verschlüsseln.
- Wiederherstellung (`osticket-restore`) und Neuinstallation mit Sicherung (`RESTORE_FILE=...`): nach einem Fehler Container neu bauen und nur die Daten zurückspielen.
- Update (`osticket-update`): aktualisiert Skripte und osTicket (mit automatischer Sicherung und Rollback bei Fehlern).
- Smartphone-App (`osticket-pwa`): Agentenbereich unter `/scp/` als PWA installierbar; bleibt bei Updates erhalten.
