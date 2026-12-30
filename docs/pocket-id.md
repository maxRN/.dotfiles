# Neue Nutzer über Pocket ID

## Geltungsbereich

Jellyfin und Paperless beziehen ihre Konfiguration aus dem Profil `ohnezahn-server`.
[Pocket ID und Audiobookshelf](../hosts/ohnezahn/pocket-id.nix) laufen separat.
Die Nix-Datei beschreibt die Einstellungen für diese beiden Dienste ohne Zugangsdaten.
Ein Darwin-Rebuild sendet keine Änderungen an die entfernten Dienste.

```sh
nix eval --json --file hosts/ohnezahn/pocket-id.nix | jq .
```

Die Ausgabe enthält einzelne Konfigurationsblöcke. Das gesamte Objekt ist kein API-Request.

## Einmalige Einrichtung

1. In Pocket ID unter Einstellungen → E-Mail die Verifizierung auf **Optional**
   stellen. Neue Adressen nicht pauschal als bestätigt behandeln. SMTP muss
   funktionieren. Die öffentliche Registrierung bleibt aus.
2. Unter Registrierung → Neue Konten die drei Gruppen aus `pocketId.defaultGroups`
   als Standardgruppen setzen. Dabei die vorhandenen Gruppen auswählen, für die
   API deren IDs als JSON-Liste in `signupDefaultUserGroupIDs` verwenden. Die
   Zugriffsliste jedes Clients muss die jeweilige Gruppe zulassen. Bestehende
   Mitgliedschaften und Client-Zugangsdaten beibehalten.
3. In Pocket ID die Funktion Claim-Mappings aktivieren. Den Scope aus
   `pocketId.customScope` und die Richtlinie aus `pocketId.claimMappingPolicy`
   anlegen. Nur dem Client für Audiobookshelf zuweisen. In der Datenvorschau
   mit `openid profile email abs_permissions` prüfen, dass das ID-Token
   `preferred_username`, die echte E-Mail und ihren Bestätigungsstatus sowie
   `abs_permissions` als JSON-Objekt enthält. Keinen Rollen-Claim setzen.
4. In Audiobookshelf als Root unter Authentifizierung die Einstellungen aus
   `audiobookshelf.openid` übernehmen. Für die API die aktuelle `version` aus
   `GET /audiobookshelf/api/auth-settings/openid` ergänzen und den Teilblock
   per PATCH an denselben Pfad senden. Die vorhandenen Callback-URLs und
   Client-Zugangsdaten bleiben erhalten. Danach `audiobookshelf.policy` per
   PATCH an `/audiobookshelf/api/auth-settings/policy` übernehmen. Die drei
   Optionen stehen für automatische Registrierung, Verknüpfung per bestätigter
   E-Mail und abgeschalteten Gruppenabgleich. Den lokalen Root-Zugang behalten.
5. Die beiden lokalen Nix-Module bei der nächsten Freigabe mit dem Serverprofil
   aktivieren. Paperless erwartet einen aktiven Administrator und verwaltet
   die Gruppe `PocketID-UI` über eine Django-Fixture mit natürlichen Schlüsseln.

## Rechte vor der Aktivierung prüfen

- Der Audiobookshelf-Fork wendet die Berechtigungen bei **jeder** OIDC-Anmeldung
  regulärer Nutzer und Gäste an. Die Richtlinie erlaubt alle Bibliotheken und
  Tags. Download, Upload, Bearbeitung, Löschen, explizite Inhalte und E-Reader
  sind aus. Vor der Übernahme abweichende Rechte und eingeschränkte Konten prüfen.
  Root und Admin behalten ihre Rollen. Es gibt keinen Schalter ausschließlich für
  die Erstvergabe dieser Rechte.
- Jellyfin 12.4 legt reguläre Konten mit allen Bibliotheken und Wiedergabe an.
  Die vorhandenen lokalen Rechte verknüpfter Nutzer bleiben erhalten.
- Paperless gibt neuen Nutzern Zugriff auf die Oberfläche und ihre Einstellungen.
  Dokumentrechte werden separat vergeben. Für diese Gruppe nur die Nix-Fixture
  bearbeiten. Zusätzliche Rechte über separate Gruppen zuweisen.

## Danach pro Person

In Pocket ID ein Konto mit eindeutiger E-Mail anlegen. Standardgruppen übernehmen,
keine abweichende Gruppenauswahl setzen. Die Person richtet den Passkey ein,
bestätigt die E-Mail und meldet sich bei jedem Dienst einmal über Pocket ID an.
Die Standardgruppen gelten für neue Konten. Bei vorhandenen Konten die Gruppen
einmal prüfen. Audiobookshelf kann ein bestehendes aktives reguläres Konto über
die eindeutige bestätigte E-Mail zuordnen. Jellyfin und Paperless übernehmen
keine bestehenden lokalen Konten allein anhand von Name oder E-Mail.

[Verifizierung](https://pocket-id.org/docs/setup/user-management) ·
[Claim-Mappings](https://pocket-id.org/docs/guides/scopes-and-claims) ·
[Jellyfin-OIDC 2.2.0.0](https://github.com/aussierk/jellyfin-plugin-oidc/blob/v2.2.0.0/CONFIGURATION.md)
