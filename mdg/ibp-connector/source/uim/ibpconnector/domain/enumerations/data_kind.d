module uim.ibpconnector.domain.enumerations.data_kind;

import uim.ibpconnector.domain.exceptions.business_exception;

enum DataKind { planning, master }

DataKind parseDataKind(string text) @safe pure
{
    switch (text)
    {
        case "planning": return DataKind.planning;
        case "master": return DataKind.master;
        default: throw new ValidationException("Expected planning or master, got '" ~ text ~ "'");
    }
}
