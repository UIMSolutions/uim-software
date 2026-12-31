module uim.ibpconnector.domain.types.delta;

struct DeltaDefinition
{
    string id, description, planningArea;
    string[] select;
    string filter;
}
