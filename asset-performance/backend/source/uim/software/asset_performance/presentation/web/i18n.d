/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.presentation.web.i18n;

import std.algorithm.searching : startsWith;
import std.array : replace;
import std.ascii : isUpper, toLower, toUpper;
import std.conv : to;
import std.string : lastIndexOf, strip;

@safe:

/// Languages offered by the web UI (first = default).
immutable string[] webLanguages = ["en", "de"];

/// Normalizes a language tag or Accept-Language header to a supported language.
string negotiateLanguage(string tagOrHeader) pure {
    import std.string : toLowerS = toLower;
    return tagOrHeader.strip.toLowerS.startsWith("de") ? "de" : "en";
}

/// Translated UI text. Falls back to English, then to a humanized form of the key's last segment.
string translate(string lang, string key) {
    if (auto l = lang in webCatalogue)
        if (auto m = key in *l) return *m;
    if (auto m = key in webCatalogue["en"]) return *m;
    immutable dot = key.lastIndexOf('.');
    return humanize(dot >= 0 ? key[dot + 1 .. $] : key);
}

/// translate() with positional placeholders {0}, {1}, ...
string translate(Args...)(string lang, string key, Args args) if (Args.length > 0) {
    auto text = translate(lang, key);
    static foreach (i, a; args)
        text = text.replace("{" ~ i.to!string ~ "}", a.to!string);
    return text;
}

/// "nextMaintenanceDate" -> "Next maintenance date"
string humanize(string camel) pure {
    string r;
    foreach (i, c; camel) {
        if (c == '_' || c == '-') { r ~= ' '; continue; }
        if (i == 0) r ~= toUpper(c);
        else if (isUpper(c)) { r ~= ' '; r ~= toLower(c); }
        else r ~= c;
    }
    return r;
}

/// Formats ISO dates (yyyy-mm-dd) and timestamps (yyyy-mm-ddThh:mm...) for display.
string formatDate(string lang, string iso) pure {
    if (iso.length < 10 || iso[4] != '-' || iso[7] != '-') return iso;
    immutable y = iso[0 .. 4], m = iso[5 .. 7], d = iso[8 .. 10];
    string date = lang == "de" ? d ~ "." ~ m ~ "." ~ y : y ~ "-" ~ m ~ "-" ~ d;
    if (iso.length >= 16 && (iso[10] == 'T' || iso[10] == ' ')) date ~= " " ~ iso[11 .. 16];
    return date;
}

immutable string[string][string] webCatalogue;

shared static this() {
    webCatalogue = [
        "en": [
            "app.name": "Asset Performance",
            "app.fullName": "UIM Asset Performance Management",
            "app.footer": "UIM Asset Performance Management · version {0}",

            "nav.overview": "Overview",
            "nav.masterData": "Master data",
            "nav.reliability": "Reliability",
            "nav.condition": "Condition",
            "nav.support": "Support",
            "nav.help": "Help",
            "nav.password": "Change password",
            "nav.api": "API documentation",
            "nav.logout": "Sign out",
            "nav.language": "Language",
            "nav.userMenu": "Open user menu",
            "nav.toggle": "Toggle navigation",

            "lang.en": "English",
            "lang.de": "Deutsch",

            "login.title": "Sign in",
            "login.heading": "Sign in to your account",
            "login.username": "Username",
            "login.password": "Password",
            "login.submit": "Sign in",
            "login.disabled": "Local sign-in is disabled: this service trusts an external identity provider (XSUAA). Please use the approuter.",
            "login.signedOut": "You have been signed out.",
            "login.expired": "Your session has expired. Please sign in again.",
            "login.help": "Need help signing in?",

            "action.search": "Search…",
            "action.filter": "Filter",
            "action.open": "Open",
            "action.back": "Back",
            "action.backToList": "Back to the list",
            "action.backToOverview": "Back to the overview",
            "action.save": "Save",
            "action.cancel": "Cancel",

            "list.any": "{0}: all",
            "list.empty": "Nothing found",
            "list.emptyHint": "Try a different search or status filter.",
            "list.showing": "Showing {0}–{1} of {2}",
            "list.previous": "Previous",
            "list.next": "Next",

            "detail.general": "General data",
            "detail.administrative": "Administrative data",

            "dash.pretitle": "Asset Performance Management",
            "dash.objects": "Objects",
            "dash.openAssessments": "Open assessments",
            "dash.overdue": "Overdue maintenance",
            "dash.alerts": "Condition alerts",
            "dash.highRisks": "High risks",
            "dash.byCriticality": "Equipment by criticality",
            "dash.topRisks": "Top risks (RPN)",
            "dash.criticalIndicators": "Indicators in warning or critical state",
            "dash.overdueMaintenance": "Overdue maintenance",
            "dash.upcomingMaintenance": "Maintenance due in the next 30 days",
            "dash.reviewsDue": "Assessment reviews due",
            "dash.none": "Nothing to show.",

            "pw.title": "Change password",
            "pw.pretitle": "Your account",
            "pw.current": "Current password",
            "pw.new": "New password",
            "pw.confirm": "Repeat new password",
            "pw.rules": "At least 8 characters, containing letters and digits.",
            "pw.submit": "Change password",
            "pw.changed": "Your password has been changed.",
            "pw.mismatch": "The new passwords do not match.",
            "pw.same": "The new password must differ from the current one.",
            "pw.external": "Your password is managed by your organization's identity provider and cannot be changed here.",
            "pw.currentPassword:wrong": "The current password is not correct.",
            "pw.password:tooShort": "The new password is too short (at least 8 characters).",
            "pw.password:weak": "The new password must contain letters and digits.",

            "help.title": "Help",
            "help.pretitle": "Documentation",

            "error.title": "Something went wrong",
            "error.400": "Invalid request",
            "error.401": "Not signed in",
            "error.403": "Not authorized",
            "error.404": "Not found",
            "error.409": "Conflict",
            "error.500": "Something went wrong",
            "error.csrf": "The form has expired. Please reload the page and try again.",

            "msg.notFound": "The requested object was not found.",
            "msg.forbidden": "You are not authorized to perform this action.",
            "msg.validation": "Some fields contain invalid values.",
            "msg.conflict": "An object with this key already exists.",
            "msg.invalidCredentials": "Invalid username or password.",
            "msg.accountLocked": "Too many failed attempts. Please try again in a few minutes.",
            "msg.accountDisabled": "Your account is disabled.",
            "msg.localLoginDisabled": "Local sign-in is disabled; use single sign-on.",
            "msg.externalIdentity": "This identity is managed by the identity provider.",
            "msg.internal": "An internal error occurred.",

            "role.APM.Display": "Display",
            "role.APM.Edit": "Edit",
            "role.APM.Admin": "Administrator",

            "set.equipment": "Equipment",
            "set.models": "Models",
            "set.locations": "Locations",
            "set.failure-modes": "Failure modes",
            "set.assessments": "Assessments",
            "set.instructions": "Instructions",
            "set.functions": "Functions",
            "set.indicators": "Indicators",
            "one.equipment": "Equipment",
            "one.models": "Model",
            "one.locations": "Location",
            "one.failure-modes": "Failure mode",
            "one.assessments": "Assessment",
            "one.instructions": "Instruction",
            "one.functions": "Function",
            "one.indicators": "Indicator",

            "bool.true": "Yes",
            "bool.false": "No",

            "field.id": "ID",
            "field.tenantId": "Tenant",
            "field.modelId": "Model",
            "field.locationId": "Location",
            "field.equipmentId": "Equipment",
            "field.parentLocationId": "Parent location",
            "field.serialNumber": "Serial number",
            "field.operatorId": "Operator",
            "field.firmwareVersion": "Firmware version",
            "field.isoStandard": "ISO standard",
            "field.isPublished": "Published",
            "field.riskPriorityNumber": "RPN",
            "field.occurrenceProbability": "Occurrence (1–10)",
            "field.detectability": "Detectability (1–10)",
            "field.value": "Value",
            "field.createdBy": "Created by",
            "field.createdAt": "Created at",
            "field.modifiedBy": "Changed by",
            "field.modifiedAt": "Changed at",

            // Enumeration values not covered by humanize()
            "enum.riskCriticality": "Risk & criticality",
            "enum.fmea": "FMEA",
            "enum.rcm": "RCM",
            "enum.rpm": "RPM",
        ],
        "de": [
            "app.name": "Asset Performance",
            "app.fullName": "UIM Asset Performance Management",
            "app.footer": "UIM Asset Performance Management · Version {0}",

            "nav.overview": "Übersicht",
            "nav.masterData": "Stammdaten",
            "nav.reliability": "Zuverlässigkeit",
            "nav.condition": "Zustand",
            "nav.support": "Unterstützung",
            "nav.help": "Hilfe",
            "nav.password": "Kennwort ändern",
            "nav.api": "API-Dokumentation",
            "nav.logout": "Abmelden",
            "nav.language": "Sprache",
            "nav.userMenu": "Benutzermenü öffnen",
            "nav.toggle": "Navigation umschalten",

            "lang.en": "English",
            "lang.de": "Deutsch",

            "login.title": "Anmelden",
            "login.heading": "Melden Sie sich an",
            "login.username": "Benutzername",
            "login.password": "Kennwort",
            "login.submit": "Anmelden",
            "login.disabled": "Die lokale Anmeldung ist deaktiviert: Dieser Dienst vertraut einem externen Identity Provider (XSUAA). Bitte verwenden Sie den Approuter.",
            "login.signedOut": "Sie wurden abgemeldet.",
            "login.expired": "Ihre Sitzung ist abgelaufen. Bitte melden Sie sich erneut an.",
            "login.help": "Hilfe bei der Anmeldung?",

            "action.search": "Suchen…",
            "action.filter": "Filtern",
            "action.open": "Öffnen",
            "action.back": "Zurück",
            "action.backToList": "Zurück zur Liste",
            "action.backToOverview": "Zurück zur Übersicht",
            "action.save": "Sichern",
            "action.cancel": "Abbrechen",

            "list.any": "{0}: alle",
            "list.empty": "Nichts gefunden",
            "list.emptyHint": "Versuchen Sie eine andere Suche oder einen anderen Statusfilter.",
            "list.showing": "{0}–{1} von {2}",
            "list.previous": "Zurück",
            "list.next": "Weiter",

            "detail.general": "Allgemeine Daten",
            "detail.administrative": "Verwaltungsdaten",

            "dash.pretitle": "Asset Performance Management",
            "dash.objects": "Objekte",
            "dash.openAssessments": "Offene Bewertungen",
            "dash.overdue": "Überfällige Wartung",
            "dash.alerts": "Zustandswarnungen",
            "dash.highRisks": "Hohe Risiken",
            "dash.byCriticality": "Equipment nach Kritikalität",
            "dash.topRisks": "Größte Risiken (RPZ)",
            "dash.criticalIndicators": "Indikatoren mit Warnung oder kritischem Zustand",
            "dash.overdueMaintenance": "Überfällige Wartung",
            "dash.upcomingMaintenance": "Wartung in den nächsten 30 Tagen fällig",
            "dash.reviewsDue": "Fällige Überprüfungen von Bewertungen",
            "dash.none": "Keine Einträge.",

            "pw.title": "Kennwort ändern",
            "pw.pretitle": "Ihr Konto",
            "pw.current": "Aktuelles Kennwort",
            "pw.new": "Neues Kennwort",
            "pw.confirm": "Neues Kennwort wiederholen",
            "pw.rules": "Mindestens 8 Zeichen, mit Buchstaben und Ziffern.",
            "pw.submit": "Kennwort ändern",
            "pw.changed": "Ihr Kennwort wurde geändert.",
            "pw.mismatch": "Die neuen Kennwörter stimmen nicht überein.",
            "pw.same": "Das neue Kennwort muss sich vom aktuellen unterscheiden.",
            "pw.external": "Ihr Kennwort wird vom Identity Provider Ihrer Organisation verwaltet und kann hier nicht geändert werden.",
            "pw.currentPassword:wrong": "Das aktuelle Kennwort ist nicht korrekt.",
            "pw.password:tooShort": "Das neue Kennwort ist zu kurz (mindestens 8 Zeichen).",
            "pw.password:weak": "Das neue Kennwort muss Buchstaben und Ziffern enthalten.",

            "help.title": "Hilfe",
            "help.pretitle": "Dokumentation",

            "error.title": "Es ist ein Fehler aufgetreten",
            "error.400": "Ungültige Anfrage",
            "error.401": "Nicht angemeldet",
            "error.403": "Nicht berechtigt",
            "error.404": "Nicht gefunden",
            "error.409": "Konflikt",
            "error.500": "Es ist ein Fehler aufgetreten",
            "error.csrf": "Das Formular ist abgelaufen. Bitte laden Sie die Seite neu und versuchen Sie es erneut.",

            "msg.notFound": "Das angeforderte Objekt wurde nicht gefunden.",
            "msg.forbidden": "Sie sind nicht berechtigt, diese Aktion auszuführen.",
            "msg.validation": "Einige Felder enthalten ungültige Werte.",
            "msg.conflict": "Ein Objekt mit diesem Schlüssel existiert bereits.",
            "msg.invalidCredentials": "Ungültiger Benutzername oder ungültiges Kennwort.",
            "msg.accountLocked": "Zu viele Fehlversuche. Bitte versuchen Sie es in einigen Minuten erneut.",
            "msg.accountDisabled": "Ihr Konto ist deaktiviert.",
            "msg.localLoginDisabled": "Die lokale Anmeldung ist deaktiviert; verwenden Sie Single Sign-On.",
            "msg.externalIdentity": "Diese Identität wird vom Identity Provider verwaltet.",
            "msg.internal": "Ein interner Fehler ist aufgetreten.",

            "role.APM.Display": "Anzeigen",
            "role.APM.Edit": "Bearbeiten",
            "role.APM.Admin": "Administrator",

            "set.equipment": "Equipment",
            "set.models": "Modelle",
            "set.locations": "Standorte",
            "set.failure-modes": "Fehlermodi",
            "set.assessments": "Bewertungen",
            "set.instructions": "Anweisungen",
            "set.functions": "Funktionen",
            "set.indicators": "Indikatoren",
            "one.equipment": "Equipment",
            "one.models": "Modell",
            "one.locations": "Standort",
            "one.failure-modes": "Fehlermodus",
            "one.assessments": "Bewertung",
            "one.instructions": "Anweisung",
            "one.functions": "Funktion",
            "one.indicators": "Indikator",

            "bool.true": "Ja",
            "bool.false": "Nein",

            // Fields
            "field.id": "ID",
            "field.tenantId": "Mandant",
            "field.modelId": "Modell",
            "field.locationId": "Standort",
            "field.equipmentId": "Equipment",
            "field.parentLocationId": "Übergeordneter Standort",
            "field.serialNumber": "Seriennummer",
            "field.name": "Name",
            "field.description": "Beschreibung",
            "field.status": "Status",
            "field.manufacturer": "Hersteller",
            "field.operatorId": "Betreiber",
            "field.installationDate": "Installationsdatum",
            "field.commissioningDate": "Inbetriebnahme",
            "field.warrantyEndDate": "Garantieende",
            "field.criticality": "Kritikalität",
            "field.maintenanceStrategy": "Instandhaltungsstrategie",
            "field.lastMaintenanceDate": "Letzte Wartung",
            "field.nextMaintenanceDate": "Nächste Wartung",
            "field.firmwareVersion": "Firmware-Version",
            "field.category": "Kategorie",
            "field.version": "Version",
            "field.modelNumber": "Modellnummer",
            "field.templateId": "Vorlage",
            "field.isoStandard": "ISO-Norm",
            "field.isPublished": "Veröffentlicht",
            "field.supportedIndicators": "Unterstützte Indikatoren",
            "field.locationType": "Standorttyp",
            "field.latitude": "Breitengrad",
            "field.longitude": "Längengrad",
            "field.address": "Adresse",
            "field.building": "Gebäude",
            "field.floor": "Etage",
            "field.room": "Raum",
            "field.severity": "Schweregrad",
            "field.cause": "Ursache",
            "field.effect": "Auswirkung",
            "field.detection": "Erkennung",
            "field.mitigation": "Gegenmaßnahme",
            "field.occurrenceProbability": "Auftreten (1–10)",
            "field.detectability": "Entdeckbarkeit (1–10)",
            "field.riskPriorityNumber": "RPZ",
            "field.riskClass": "Risikoklasse",
            "field.assessmentType": "Bewertungsart",
            "field.score": "Punktzahl",
            "field.riskLevel": "Risikostufe",
            "field.likelihood": "Wahrscheinlichkeit",
            "field.consequence": "Konsequenz",
            "field.assessedBy": "Bewertet von",
            "field.approvedBy": "Genehmigt von",
            "field.assessmentDate": "Bewertungsdatum",
            "field.nextReviewDate": "Nächste Überprüfung",
            "field.instructionType": "Anweisungsart",
            "field.priority": "Priorität",
            "field.steps": "Arbeitsschritte",
            "field.safetyNotes": "Sicherheitshinweise",
            "field.requiredTools": "Benötigte Werkzeuge",
            "field.estimatedDuration": "Geschätzte Dauer",
            "field.publishedBy": "Veröffentlicht von",
            "field.effectiveDate": "Gültig ab",
            "field.operatingContext": "Betriebskontext",
            "field.performanceStandard": "Leistungsstandard",
            "field.failureDefinition": "Ausfalldefinition",
            "field.redundancy": "Redundanz",
            "field.indicatorType": "Indikatortyp",
            "field.value": "Wert",
            "field.unit": "Einheit",
            "field.thresholdWarning": "Warnschwelle",
            "field.thresholdCritical": "Kritische Schwelle",
            "field.measuredAt": "Gemessen am",
            "field.createdBy": "Angelegt von",
            "field.createdAt": "Angelegt am",
            "field.modifiedBy": "Geändert von",
            "field.modifiedAt": "Geändert am",

            // Enumeration values
            "enum.active": "Aktiv",
            "enum.inactive": "Inaktiv",
            "enum.inMaintenance": "In Wartung",
            "enum.decommissioned": "Stillgelegt",
            "enum.underReview": "In Prüfung",
            "enum.reserved": "Reserviert",
            "enum.low": "Niedrig",
            "enum.medium": "Mittel",
            "enum.high": "Hoch",
            "enum.veryHigh": "Sehr hoch",
            "enum.mechanical": "Mechanisch",
            "enum.electrical": "Elektrisch",
            "enum.electronic": "Elektronisch",
            "enum.hydraulic": "Hydraulisch",
            "enum.pneumatic": "Pneumatisch",
            "enum.rotating": "Rotierend",
            "enum.structural": "Strukturell",
            "enum.instrumentation": "Messtechnik",
            "enum.custom": "Benutzerdefiniert",
            "enum.functional": "Funktional",
            "enum.spatial": "Räumlich",
            "enum.processRelated": "Prozessbezogen",
            "enum.system": "System",
            "enum.underConstruction": "Im Bau",
            "enum.critical": "Kritisch",
            "enum.major": "Schwer",
            "enum.moderate": "Mäßig",
            "enum.minor": "Gering",
            "enum.negligible": "Vernachlässigbar",
            "enum.corrosion": "Korrosion",
            "enum.fatigue": "Ermüdung",
            "enum.wear": "Verschleiß",
            "enum.external": "Extern",
            "enum.other": "Sonstige",
            "enum.riskCriticality": "Risiko & Kritikalität",
            "enum.fmea": "FMEA",
            "enum.rcm": "RCM",
            "enum.checklist": "Checkliste",
            "enum.draft": "Entwurf",
            "enum.inProgress": "In Bearbeitung",
            "enum.completed": "Abgeschlossen",
            "enum.approved": "Genehmigt",
            "enum.rejected": "Abgelehnt",
            "enum.archived": "Archiviert",
            "enum.maintenance": "Wartung",
            "enum.inspection": "Inspektion",
            "enum.repair": "Reparatur",
            "enum.replacement": "Austausch",
            "enum.calibration": "Kalibrierung",
            "enum.lubrication": "Schmierung",
            "enum.cleaning": "Reinigung",
            "enum.testing": "Prüfung",
            "enum.operational": "Betriebsbereit",
            "enum.degraded": "Eingeschränkt",
            "enum.failed": "Ausgefallen",
            "enum.unknown": "Unbekannt",
            "enum.temperature": "Temperatur",
            "enum.pressure": "Druck",
            "enum.vibration": "Vibration",
            "enum.humidity": "Luftfeuchtigkeit",
            "enum.voltage": "Spannung",
            "enum.current": "Strom",
            "enum.rpm": "Drehzahl",
            "enum.flowRate": "Durchfluss",
            "enum.oilAnalysis": "Ölanalyse",
            "enum.corrosionRate": "Korrosionsrate",
            "enum.normal": "Normal",
            "enum.warning": "Warnung",
        ]
    ];
}

unittest {
    assert(translate("de", "nav.help") == "Hilfe");
    assert(translate("en", "nav.help") == "Help");
    assert(translate("fr", "nav.help") == "Help");
    assert(translate("en", "field.nextMaintenanceDate") == "Next maintenance date");
    assert(translate("de", "field.nextMaintenanceDate") == "Nächste Wartung");
    assert(translate("en", "list.showing", 1, 25, 80) == "Showing 1–25 of 80");
    assert(formatDate("de", "2026-12-03") == "03.12.2026");
    assert(formatDate("en", "2026-12-03T08:15:00Z") == "2026-12-03 08:15");
    assert(negotiateLanguage("de-DE,de;q=0.9,en;q=0.8") == "de");
    assert(negotiateLanguage("fr") == "en");
}
