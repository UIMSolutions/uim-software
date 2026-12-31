module uim.ibpconnector.domain.enumerations.delta_state;

import std.string : strip;
import std.uni : toLower;

/// Status values of getStatusKeyFigureDeltaLoad, as documented by SAP.
enum DeltaState { initial, processing, extractable, error, confirmed, cancelled, unknown }

DeltaState parseDeltaState(string text) @safe pure
{
    switch (text.strip.toLower)
    {
        case "initial": return DeltaState.initial;
        case "processing": return DeltaState.processing;
        case "extractable": return DeltaState.extractable;
        case "error": return DeltaState.error;
        case "confirmed": return DeltaState.confirmed;
        case "cancelled", "canceled": return DeltaState.cancelled;
        default: return DeltaState.unknown;
    }
}
