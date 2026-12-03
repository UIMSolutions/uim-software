/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.presentation.http.messages;

import std.algorithm.searching : startsWith;
import std.string : toLower, strip;
import vibe.http.server : HTTPServerRequest;

@safe:

/// Server-side message catalogue (English / German) for API errors.
/// Clients may translate `error.code` themselves; `message` is pre-translated.
immutable string[string][string] catalogue;

shared static this() {
    catalogue = [
        "en": [
            "badRequest": "The request is invalid.",
            "validation": "Some fields contain invalid values.",
            "notFound": "The requested object was not found.",
            "conflict": "An object with this key already exists.",
            "unauthorized": "Please log on.",
            "missingToken": "Authorization header with Bearer token is missing.",
            "forbidden": "You are not authorized to perform this action.",
            "invalidCredentials": "Invalid user name or password.",
            "accountLocked": "Too many failed attempts. Please try again in a few minutes.",
            "accountDisabled": "Your account is disabled.",
            "sessionInvalid": "Your session is no longer valid. Please log on again.",
            "tokenMalformed": "The access token is malformed.",
            "tokenSignature": "The access token signature is invalid.",
            "tokenIssuer": "The access token was issued for a different service.",
            "tokenAlgorithm": "The access token algorithm is not accepted.",
            "tokenExpired": "Your session has expired. Please log on again.",
            "tokenNotYetValid": "The access token is not yet valid.",
            "tokenSubject": "The access token has no subject.",
            "externalIdentity": "This identity is managed by the identity provider.",
            "localLoginDisabled": "Local logon is disabled; use single sign-on.",
            "internal": "An internal error occurred."
        ],
        "de": [
            "badRequest": "Die Anfrage ist ungültig.",
            "validation": "Einige Felder enthalten ungültige Werte.",
            "notFound": "Das angeforderte Objekt wurde nicht gefunden.",
            "conflict": "Ein Objekt mit diesem Schlüssel existiert bereits.",
            "unauthorized": "Bitte melden Sie sich an.",
            "missingToken": "Authorization-Header mit Bearer-Token fehlt.",
            "forbidden": "Sie sind nicht berechtigt, diese Aktion auszuführen.",
            "invalidCredentials": "Ungültiger Benutzername oder ungültiges Kennwort.",
            "accountLocked": "Zu viele Fehlversuche. Bitte versuchen Sie es in einigen Minuten erneut.",
            "accountDisabled": "Ihr Konto ist deaktiviert.",
            "sessionInvalid": "Ihre Sitzung ist nicht mehr gültig. Bitte melden Sie sich erneut an.",
            "tokenMalformed": "Das Zugriffstoken ist fehlerhaft.",
            "tokenSignature": "Die Signatur des Zugriffstokens ist ungültig.",
            "tokenIssuer": "Das Zugriffstoken wurde für einen anderen Dienst ausgestellt.",
            "tokenAlgorithm": "Der Algorithmus des Zugriffstokens wird nicht akzeptiert.",
            "tokenExpired": "Ihre Sitzung ist abgelaufen. Bitte melden Sie sich erneut an.",
            "tokenNotYetValid": "Das Zugriffstoken ist noch nicht gültig.",
            "tokenSubject": "Das Zugriffstoken enthält keinen Benutzer.",
            "externalIdentity": "Diese Identität wird vom Identity Provider verwaltet.",
            "localLoginDisabled": "Die lokale Anmeldung ist deaktiviert; verwenden Sie Single Sign-On.",
            "internal": "Ein interner Fehler ist aufgetreten."
        ]
    ];
}

/// "de" when the client asks for German (sap-language / Accept-Language), else "en".
string languageOf(scope HTTPServerRequest req) {
    auto q = req.query.get("sap-language", "");
    if (q.length) return q.toLower.startsWith("de") ? "de" : "en";
    return req.headers.get("Accept-Language", "en").strip.toLower.startsWith("de") ? "de" : "en";
}

string message(string lang, string code) {
    if (auto l = lang in catalogue)
        if (auto m = code in *l) return *m;
    if (auto m = code in catalogue["en"]) return *m;
    return code;
}
