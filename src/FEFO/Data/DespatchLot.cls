/// One lot of a received despatch advice (<class>FEFO.Data.DespatchAdvice</class>): one UBL cac:DespatchLine
/// with its order line reference, item and cac:ItemInstance/cac:LotIdentification.
Class FEFO.Data.DespatchLot Extends %Persistent [ Final ]
{

Property AdviceId As %String(MAXLEN = 64) [ Required ];

/// cbc:ID of the despatch line.
Property LineId As %String(MAXLEN = 64) [ Required ];

Property ShipmentId As %String(MAXLEN = 64);

Property SiteId As %String(MAXLEN = 64);

/// cac:OrderLineReference/cac:OrderReference/cbc:ID: the SCO purchase order uid.
Property OrderId As %String(MAXLEN = 64);

/// cac:OrderLineReference/cbc:LineID: the purchase order line number.
Property OrderLineId As %String(MAXLEN = 64);

/// cac:Item/cac:BuyersItemIdentification/cbc:ID: the SCO product id.
Property ProductId As %String(MAXLEN = 64);

Property ProductName As %String(MAXLEN = 200);

/// cbc:DeliveredQuantity.
Property Quantity As %Numeric(SCALE = 3);

Property UnitCode As %String(MAXLEN = 10);

/// cac:LotIdentification/cbc:LotNumberID.
Property LotNumber As %String(MAXLEN = 64);

Property ManufactureDate As %Date;

/// cac:LotIdentification/cbc:ExpiryDate.
Property ExpiryDate As %Date;

Index LineIndex On (AdviceId, LineId) [ Unique ];

Index AdviceIndex On AdviceId;

}
