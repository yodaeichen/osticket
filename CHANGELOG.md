# Änderungen

Die Versionsnummer steht in `VERSION` – bei jeder Veröffentlichung dort und hier erhöhen.
Die getestete osTicket-Version steht in `OSTICKET_VERSION`.

## 1.0.1

- Fehler behoben: Die Befehle osticket-backup, -restore, -update und -pwa fanden lib.sh nicht, wenn sie über den Symlink in /usr/local/bin aufgerufen wurden.

## 1.0.0

- Erste Veröffentlichung als GitHub-Projekt.
- Proxmox-Installer (`proxmox/install.sh`): legt einen LXC-Container an und installiert osTicket vollautomatisch (Apache, MariaDB, PHP), inklusive Web-Installation, Cron und täglicher Sicherung.
- Sicherung (`osticket-backup`): Datenbank, Konfiguration, Plugins, Sprachpakete und PWA-Daten in einer Datei; Aufbewahrung der letzten 14; optional per E-Mail versenden und mit Passwort verschlüsseln.
- Wiederherstellung (`osticket-restore`) und Neuinstallation mit Sicherung (`RESTORE_FILE=...`): nach einem Fehler Container neu bauen und nur die Daten zurückspielen.
- Update (`osticket-update`): aktualisiert Skripte und osTicket (mit automatischer Sicherung und Rollback bei Fehlern).
- Smartphone-App (`osticket-pwa`): Agentenbereich unter `/scp/` als PWA installierbar; bleibt bei Updates erhalten.
