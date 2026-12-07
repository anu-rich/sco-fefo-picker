/// The contest dataset as loaded into SC_Data, checked against the CSV files themselves.
Class FEFO.Test.DatasetTest Extends %UnitTest.TestCase
{

/// Contest file and SC_Data table, written out here rather than taken from the loader.
Parameter FILES = "locations.csv:Location,carriers.csv:Carrier,customers.csv:Customer,suppliers.csv:Supplier,products.csv:Product,BOM.csv:BOM,inventoryThresholds.csv:InventoryThreshold,productInventory.csv:ProductInventory,demandPlan.csv:DemandPlan,purchaseOrders.csv:PurchaseOrder,purchaseOrderLines.csv:PurchaseOrderLine,supplyShipments.csv:SupplyShipment,supplyShipmentLines.csv:SupplyShipmentLine,salesOrders.csv:SalesOrder,salesOrderLines.csv:SalesOrderLine,salesShipments.csv:SalesShipment,salesShipmentLines.csv:SalesShipmentLine";

Method TestEveryFileLoaded()
{
	set dir = ##class(FEFO.Setup).Home()_"data/contest/", total = 0
	for i = 1:1:$length(..#FILES, ",") {
		set pair = $piece(..#FILES, ",", i), file = $piece(pair, ":", 1), table = $piece(pair, ":", 2)
		set lines = ..DataLines(dir_file), total = total + lines
		do $$$AssertEquals(##class(FEFO.Data.Loader).Count(table), lines, table_" has one row per line of "_file)
	}
	do $$$AssertEquals(total, 30938, "the contest files hold 30,938 data rows")
}

/// The files were downloaded from the pinned commit of data/contest/manifest.json and each one matches its SHA-256.
Method TestDownloadedFromThePinnedCommit()
{
	set manifest = ##class(FEFO.Data.Contest).Manifest()
	do $$$AssertEquals(manifest.commit, "90f15b90705043aab2cd79092db925acc3604a62")
	do $$$AssertEquals(manifest.files.%Size(), 17)
	set dir = ##class(FEFO.Data.Contest).Folder(), iter = manifest.files.%GetIterator()
	while iter.%GetNext(.k, .file) {
		do $$$AssertEquals(##class(FEFO.Util.Http).FileSHA256(dir_file.name), file.sha256, file.name_" matches its SHA-256")
	}
	set source = ##class(FEFO.Data.Contest).Source()
	do $$$AssertTrue($isobject(source) && (source.commit = manifest.commit), "the download report is kept for GET /dataset")
	do $$$AssertEquals(##class(FEFO.Util.Http).Hex($char(0, 15, 16, 255)), "000f10ff")
	do $$$AssertEquals(##class(FEFO.Util.Http).SHA256("abc"), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", "SHA-256 test vector")
}

/// A file that cannot be had, or does not match its SHA-256, stops the install with a message that says so;
/// nothing is written.
Method TestADownloadThatFailsSaysWhy()
{
	set manifest = ##class(FEFO.Data.Contest).Manifest(), file = manifest.files.%Get(1)
	set path = ##class(%File).NormalizeDirectory($system.Util.ManagerDirectory()_"Temp")_"fefo-download-test.csv"
	do ##class(%File).Delete(path)
	set sc = ##class(FEFO.Data.Contest).Download(manifest.baseUrl_file.name, path, file.bytes, $translate($justify("", 64), " ", "0"))
	do $$$AssertTrue($$$ISERR(sc) && ($system.Status.GetErrorText(sc) [ "Contest dataset download failed"), $system.Status.GetErrorText(sc))
	do $$$AssertTrue($system.Status.GetErrorText(sc) [ "differs from the pinned", "a wrong checksum is named")
	do $$$AssertTrue('##class(%File).Exists(path), "nothing is written")
	set sc = ##class(FEFO.Data.Contest).Download(manifest.baseUrl_"no-such-file.csv", path, 1, file.sha256)
	do $$$AssertTrue($$$ISERR(sc) && ($system.Status.GetErrorText(sc) [ "HTTP 404"), $system.Status.GetErrorText(sc))
}

Method TestDeliveryDateFillsActualArrival()
{
	// SCO's shipment cubes read actualTimeOfArrival, so DeliveryDate fills both columns
	set sql = "SELECT SUM(CASE WHEN deliveredDateTime IS NOT NULL THEN 1 ELSE 0 END) AS delivered, "_
		"SUM(CASE WHEN actualTimeOfArrival IS NOT NULL THEN 1 ELSE 0 END) AS arrived FROM SC_Data.SupplyShipment"
	set rs = ##class(%SQL.Statement).%ExecDirect(, sql)
	do rs.%Next()
	do $$$AssertEquals(rs.%Get("delivered"), 1667, "1,667 supply shipments are delivered")
	do $$$AssertEquals(rs.%Get("arrived"), rs.%Get("delivered"), "each has an actual arrival time")
}

Method TestCoordinatesSplit()
{
	set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT latitude, longitude, name FROM SC_Data.Location WHERE uid = 'LOC-WARE-001'")
	do $$$AssertTrue(rs.%Next(), "the warehouse location exists")
	do $$$AssertEquals(+rs.%Get("latitude"), 40.26407)
	do $$$AssertEquals(+rs.%Get("longitude"), -76.79541)
	do $$$AssertEquals(rs.%Get("name"), "CrunchCo Distribution Center")
}

/// Non-empty lines after the header.
ClassMethod DataLines(path As %String) As %Integer
{
	set stream = ##class(%Stream.FileCharacter).%New(), n = -1
	do stream.LinkToFile(path)
	while 'stream.AtEnd {
		set line = $zstrip(stream.ReadLine(), "<>W")
		if line '= "" set n = n + 1
	}
	quit $select(n < 0:0, 1:n)
}

}
