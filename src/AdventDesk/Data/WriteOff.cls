/// The write-off log: one row for every expired lot Sam wrote off.
/// Writing a lot off sets its quantity in SC_Data.ProductInventory to 0, so this
/// table is the only place that remembers how much was thrown away and when.
/// Rows are only ever added.
Class AdventDesk.Data.WriteOff Extends %Persistent [ SqlTableName = WriteOff ]
{

/// uid of the lot in SC_Data.ProductInventory
Property lotId As %String(MAXLEN = 100) [ Required ];

/// The label the lot had on the screen, for example LOT-015-001
Property lotCode As %String(MAXLEN = 50);

/// Product id of the part
Property item As %String(MAXLEN = 100);

Property itemName As %String(MAXLEN = 250);

/// Units that were on the shelf
Property quantity As %Numeric(SCALE = 2);

Property uom As %String(MAXLEN = 50);

/// YYYY-MM-DD
Property expirationDate As %String(MAXLEN = 10);

/// Application date of the write-off, YYYY-MM-DD
Property writtenOffOn As %String(MAXLEN = 10);

/// Server time of the write-off, UTC
Property writtenOffAt As %TimeStamp;

/// Account that pressed the button
Property writtenOffBy As %String(MAXLEN = 160);

Index LotIndex On lotId;

/// How much has been written off so far. Embedded SQL, so the caller needs no
/// SQL privilege on the table.
ClassMethod Totals(Output lots As %Integer, Output quantity As %Numeric)
{
    set lots = 0, quantity = 0
    &sql(SELECT COUNT(*), SUM(quantity) INTO :lots, :quantity FROM AdventDesk_Data.WriteOff)
    if SQLCODE '= 0 set lots = 0, quantity = 0
    set lots = +lots, quantity = +quantity
}

}
