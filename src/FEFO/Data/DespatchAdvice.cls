/// A supplier's despatch advice (OASIS UBL 2.x DespatchAdvice) as received: its header, the document itself
/// and where it came from. Its lots are rows of <class>FEFO.Data.DespatchLot</class>. Written by
/// <class>FEFO.Inbound.GoodsIn</class>; receiving a document with the same id again replaces it.
Class FEFO.Data.DespatchAdvice Extends %Persistent [ Final ]
{

/// cbc:ID of the document.
Property AdviceId As %String(MAXLEN = 64) [ Required ];

Property UUID As %String(MAXLEN = 64);

Property UBLVersion As %String(MAXLEN = 10);

Property IssueDate As %Date;

Property IssueTime As %String(MAXLEN = 30);

/// SCO supplier id (DespatchSupplierParty).
Property SupplierId As %String(MAXLEN = 64);

Property SupplierName As %String(MAXLEN = 200);

/// SCO location id of the receiving site (DeliveryCustomerParty).
Property SiteId As %String(MAXLEN = 64);

Property SiteName As %String(MAXLEN = 200);

/// SCO supply shipment uid (cac:Shipment/cbc:ID).
Property ShipmentId As %String(MAXLEN = 64);

Property CarrierId As %String(MAXLEN = 64);

Property CarrierName As %String(MAXLEN = 200);

Property DespatchDate As %Date;

/// cac:EstimatedDeliveryPeriod.
Property EstimatedArrival As %Date;

/// cac:RequestedDeliveryPeriod.
Property RequestedDelivery As %Date;

/// cac:PromisedDeliveryPeriod.
Property PromisedDelivery As %Date;

/// The purchase orders it references, comma separated.
Property OrderReferences As %String(MAXLEN = 4000);

Property Lines As %Integer;

Property Units As %Numeric(SCALE = 3);

Property ReceivedAt As %TimeStamp;

/// api, or file:NAME for the documents loaded at install.
Property Source As %String(MAXLEN = 200);

Property DocumentSHA256 As %String(MAXLEN = 64);

/// The document as received.
Property Document As %Stream.GlobalCharacter;

Index AdviceIdIndex On AdviceId [ Unique ];

Index ShipmentIndex On ShipmentId;

}
