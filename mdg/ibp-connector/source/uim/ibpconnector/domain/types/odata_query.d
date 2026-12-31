module uim.ibpconnector.domain.types.odata_query;

struct ODataQuery
{
    string[] select;
    string filter;     /// OData V2 expression, e.g. PRDID eq 'IBP-100' and UOMTOID eq 'EA'
    string orderBy;
    long top = -1;     /// -1: not sent
    long skip;
    bool count;        /// ask for the total; SAP recommends this for the first page only
    string deltaId;    /// read the result of this key figure delta query
}
