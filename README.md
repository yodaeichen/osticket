# osTicket für Proxmox (LXC)

Installiert [osTicket](https://osticket.com) (Open Source) in einem eigenen LXC-Container auf Proxmox VE – vollautomatisch, mit Sicherung, Wiederherstellung, Update und Smartphone-App (PWA).

**Idee:** Der Container ist wegwerfbar. Geht etwas schief, wird er neu gebaut und nur die Sicherung zurückgespielt.

## Installation (auf dem Proxmox-Host als root)

```bash
bash -c "$(wget -qO- https://raw.githubusercontent.com/yodaeichen/osticket/main/proxmox/install.sh)"
```

Optionen per Umgebungsvariable, z. B. feste IP:

```bash
CTID=102 CT_HOSTNAME=osticket IP=192.168.1.50/24 GW=192.168.1.1 MEMORY=2048 DISK=12 \
  bash -c "$(wget -qO- https://raw.githubusercontent.com/yodaeichen/osticket/main/proxmox/install.sh)"
```

| Variable | Standard | Bedeutung |
|---|---|---|
| `CTID` | nächste freie | Container-Nummer |
| `CT_HOSTNAME` | osticket | Hostname |
| `CORES` / `MEMORY` / `SWAP` / `DISK` | 2 / 2048 / 512 / 10 | Ressourcen (MB bzw. GB) |
| `BRIDGE` / `IP` / `GW` / `VLAN` | vmbr0 / dhcp | Netzwerk |
| `STORAGE` | automatisch | Speicher für den Container |
| `RESTORE_FILE` | – | Sicherung einspielen statt Neuinstallation |

Am Ende werden Adresse und Zugangsdaten angezeigt (auch in `/root/osticket-zugang.txt` im Container).

## Befehle im Container

| Befehl | Zweck |
|---|---|
| `osticket-backup` | Sicherung anlegen (`--mail` zusätzlich per E-Mail) |
| `osticket-restore <Datei>` | Sicherung einspielen |
| `osticket-update` | Skripte + osTicket aktualisieren (mit Sicherung und Rollback) |
| `osticket-pwa --logo logo.png` | Smartphone-App aktivieren |
| `osticket-hilfe --apply` | Kontexthilfe: F1 / Link „Hilfe“ öffnet die passende FAQ (`--list`, `--set SEITE FAQ-NR`, `--unset`, `--remove`) |
| `osticket-dashboard [--events a,b]` | Dashboard „Ticket-Aktivität“: nur ausgewählte Ereignisse anzeigen (`--remove` = alle, `--list` = Namen) |
| `osticket-deutsch` | osTicket vollständig auf Deutsch umstellen (`--dry-run` zeigt vorab, was sich ändert) |
| `osticket-zeit --apply` | Zeiterfassung aktivieren (`--remove` schaltet sie ab) |
| `osticket-upload on` | Temporäre Upload-Seite für Plugins/Sprachpakete (nur intern) |
| `osticket-proxy <IP>` | Reverse Proxy (NPM) als vertrauenswürdig eintragen |

Aufruf von außen: `pct exec 102 -- osticket-backup`.

## Sicherung

**Standard-Zeitplan** (automatisch bei Installation und jedem `osticket-update` angelegt, `/etc/cron.d/osticket-backup`): jede Nacht um 02:30 Uhr eine lokale Sicherung `/var/backups/osticket/osticket-DATUM.tar.gz` (die letzten 14 bleiben), **sonntags zusätzlich per E-Mail** – sobald die Mail-Einstellungen ausgefüllt sind. Ohne Mail-Einstellungen wird nur lokal gesichert.

Anpassen in `/etc/osticket-backup.conf`:

| Einstellung | Standard | Bedeutung |
|---|---|---|
| `BACKUP_TIME` | `02:30` | Uhrzeit der täglichen Sicherung (danach `osticket-backup --install-cron`) |
| `MAIL_DAYS` | `0` | Wochentage mit Mailversand: 0=So … 6=Sa, z. B. `"1 4"` = Mo+Do, `""` = nie |
| `BACKUP_KEEP` | `14` | Anzahl lokal behaltener Sicherungen |
| `BACKUP_PASSWORD` | – | Sicherung verschlüsseln (bei Mailversand dringend empfohlen) |

Die Sicherung enthält Datenbank (Tickets, Benutzer, Einstellungen, Logos, Anhänge), `ost-config.php`, nachinstallierte Plugins/Sprachpakete und die PWA-Daten.

**Als Datei herunterladen** (vom Proxmox-Host):

```bash
pct exec 102 -- osticket-backup --quiet
pct pull 102 "$(pct exec 102 -- osticket-backup --print)" /root/osticket-backup.tar.gz
```

Von dort z. B. per WinSCP/`scp` auf den eigenen PC.

**Per E-Mail**: `/etc/osticket-backup.conf` im Container ausfüllen (`MAIL_TO`, `SMTP_HOST`, …), Test mit `osticket-backup --mail`. Danach geht die Sicherung an den `MAIL_DAYS` (Standard sonntags) automatisch raus. Hinweis: Microsoft 365 erlaubt SMTP-Versand oft nicht – ein anderer Mailserver (App-Passwort) ist einfacher. Mails können wegen der Größe abgelehnt werden (meist 10–25 MB).

**Verschlüsseln**: `BACKUP_PASSWORD` in der Konfiguration setzen. Die Sicherung enthält Zugangsdaten und das `SECRET_SALT`; unverschlüsselt nicht öffentlich ablegen.

## Wiederherstellung nach einem Fehler

Neuen Container bauen und Sicherung gleich einspielen:

```bash
RESTORE_FILE=/root/osticket-backup.tar.gz \
  bash -c "$(wget -qO- https://raw.githubusercontent.com/yodaeichen/osticket/main/proxmox/install.sh)"
```

Oder in einem vorhandenen Container: `osticket-restore /pfad/sicherung.tar.gz`. Die Anmeldung funktioniert danach mit den bisherigen Zugangsdaten. Ist die Sicherung von einer älteren osTicket-Version, wird die Datenbank automatisch angeglichen.

## Update

`osticket-update` lädt die neuesten Skripte, legt eine Sicherung an und bringt osTicket auf die in `OSTICKET_VERSION` getestete Version. Schlägt das Datenbank-Upgrade fehl, wird der alte Code wiederhergestellt.

## Smartphone-App (PWA)

```bash
osticket-pwa --logo /root/logo.png --name "Ticket" --color 1f4e79
```

Dazu gehört eine **Handy-Ansicht** (`files/pwa/mobile.css`): Der Agentenbereich passt sich der Bildschirmbreite an (Menüs wischbar, Tabellen scrollen seitlich, Formulare und Pop-ups in voller Breite). Sie greift nur bei schmalen Bildschirmen. Anpassen: Datei ändern und `osticket-pwa --apply` ausführen.

Danach auf dem Handy `https://<ihre-domain>/scp/login.php` öffnen und „Zum Startbildschirm hinzufügen“. Die Anpassung wird bei Updates automatisch erneuert. Ohne Logo wird ein Buchstaben-Icon erzeugt. Entfernen: `osticket-pwa --remove`.

## Zeiterfassung

```bash
osticket-zeit --apply
```

Im Agentenbereich erscheint der Menüpunkt **Zeit** (direkt hinter „Tickets“ und zusätzlich als Link in der Kopfzeile) (und im geöffneten Ticket die Schaltfläche „Zeit buchen“).

- **Buchen:** Datum, Dauer, Projekt/Aufgabe, optional Ticket, Ort (Remote, Vor Ort, Telefon, Büro), „abrechenbar“ (standardmäßig **nicht** angehakt) und Notiz. Die Dauer versteht `1:30`, `90` (Minuten), `1,5` (Stunden) und `2h30`. Zusätzlich gibt es einen Timer (Start/Stopp). Eigene Buchungen lassen sich ändern und löschen, Administratoren können alle ändern.
  - **Projekt/Aufgabe:** Auswahl aus eigenen Projekten und **allen osTicket-Hilfethemen** (werden automatisch übernommen und bei Umbenennung angepasst). Wer etwas anderes buchen will, trägt es im **Freifeld** ein (das Freifeld hat Vorrang; freie Einträge haben keinen Stundensatz).
  - **Ticket:** Auswahl der zuletzt aktiven Tickets als „#Nummer – Kurztitel“ (nur aus Abteilungen mit Zugriff). Wählt man ein Ticket, wird das Projekt passend zum Hilfethema des Tickets vorgeschlagen. Alternativ im **Freifeld** eine Ticket-Nummer oder beliebigen Text eintragen (eine bekannte Ticket-Nummer wird automatisch verknüpft).
- **Projekte** (nur Administratoren): eigene Projekte anlegen, bei Projekten und Hilfethemen Kunde und Stundensatz pflegen, Einträge deaktivieren. Ein Projekt „Support / Tickets“ wird automatisch angelegt. Der Stundensatz wird bei jeder Buchung festgehalten – eine spätere Änderung gilt nur für neue Buchungen, damit bereits erstellte Abrechnungen stimmig bleiben.
- **Auswertung:** Zeitraum, Projekt, Person und abrechenbar/intern filtern. Es gibt Summen je Projekt/Aufgabe und Person (Stunden, abrechenbare Stunden, Betrag), je Monat und die Einzelbuchungen, dazu den **CSV-Export** für Excel/Buchhaltung (Semikolon, deutsches Zahlenformat). Alle Agenten sehen alle Buchungen (inklusive Ticket-Nummer und Betreff).
- **Daten:** Eigene Tabellen `zeit_project`, `zeit_entry`, `zeit_timer` in der osTicket-Datenbank. Sie werden beim ersten Aufruf angelegt und sind in jeder Sicherung enthalten. Nach osTicket-Updates wird die Zeiterfassung automatisch erneut eingebunden. Abschalten: `osticket-zeit --remove` (die erfassten Zeiten bleiben erhalten).

Rechte: Normale Agenten sehen in der Zeiterfassung (Buchungsliste, Auswertung, CSV, Online-Zeit) nur ihre eigenen Daten, Admins die aller Agenten. Die Auswertung enthält auch die Online-Zeit je Person und je Tag.

### Wochenübersicht unter der Ticketliste

Unter der Ticketliste zeigt eine Tabelle (Agenten sehen nur ihre eigene Zeile, Admins alle)  die gebuchte Zeit (heute / Woche, Montag bis Sonntag) und die Online-Zeit. Die Online-Zeit gibt es in osTicket von Haus aus nicht; sie wird gemessen, solange das Ticketsystem im Browser sichtbar ist und in den letzten 2 Minuten bedient wurde (Mausbewegung, Tastendruck, Klick, Scrollen). Eine offen gelassene Seite zählt nicht. Die Werte beginnen ab dem Update. Hinweis: Eine Erfassung der Nutzungszeit je Person kann mitbestimmungs- bzw. datenschutzrelevant sein – ggf. vorher mit den Beteiligten abstimmen.

## Komplett auf Deutsch

Das deutsche Sprachpaket übersetzt die Oberfläche, aber nicht die Daten, die osTicket bei der Installation auf Englisch in die Datenbank schreibt (Hilfethemen, Formularfelder, Warteschlangen, Status, E-Mail-Vorlagen ...). Dafür gibt es:

```bash
osticket-deutsch --dry-run    # nur anzeigen, was umgestellt würde
osticket-deutsch              # umstellen (vorher wird automatisch gesichert)
```

Voraussetzung: das Sprachpaket „Deutsch“ ist in osTicket installiert (Admin → Verwalten → Sprachpakete, oder `de.phar` mit `osticket-upload` hochladen).

- **Datenbanktexte:** Hilfethemen, Formulartitel und -felder (z. B. „Issue Summary“ → „Betreff“), Warteschlangen (Open, My Tickets, Closed ...), Ticket-Status, Prioritäten, Abteilungen, Rollen, Teams, Service-Level, Antwortvorlagen und Seiten (Startseite, Anmeldung ...) werden aus den Standarddaten des Sprachpakets übernommen. Geändert wird nur, was noch genau dem englischen Standardtext entspricht – eigene Texte und Umbenennungen bleiben unberührt.
- **E-Mails:** Es wird eine Vorlagengruppe „Deutsch“ angelegt und zum Standard gemacht. Benachrichtigungen, Auto-Antworten und Zugangs-Mails kommen damit auf Deutsch. Die bisherige englische Gruppe bleibt bestehen.
- **Systemsprache** wird auf Deutsch gestellt (Kundenportal).
- Die **Zeiterfassung** übernimmt die deutschen Hilfethemen automatisch.
- Mehrfaches Ausführen ist unschädlich. Neu angelegte Hilfethemen oder Felder, die du selbst auf Englisch benennst, bleiben natürlich wie eingegeben.

## Hinter Nginx Proxy Manager / HTTPS

Im NPM: Proxy Host auf die Container-IP Port 80, SSL-Zertifikat, „Force SSL“. **Wichtig ab osTicket 1.18.5:** osTicket vertraut `X-Forwarded-Proto` nur noch von ausdrücklich eingetragenen Proxys. Ohne Eintrag entsteht eine Weiterleitungsschleife („Seite kann nicht angezeigt werden“). Abhilfe im Container:

```bash
osticket-proxy 192.168.178.241     # IP des NPM-Containers; mehrere mit Komma
osticket-proxy                     # aktuellen Wert anzeigen
```

Bei der Installation direkt mitgeben: `TRUSTED_PROXY=192.168.178.241 bash -c "$(wget -qO- …/proxmox/install.sh)"`. Der Wert steht in `ost-config.php` und ist damit in jeder Sicherung enthalten. Mit eingetragenem Proxy erscheinen in osTicket auch die echten Client-IPs. Bei Uploads über NPM gegebenenfalls `client_max_body_size` erhöhen.

## Plugins und Sprachpakete hochladen

Ohne SSH-Zugang lassen sich `.phar`-Dateien über eine temporäre Seite einspielen:

```bash
pct exec 102 -- /usr/local/bin/osticket-upload on      # zeigt Adresse (http://<Container-IP>:8088/) und Passwort
```

Die Seite ist **nur aus dem internen Netz** (z. B. über WireGuard) erreichbar, schaltet sich nach 15 Minuten selbst ab und sollte **nie** über den Nginx Proxy Manager veröffentlicht werden: Ein Plugin ist PHP-Code und läuft mit den Rechten von osTicket. Danach in osTicket unter *Admin → Verwalten → Plugins* bzw. *Sprachen* installieren. Vorhandene Dateien werden als `.bak-…` aufgehoben. Protokoll: `/var/log/osticket-upload.log`.

## Projektaufbau

```
proxmox/install.sh     Container anlegen (Proxmox-Host)
scripts/setup.sh       osTicket im Container einrichten
scripts/backup.sh      Sicherung    scripts/restore.sh   Wiederherstellung
scripts/update.sh      Update       scripts/pwa.sh       Smartphone-App
scripts/upload.sh      Upload-Seite für Plugins     files/upload-page/   deren Seite
VERSION                Version dieses Projekts   OSTICKET_VERSION  getestete osTicket-Version
```

Version erhöhen: `VERSION` und `CHANGELOG.md` anpassen, committen, Tag setzen (`git tag v1.0.1 && git push --tags`).

Lizenz: MIT (dieses Projekt). osTicket selbst steht unter GPLv2.
