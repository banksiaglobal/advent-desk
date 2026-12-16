/// What went wrong before and what was done about it: the cases GET
/// /issues/{id}/similar searches. A case comes from the casebook of the own dataset
/// (own-dataset/past-cases.csv) or is an SCO issue a person closed with a note of
/// what was done, not one the desk closed itself. Every case carries a vector of
/// its text, and IRIS Vector Search ranks the cases against the vector of an issue
/// (VECTOR_COSINE).
///
/// The table is a search index: everything in it can be made again from the file
/// and from SC_Data.Issue. All SQL here is embedded, so the caller needs no SQL
/// privilege on the table.
Class AdventDesk.Data.PastCase Extends %Persistent [ SqlTableName = PastCase ]
{

/// Length of the vectors, the same for the cases and for what is searched for
Parameter DIMENSIONS = 256;

/// CASE-001 for a case of the casebook, the uid of the issue for an SCO issue
Property caseId As %String(MAXLEN = 100) [ Required ];

/// casebook or issue
Property source As %String(MAXLEN = 20) [ Required ];

/// supplier, expiry, humidity, basket or manual
Property kind As %String(MAXLEN = 20);

/// The month it happened, YYYY-MM
Property happenedIn As %String(MAXLEN = 7);

/// What went wrong
Property what As %String(MAXLEN = 600);

/// What was done about it
Property fix As %String(MAXLEN = 1200);

/// What the row was made from: when this changes, the row is made again
Property stamp As %String(MAXLEN = 100);

/// The vector of the kind and of what went wrong (AdventDesk.Issues.Similar)
Property embedding As %Library.Vector(DATATYPE = "DOUBLE", LEN = 256);

Index CaseIndex On caseId [ Unique ];

/// Adds a case or replaces the one with the same id. vector is the list of numbers
/// TO_VECTOR takes: "0,0.5,0,..."
ClassMethod Store(caseId As %String, source As %String, kind As %String, happenedIn As %String, what As %String, fix As %String, stamp As %String, vector As %String) As %Status
{
    &sql(UPDATE AdventDesk_Data.PastCase
            SET source = :source, kind = :kind, happenedIn = :happenedIn, what = :what, fix = :fix, stamp = :stamp,
                embedding = TO_VECTOR(:vector, DOUBLE, 256)
          WHERE caseId = :caseId)
    if SQLCODE = 100 {
        &sql(INSERT INTO AdventDesk_Data.PastCase (caseId, source, kind, happenedIn, what, fix, stamp, embedding)
             VALUES (:caseId, :source, :kind, :happenedIn, :what, :fix, :stamp, TO_VECTOR(:vector, DOUBLE, 256)))
        // Somebody else stored the same case a moment ago
        if SQLCODE = -119 quit $$$OK
    }
    if SQLCODE < 0 quit $$$ERROR($$$SQLError, SQLCODE, $get(%msg))
    quit $$$OK
}

ClassMethod Remove(caseId As %String)
{
    &sql(DELETE FROM AdventDesk_Data.PastCase WHERE caseId = :caseId)
}

/// What the case was made from, "" when there is no such case
ClassMethod Stamp(caseId As %String) As %String
{
    set stamp = ""
    &sql(SELECT stamp INTO :stamp FROM AdventDesk_Data.PastCase WHERE caseId = :caseId)
    quit $select(SQLCODE = 0: stamp, 1: "")
}

/// Number of cases, of one source or of all
ClassMethod Count(source As %String = "") As %Integer
{
    set cases = 0
    &sql(SELECT COUNT(*) INTO :cases FROM AdventDesk_Data.PastCase WHERE :source IS NULL OR source = :source)
    quit $select(SQLCODE = 0: +cases, 1: 0)
}

/// The ids of the cases of a source: ids(caseId) = ""
ClassMethod Ids(source As %String, Output ids)
{
    kill ids
    &sql(DECLARE IdCursor CURSOR FOR SELECT caseId FROM AdventDesk_Data.PastCase WHERE source = :source)
    &sql(OPEN IdCursor)
    for {
        &sql(FETCH IdCursor INTO :caseId)
        quit:SQLCODE'=0
        set ids(caseId) = ""
    }
    &sql(CLOSE IdCursor)
}

/// The cases nearest to a vector, nearest first, by IRIS Vector Search:
///   found(n) = $listbuild(caseId, source, kind, happenedIn, what, fix, cosine)
/// except is a case to leave out: an issue is not a past case of itself.
ClassMethod Nearest(vector As %String, except As %String = "", limit As %Integer = 3, Output found) As %Status
{
    kill found
    set n = 0
    &sql(DECLARE NearCursor CURSOR FOR
         SELECT TOP :limit caseId, source, kind, happenedIn, what, fix,
                VECTOR_COSINE(embedding, TO_VECTOR(:vector, DOUBLE, 256)) AS similarity
           FROM AdventDesk_Data.PastCase
          WHERE caseId <> :except OR :except IS NULL
          ORDER BY similarity DESC)
    &sql(OPEN NearCursor)
    if SQLCODE < 0 quit $$$ERROR($$$SQLError, SQLCODE, $get(%msg))
    for {
        &sql(FETCH NearCursor INTO :caseId, :source, :kind, :happenedIn, :what, :fix, :similarity)
        quit:SQLCODE'=0
        set found($increment(n)) = $listbuild(caseId, source, kind, happenedIn, what, fix, +similarity)
    }
    set sc = $select(SQLCODE < 0: $$$ERROR($$$SQLError, SQLCODE, $get(%msg)), 1: $$$OK)
    &sql(CLOSE NearCursor)
    quit sc
}

}
