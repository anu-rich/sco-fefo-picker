/// The contract of the FEFO Picker REST API (OpenAPI 2.0), written first; the API is generated from it.
/// <p>Compiling this class makes IRIS generate the dispatch class <class>FEFO.API.disp</class> (routes and
/// parameter passing) and keeps <class>FEFO.API.impl</class> (the implementation, one class method per
/// operationId) in step with it. <code>info.x-ISC_DispatchParent</code> makes the generated dispatch class
/// extend <class>FEFO.API.DispatchBase</class>, which checks every request against this same document before
/// it reaches the implementation (see <class>FEFO.API.Contract</class>).</p>
/// <p>The web application /fefo forwards /api/v1 to the dispatch class (<class>FEFO.API.Dispatch</class>),
/// and <code>GET /fefo/api/v1/openapi.json</code> serves this document.</p>
Class FEFO.API.spec Extends %REST.Spec [ DependsOn = FEFO.API.DispatchBase, ProcedureBlock ]
{

XData OpenAPI [ MimeType = application/json ]
{
{
  "swagger": "2.0",
  "info": {
    "title": "FEFO Picker API",
    "version": "1.3.0",
    "description": "First-expired-first-out picking for InterSystems Supply Chain Orchestrator. Reads SCO's inventory data (SC_Data.ProductInventory, DemandPlan, BOM, InventoryThreshold, Product) and the suppliers' despatch advices (OASIS UBL 2.x) and answers five questions: what to do today, which lot to pick next, how to split a quantity across lots, which lots the demand plan will not use before they are too old to ship, and which lots on the way to refuse before they are unloaded.\n\nRules. Days left = calendar days from the as-of date to the date of the expiration timestamp. A lot can be picked when it has available stock (quantity minus quantityReserved) and more days left than the minimum shelf life, 21 days by default (the contest's 'too soon to ship within the next 3 weeks'); expired lots (0 days left or fewer) never. FEFO order = expiration timestamp, then lot id; lots without an expiration date come last. Every endpoint uses the application's as-of date (2026-12-11 by default) unless asOf is given, so answers do not change from one day to the next.\n\nErrors always have the shape {\"error\":{\"status\":400,\"code\":\"invalid_parameter\",\"message\":\"...\",\"details\":[...]}}. Lists are paginated with limit and offset and return a page object (and a Link header with rel=next).",
    "license": {"name": "MIT"},
    "x-ISC_DispatchParent": "FEFO.API.DispatchBase"
  },
  "basePath": "/fefo/api/v1",
  "consumes": ["application/json"],
  "produces": ["application/json"],
  "securityDefinitions": {
    "basic": {"type": "basic", "description": "An IRIS user; the demo instance uses the Community Edition default superuser / SYS."}
  },
  "security": [{"basic": []}],
  "tags": [
    {"name": "Today", "description": "What to do today, in four answers"},
    {"name": "Picking", "description": "Next lot and pick plans"},
    {"name": "Expiry risk", "description": "FEFO simulation of the demand plan and the SCO issues raised from it"},
    {"name": "Goods in", "description": "Suppliers' despatch advices (OASIS UBL 2.x) checked lot by lot against the 21-day shipping rule before the goods arrive, and the suppliers compared"},
    {"name": "Inventory", "description": "Items, lots and the expiry summary"},
    {"name": "Application", "description": "Health, as-of date, dataset, contract"}
  ],
  "paths": {
    "/today": {
      "get": {
        "tags": ["Today"],
        "operationId": "getToday",
        "summary": "What to do today: the lots to refuse at the dock, the expired lots to pull, the lots on their last days, the part to order",
        "description": "Four answers, always in this order and with these ids. refuse: the lots on the way that would arrive with 21 days or fewer left, their value at the purchase price, and how many of them are on trucks whose estimated arrival is the as-of date or earlier; while the delivery notes generated for this entry are loaded, detail says that they are examples. pull: the expired lots still in stock. lastDays: the lots whose last pick day is the as-of date or the day after and that the demand plan will not use up. order: the part the demand plan runs short of first, the trucks on the way counted, with the units missing within 14 days and by the end of the plan, and the units on open purchase orders that no shipment carries yet. Each answer has an instruction (title), one line of figures (detail) and the page that shows the lots.",
        "parameters": [
          {"name": "asOf", "in": "query", "type": "string", "pattern": "^(\\d{4}-\\d{2}-\\d{2}|today)$", "x-fefo-format": "date-or-today", "description": "One-off as-of date (YYYY-MM-DD or today) instead of the application setting"}
        ],
        "responses": {
          "200": {"description": "The four answers", "schema": {"$ref": "#/definitions/Today"}},
          "400": {"$ref": "#/responses/BadRequest"},
          "401": {"$ref": "#/responses/Unauthorized"},
          "500": {"$ref": "#/responses/ServerError"}
        }
      }
    },
    "/items": {
      "get": {
        "tags": ["Inventory"],
        "operationId": "listItems",
        "summary": "Items with their stock by expiry status and the next lot to pick",
        "description": "Parts carry lots; kits (gift baskets) are built from parts by the BOM and report how many could be built from pickable stock.",
        "parameters": [
          {"name": "asOf", "in": "query", "type": "string", "pattern": "^(\\d{4}-\\d{2}-\\d{2}|today)$", "x-fefo-format": "date-or-today", "description": "One-off as-of date (YYYY-MM-DD or today) instead of the application setting"},
          {"name": "minShelfLifeDays", "in": "query", "type": "integer", "minimum": 0, "maximum": 365, "default": 21, "description": "A lot can be picked only with more days left than this"},
          {"name": "site", "in": "query", "type": "string", "maxLength": 50, "pattern": "^[A-Za-z0-9_.-]+$", "description": "Only this site (SCO location id); default every site"},
          {"name": "q", "in": "query", "type": "string", "maxLength": 100, "description": "Search in product id and name (case-insensitive)"},
          {"name": "kind", "in": "query", "type": "string", "enum": ["all", "part", "kit"], "default": "all", "description": "part = has lots; kit = built from parts"},
          {"name": "limit", "in": "query", "type": "integer", "minimum": 1, "maximum": 500, "default": 50},
          {"name": "offset", "in": "query", "type": "integer", "minimum": 0, "maximum": 1000000, "default": 0}
        ],
        "responses": {
          "200": {"description": "A page of items", "schema": {"$ref": "#/definitions/ItemPage"}},
          "400": {"$ref": "#/responses/BadRequest"},
          "401": {"$ref": "#/responses/Unauthorized"},
          "500": {"$ref": "#/responses/ServerError"}
        }
      }
    },
    "/items/{id}": {
      "get": {
        "tags": ["Inventory"],
        "operationId": "getItem",
        "summary": "One item: stock by expiry status, next lot, BOM components and inventory thresholds",
        "parameters": [
          {"name": "id", "in": "path", "required": true, "type": "string", "minLength": 1, "maxLength": 50, "description": "Product id, e.g. PART003 (case-insensitive)"},
          {"name": "asOf", "in": "query", "type": "string", "pattern": "^(\\d{4}-\\d{2}-\\d{2}|today)$", "x-fefo-format": "date-or-today", "description": "One-off as-of date (YYYY-MM-DD or today) instead of the application setting"},
          {"name": "minShelfLifeDays", "in": "query", "type": "integer", "minimum": 0, "maximum": 365, "default": 21, "description": "A lot can be picked only with more days left than this"},
          {"name": "site", "in": "query", "type": "string", "maxLength": 50, "pattern": "^[A-Za-z0-9_.-]+$", "description": "Only this site (SCO location id); default every site"}
        ],
        "responses": {
          "200": {"description": "The item", "schema": {"$ref": "#/definitions/Item"}},
          "400": {"$ref": "#/responses/BadRequest"},
          "401": {"$ref": "#/responses/Unauthorized"},
          "404": {"$ref": "#/responses/NotFound"},
          "500": {"$ref": "#/responses/ServerError"}
        }
      }
    },
    "/items/{id}/lots": {
      "get": {
        "tags": ["Inventory"],
        "operationId": "listItemLots",
        "summary": "The lots of an item in FEFO order, each with whether it can be picked and why not",
        "parameters": [
          {"name": "id", "in": "path", "required": true, "type": "string", "minLength": 1, "maxLength": 50, "description": "Product id, e.g. PART003 (case-insensitive)"},
          {"name": "asOf", "in": "query", "type": "string", "pattern": "^(\\d{4}-\\d{2}-\\d{2}|today)$", "x-fefo-format": "date-or-today", "description": "One-off as-of date (YYYY-MM-DD or today) instead of the application setting"},
          {"name": "minShelfLifeDays", "in": "query", "type": "integer", "minimum": 0, "maximum": 365, "default": 21, "description": "A lot can be picked only with more days left than this"},
          {"name": "site", "in": "query", "type": "string", "maxLength": 50, "pattern": "^[A-Za-z0-9_.-]+$", "description": "Only this site (SCO location id); default every site"},
          {"name": "pickable", "in": "query", "type": "string", "enum": ["all", "yes", "no"], "default": "all", "description": "Only lots that can (yes) or cannot (no) be picked"},
          {"name": "limit", "in": "query", "type": "integer", "minimum": 1, "maximum": 500, "default": 50},
          {"name": "offset", "in": "query", "type": "integer", "minimum": 0, "maximum": 1000000, "default": 0}
        ],
        "responses": {
          "200": {"description": "A page of lots", "schema": {"$ref": "#/definitions/LotPage"}},
          "400": {"$ref": "#/responses/BadRequest"},
          "401": {"$ref": "#/responses/Unauthorized"},
          "404": {"$ref": "#/responses/NotFound"},
          "500": {"$ref": "#/responses/ServerError"}
        }
      }
    },
    "/items/{id}/next-lot": {
      "get": {
        "tags": ["Picking"],
        "operationId": "getNextLot",
        "summary": "The in-stock lot to pick next: earliest expiry first, never expired or too close to expiry to ship",
        "description": "404 with code item_not_found for an unknown item, no_eligible_lot when no lot can be picked (the details say why: expired, too soon to ship, no stock, or a kit that has no lots of its own).",
        "parameters": [
          {"name": "id", "in": "path", "required": true, "type": "string", "minLength": 1, "maxLength": 50, "description": "Product id, e.g. PART003 (case-insensitive)"},
          {"name": "asOf", "in": "query", "type": "string", "pattern": "^(\\d{4}-\\d{2}-\\d{2}|today)$", "x-fefo-format": "date-or-today", "description": "One-off as-of date (YYYY-MM-DD or today) instead of the application setting"},
          {"name": "minShelfLifeDays", "in": "query", "type": "integer", "minimum": 0, "maximum": 365, "default": 21, "description": "A lot can be picked only with more days left than this"},
          {"name": "site", "in": "query", "type": "string", "maxLength": 50, "pattern": "^[A-Za-z0-9_.-]+$", "description": "Only this site (SCO location id); default every site"}
        ],
        "responses": {
          "200": {"description": "The lot to pick", "schema": {"$ref": "#/definitions/NextLot"}},
          "400": {"$ref": "#/responses/BadRequest"},
          "401": {"$ref": "#/responses/Unauthorized"},
          "404": {"$ref": "#/responses/NotFound"},
          "500": {"$ref": "#/responses/ServerError"}
        }
      }
    },
    "/pick-plans": {
      "post": {
        "tags": ["Picking"],
        "operationId": "createPickPlan",
        "summary": "Split requested quantities across lots in FEFO order",
        "description": "Lines are allocated in order from one shared pool, so two lines never get the same units. A kit line (gift basket) is exploded into its parts through the BOM. When stock is short the plan says so per line and per component (status partial or unfilled, shortages); with allowPartial false a short plan is refused with 409 insufficient_stock and the plan that would have been possible. The plan is computed, not stored: nothing is reserved and SCO's data does not change.",
        "parameters": [
          {"name": "body", "in": "body", "required": true, "schema": {"$ref": "#/definitions/PickPlanRequest"}}
        ],
        "responses": {
          "200": {"description": "The plan", "schema": {"$ref": "#/definitions/PickPlan"}},
          "400": {"$ref": "#/responses/BadRequest"},
          "401": {"$ref": "#/responses/Unauthorized"},
          "409": {"description": "allowPartial is false and the stock cannot cover every line; error.plan holds the possible plan", "schema": {"$ref": "#/definitions/Error"}},
          "415": {"$ref": "#/responses/UnsupportedMediaType"},
          "422": {"description": "A line names a product that does not exist", "schema": {"$ref": "#/definitions/Error"}},
          "500": {"$ref": "#/responses/ServerError"}
        }
      }
    },
    "/expiry-risk": {
      "get": {
        "tags": ["Expiry risk"],
        "operationId": "getExpiryRisk",
        "summary": "Lots that get too old to ship before the demand plan uses them, from a FEFO simulation of the plan",
        "description": "The basket demand plan (SC_Data.DemandPlan) is spread evenly over each period, exploded through the BOM into parts and consumed day by day, FEFO, from the lots that can be picked on that day; the lots on the way (the accepted lots of the despatch advices) count from their arrival day. A lot in stock is at risk when it is expired (reason expired), already too close to expiry to ship (tooSoonToShip), or will still hold stock on its last pick day, its expiration date minus minShelfLifeDays + 1 (notUsedInTime). Each lot comes with a severity (1 act today, 2 this week, 3 plan ahead), a suggested action and the SCO issue raised for it. Sorted by severity, then last pick date, then units at risk.",
        "parameters": [
          {"name": "asOf", "in": "query", "type": "string", "pattern": "^(\\d{4}-\\d{2}-\\d{2}|today)$", "x-fefo-format": "date-or-today", "description": "One-off as-of date (YYYY-MM-DD or today) instead of the application setting"},
          {"name": "minShelfLifeDays", "in": "query", "type": "integer", "minimum": 0, "maximum": 365, "default": 21, "description": "A lot can be picked only with more days left than this"},
          {"name": "site", "in": "query", "type": "string", "maxLength": 50, "pattern": "^[A-Za-z0-9_.-]+$", "description": "Only this site (SCO location id); default every site"},
          {"name": "demandFactor", "in": "query", "type": "number", "minimum": 0, "maximum": 10, "default": 1, "description": "What-if: multiply every demand plan quantity (rounded) by this factor"},
          {"name": "incoming", "in": "query", "type": "boolean", "default": true, "description": "What-if: false leaves out the lots on the way (the accepted lots of the despatch advices)"},
          {"name": "productId", "in": "query", "type": "string", "maxLength": 50, "pattern": "^[A-Za-z0-9_.-]+$", "description": "Only lots of this part"},
          {"name": "reason", "in": "query", "type": "string", "enum": ["expired", "tooSoonToShip", "notUsedInTime"], "description": "Only lots at risk for this reason"},
          {"name": "limit", "in": "query", "type": "integer", "minimum": 1, "maximum": 500, "default": 50},
          {"name": "offset", "in": "query", "type": "integer", "minimum": 0, "maximum": 1000000, "default": 0}
        ],
        "responses": {
          "200": {"description": "Summary and a page of lots at risk", "schema": {"$ref": "#/definitions/ExpiryRisk"}},
          "400": {"$ref": "#/responses/BadRequest"},
          "401": {"$ref": "#/responses/Unauthorized"},
          "500": {"$ref": "#/responses/ServerError"}
        }
      }
    },
    "/expiry-risk/products": {
      "get": {
        "tags": ["Expiry risk"],
        "operationId": "getExpiryRiskByProduct",
        "summary": "The same simulation per part: demand, units used, shortage and its first day, units at risk, thresholds",
        "parameters": [
          {"name": "asOf", "in": "query", "type": "string", "pattern": "^(\\d{4}-\\d{2}-\\d{2}|today)$", "x-fefo-format": "date-or-today", "description": "One-off as-of date (YYYY-MM-DD or today) instead of the application setting"},
          {"name": "minShelfLifeDays", "in": "query", "type": "integer", "minimum": 0, "maximum": 365, "default": 21, "description": "A lot can be picked only with more days left than this"},
          {"name": "site", "in": "query", "type": "string", "maxLength": 50, "pattern": "^[A-Za-z0-9_.-]+$", "description": "Only this site (SCO location id); default every site"},
          {"name": "demandFactor", "in": "query", "type": "number", "minimum": 0, "maximum": 10, "default": 1, "description": "What-if: multiply every demand plan quantity (rounded) by this factor"},
          {"name": "incoming", "in": "query", "type": "boolean", "default": true, "description": "What-if: false leaves out the lots on the way (the accepted lots of the despatch advices)"},
          {"name": "limit", "in": "query", "type": "integer", "minimum": 1, "maximum": 500, "default": 50},
          {"name": "offset", "in": "query", "type": "integer", "minimum": 0, "maximum": 1000000, "default": 0}
        ],
        "responses": {
          "200": {"description": "Summary and a page of parts", "schema": {"$ref": "#/definitions/ExpiryRiskProducts"}},
          "400": {"$ref": "#/responses/BadRequest"},
          "401": {"$ref": "#/responses/Unauthorized"},
          "500": {"$ref": "#/responses/ServerError"}
        }
      }
    },
    "/expiry-risk/issues": {
      "post": {
        "tags": ["Expiry risk"],
        "operationId": "syncExpiryRiskIssues",
        "summary": "Raise, update and close the SCO issues for lots at risk and incoming lots to refuse (as-of setting, 21-day rule)",
        "description": "One SCO issue per lot in stock at risk (POST /api/SC/scdata/v1/issues: triggerType API, triggerObjectId FEFOExpiryRisk, impactedObjectType ProductInventory, impactedObjectId = lot id, description = the suggested action) and one per incoming lot to refuse (triggerObjectId FEFODespatchAdvice, impactedObjectType SupplyShipment, impactedObjectId = shipment uid; reported under incoming). Changed lots get their open issue updated; lots no longer at risk get it closed (POST /api/SC/scbi/v1/closeissue). Runs by itself at every start, after every change of the as-of date and after a despatch advice is received or removed. Running it again changes nothing.",
        "parameters": [
          {"name": "dryRun", "in": "query", "type": "boolean", "default": false, "description": "Report what would change without changing anything in SCO"}
        ],
        "responses": {
          "200": {"description": "What changed", "schema": {"$ref": "#/definitions/IssueSync"}},
          "400": {"$ref": "#/responses/BadRequest"},
          "401": {"$ref": "#/responses/Unauthorized"},
          "500": {"$ref": "#/responses/ServerError"},
          "502": {"description": "SCO's issue API did not answer as expected", "schema": {"$ref": "#/definitions/Error"}}
        }
      }
    },
    "/issues/{uid}": {
      "get": {
        "tags": ["Expiry risk"],
        "operationId": "getIssue",
        "summary": "An SCO issue that this application raised, as SCO has it now",
        "description": "Read from SCO's Data API (GET /api/SC/scdata/v1/issues/{uid}) when asked, for a lot in stock at risk or a lot on the way to refuse. Issues of other applications answer 404.",
        "parameters": [
          {"name": "uid", "in": "path", "required": true, "type": "string", "minLength": 1, "maxLength": 128, "description": "The issueUid of a lot, e.g. FEFO-364c0237-1"}
        ],
        "responses": {
          "200": {"description": "The issue", "schema": {"$ref": "#/definitions/Issue"}},
          "401": {"$ref": "#/responses/Unauthorized"},
          "404": {"$ref": "#/responses/NotFound"},
          "500": {"$ref": "#/responses/ServerError"},
          "502": {"description": "SCO's issue API did not answer as expected", "schema": {"$ref": "#/definitions/Error"}}
        }
      }
    },
    "/despatch-advices": {
      "get": {
        "tags": ["Goods in"],
        "operationId": "listDespatchAdvices",
        "summary": "The despatch advices received for shipments on the way, with the goods-in check of every lot",
        "description": "Every received document checked for the as-of date: the expected arrival (the estimated delivery date, or the as-of date once that date has passed), the days past the estimated arrival (overdueDays) and past the date the supplier promised (daysPastPromised), the timing against the requested delivery date, SCO's view of the shipment, and per lot the days left at arrival and the verdict: refuse when the lot has minShelfLifeDays or fewer left at arrival, because no store shipment could take it; accept otherwise. Accepted lots of shipments still in transit are incoming supply of the expiry simulation, and plan says what the demand plan does with each one. Sorted by estimated arrival.",
        "parameters": [
          {"name": "asOf", "in": "query", "type": "string", "pattern": "^(\\d{4}-\\d{2}-\\d{2}|today)$", "x-fefo-format": "date-or-today", "description": "One-off as-of date (YYYY-MM-DD or today) instead of the application setting"},
          {"name": "minShelfLifeDays", "in": "query", "type": "integer", "minimum": 0, "maximum": 365, "default": 21, "description": "A lot must have more days left than this at arrival to be accepted"},
          {"name": "verdict", "in": "query", "type": "string", "enum": ["any", "refuse"], "default": "any", "description": "refuse: only the advices with a lot to refuse"},
          {"name": "supplierId", "in": "query", "type": "string", "maxLength": 50, "pattern": "^[A-Za-z0-9_.-]+$", "description": "Only this supplier (SCO supplier id)"},
          {"name": "limit", "in": "query", "type": "integer", "minimum": 1, "maximum": 500, "default": 50},
          {"name": "offset", "in": "query", "type": "integer", "minimum": 0, "maximum": 1000000, "default": 0}
        ],
        "responses": {
          "200": {"description": "Totals and a page of checked despatch advices", "schema": {"$ref": "#/definitions/DespatchAdvicePage"}},
          "400": {"$ref": "#/responses/BadRequest"},
          "401": {"$ref": "#/responses/Unauthorized"},
          "500": {"$ref": "#/responses/ServerError"}
        }
      },
      "post": {
        "tags": ["Goods in"],
        "operationId": "receiveDespatchAdvice",
        "summary": "Receive a supplier's UBL 2.x DespatchAdvice (advance ship notice) and check its lots",
        "description": "The body is an OASIS UBL 2.x DespatchAdvice document. Read: cbc:ID, cbc:IssueDate, cac:DespatchSupplierParty and cac:DeliveryCustomerParty (PartyIdentification/ID = SCO supplier and location ids), cac:Shipment/cbc:ID (the SCO supply shipment uid), cac:Shipment/cac:Delivery (EstimatedDeliveryPeriod, RequestedDeliveryPeriod, PromisedDeliveryPeriod, CarrierParty, Despatch) and, per cac:DespatchLine (one lot each), cbc:DeliveredQuantity, cac:OrderLineReference, cac:Item/cac:BuyersItemIdentification/cbc:ID (the SCO product id) and cac:Item/cac:ItemInstance/cac:LotIdentification (cbc:LotNumberID, cbc:ExpiryDate). The answer is the goods-in check. A stored document becomes incoming supply and the SCO issues are brought in line; sending a document with the same cbc:ID again replaces it.",
        "consumes": ["application/xml", "text/xml"],
        "parameters": [
          {"name": "body", "in": "body", "required": true, "description": "An OASIS UBL 2.x DespatchAdvice document", "schema": {"type": "string", "x-fefo-example-url": "../../ui/despatch-advice-example.xml"}},
          {"name": "dryRun", "in": "query", "type": "boolean", "default": false, "description": "Only check the document; nothing is stored"}
        ],
        "responses": {
          "200": {"description": "Checked (dryRun), or stored again: received says replaced or unchanged", "schema": {"$ref": "#/definitions/DespatchAdviceCheck"}},
          "201": {"description": "Stored as a new despatch advice", "schema": {"$ref": "#/definitions/DespatchAdviceCheck"}},
          "400": {"description": "The document cannot be used (code invalid_ubl, one detail per problem with the element path) or a parameter breaks the contract", "schema": {"$ref": "#/definitions/Error"}},
          "401": {"$ref": "#/responses/Unauthorized"},
          "415": {"$ref": "#/responses/UnsupportedMediaType"},
          "500": {"$ref": "#/responses/ServerError"}
        }
      }
    },
    "/despatch-advices/{id}": {
      "get": {
        "tags": ["Goods in"],
        "operationId": "getDespatchAdvice",
        "summary": "One despatch advice: the goods-in check of every lot and what the demand plan does with it",
        "parameters": [
          {"name": "id", "in": "path", "required": true, "type": "string", "minLength": 1, "maxLength": 64, "description": "cbc:ID of the despatch advice, e.g. DA-20261210-f4d42743"},
          {"name": "asOf", "in": "query", "type": "string", "pattern": "^(\\d{4}-\\d{2}-\\d{2}|today)$", "x-fefo-format": "date-or-today", "description": "One-off as-of date (YYYY-MM-DD or today) instead of the application setting"},
          {"name": "minShelfLifeDays", "in": "query", "type": "integer", "minimum": 0, "maximum": 365, "default": 21, "description": "A lot must have more days left than this at arrival to be accepted"}
        ],
        "responses": {
          "200": {"description": "The checked despatch advice", "schema": {"$ref": "#/definitions/DespatchAdviceCheck"}},
          "400": {"$ref": "#/responses/BadRequest"},
          "401": {"$ref": "#/responses/Unauthorized"},
          "404": {"$ref": "#/responses/NotFound"},
          "500": {"$ref": "#/responses/ServerError"}
        }
      },
      "delete": {
        "tags": ["Goods in"],
        "operationId": "deleteDespatchAdvice",
        "summary": "Remove a despatch advice (for example one the supplier cancelled); its lots stop being incoming supply",
        "parameters": [
          {"name": "id", "in": "path", "required": true, "type": "string", "minLength": 1, "maxLength": 64, "description": "cbc:ID of the despatch advice"}
        ],
        "responses": {
          "200": {"description": "Removed; the SCO issues were brought in line", "schema": {"$ref": "#/definitions/DespatchAdviceDeleted"}},
          "401": {"$ref": "#/responses/Unauthorized"},
          "404": {"$ref": "#/responses/NotFound"},
          "500": {"$ref": "#/responses/ServerError"}
        }
      }
    },
    "/despatch-advices/{id}/document": {
      "get": {
        "tags": ["Goods in"],
        "operationId": "getDespatchAdviceDocument",
        "summary": "The UBL document as received",
        "produces": ["application/xml"],
        "parameters": [
          {"name": "id", "in": "path", "required": true, "type": "string", "minLength": 1, "maxLength": 64, "description": "cbc:ID of the despatch advice"}
        ],
        "responses": {
          "200": {"description": "The DespatchAdvice document", "schema": {"type": "string"}},
          "401": {"$ref": "#/responses/Unauthorized"},
          "404": {"$ref": "#/responses/NotFound"}
        }
      }
    },
    "/suppliers": {
      "get": {
        "tags": ["Goods in"],
        "operationId": "listSuppliers",
        "summary": "The suppliers: deliveries on time against the promised date, shipments past it or past their estimated arrival, and the lots to refuse with their value",
        "description": "Deliveries are all supply shipments SCO shows as arrived; late means more than 8 hours after the time the supplier promised (committedTimeOfArrival), as in SCO's own SupplyShipmentCube and so in the Business KPI FEFOSupplierLatePromisedPct. The shipments in transit, those past their estimated arrival (overdueShipments), those past the promised date (pastPromisedShipments) and the lots to refuse come from the despatch advices, for the as-of date and the shelf-life rule. summary holds the same figures for all suppliers together. Sorted by the value to refuse, highest first.",
        "parameters": [
          {"name": "asOf", "in": "query", "type": "string", "pattern": "^(\\d{4}-\\d{2}-\\d{2}|today)$", "x-fefo-format": "date-or-today", "description": "One-off as-of date (YYYY-MM-DD or today) instead of the application setting"},
          {"name": "minShelfLifeDays", "in": "query", "type": "integer", "minimum": 0, "maximum": 365, "default": 21, "description": "A lot must have more days left than this at arrival to be accepted"},
          {"name": "limit", "in": "query", "type": "integer", "minimum": 1, "maximum": 500, "default": 50},
          {"name": "offset", "in": "query", "type": "integer", "minimum": 0, "maximum": 1000000, "default": 0}
        ],
        "responses": {
          "200": {"description": "Totals and a page of suppliers", "schema": {"$ref": "#/definitions/SupplierPage"}},
          "400": {"$ref": "#/responses/BadRequest"},
          "401": {"$ref": "#/responses/Unauthorized"},
          "500": {"$ref": "#/responses/ServerError"}
        }
      }
    },
    "/inventory/expiry": {
      "get": {
        "tags": ["Inventory"],
        "operationId": "getInventoryExpiry",
        "summary": "Lots, units and value in stock by expiry status, with exact percentages (the '% expiring inventory' tile)",
        "parameters": [
          {"name": "asOf", "in": "query", "type": "string", "pattern": "^(\\d{4}-\\d{2}-\\d{2}|today)$", "x-fefo-format": "date-or-today", "description": "One-off as-of date (YYYY-MM-DD or today) instead of the application setting"}
        ],
        "responses": {
          "200": {"description": "Counts by status", "schema": {"$ref": "#/definitions/InventoryExpiry"}},
          "400": {"$ref": "#/responses/BadRequest"},
          "401": {"$ref": "#/responses/Unauthorized"},
          "500": {"$ref": "#/responses/ServerError"}
        }
      }
    },
    "/health": {
      "get": {
        "tags": ["Application"],
        "operationId": "getHealth",
        "summary": "Application, version, as-of date, dataset, startup and issue sync state",
        "responses": {
          "200": {"description": "Health", "schema": {"$ref": "#/definitions/Health"}},
          "401": {"$ref": "#/responses/Unauthorized"}
        }
      }
    },
    "/as-of": {
      "get": {
        "tags": ["Application"],
        "operationId": "getAsOf",
        "summary": "The as-of setting, the date in effect and the rules",
        "responses": {
          "200": {"description": "The as-of date", "schema": {"$ref": "#/definitions/AsOf"}},
          "401": {"$ref": "#/responses/Unauthorized"}
        }
      },
      "put": {
        "tags": ["Application"],
        "operationId": "putAsOf",
        "summary": "Change the as-of setting until the next container start; cubes, KPIs and SCO issues follow",
        "parameters": [
          {"name": "body", "in": "body", "required": true, "schema": {"$ref": "#/definitions/AsOfChange"}}
        ],
        "responses": {
          "200": {"description": "The new as-of date, rebuilt cubes and the issue sync result", "schema": {"$ref": "#/definitions/AsOf"}},
          "400": {"$ref": "#/responses/BadRequest"},
          "401": {"$ref": "#/responses/Unauthorized"},
          "415": {"$ref": "#/responses/UnsupportedMediaType"},
          "500": {"$ref": "#/responses/ServerError"}
        }
      }
    },
    "/dataset": {
      "get": {
        "tags": ["Application"],
        "operationId": "getDataset",
        "summary": "Rows per SC_Data table: expected (from the contest files) and present",
        "responses": {
          "200": {"description": "Row counts", "schema": {"$ref": "#/definitions/Dataset"}},
          "401": {"$ref": "#/responses/Unauthorized"}
        }
      }
    },
    "/python": {
      "get": {
        "tags": ["Application"],
        "operationId": "getPython",
        "summary": "Embedded Python version and a shelf-life summary computed in Python",
        "parameters": [
          {"name": "asOf", "in": "query", "type": "string", "pattern": "^(\\d{4}-\\d{2}-\\d{2}|today)$", "x-fefo-format": "date-or-today", "description": "One-off as-of date (YYYY-MM-DD or today) instead of the application setting"}
        ],
        "responses": {
          "200": {"description": "Python facts", "schema": {"$ref": "#/definitions/PythonInfo"}},
          "400": {"$ref": "#/responses/BadRequest"},
          "401": {"$ref": "#/responses/Unauthorized"}
        }
      }
    },
    "/openapi.json": {
      "get": {
        "tags": ["Application"],
        "operationId": "getOpenAPI",
        "summary": "This contract (OpenAPI 2.0)",
        "responses": {
          "200": {"description": "The OpenAPI document", "schema": {"type": "object"}},
          "401": {"$ref": "#/responses/Unauthorized"}
        }
      }
    }
  },
  "responses": {
    "BadRequest": {"description": "A parameter or the body breaks the contract (codes invalid_parameter, invalid_body, invalid_json)", "schema": {"$ref": "#/definitions/Error"}},
    "Unauthorized": {"description": "No or wrong credentials (code unauthorized); answered with a Basic challenge", "schema": {"$ref": "#/definitions/Error"}},
    "NotFound": {"description": "Codes item_not_found, no_eligible_lot, despatch_advice_not_found, issue_not_found", "schema": {"$ref": "#/definitions/Error"}},
    "UnsupportedMediaType": {"description": "The body does not have a content type the operation consumes (code unsupported_media_type)", "schema": {"$ref": "#/definitions/Error"}},
    "ServerError": {"description": "Unexpected failure (code internal_error)", "schema": {"$ref": "#/definitions/Error"}}
  },
  "definitions": {
    "Error": {
      "type": "object",
      "required": ["error"],
      "properties": {
        "error": {
          "type": "object",
          "required": ["status", "code", "message"],
          "properties": {
            "status": {"type": "integer", "description": "The HTTP status code"},
            "code": {"type": "string", "enum": ["invalid_parameter", "invalid_body", "invalid_json", "invalid_ubl", "unauthorized", "not_found", "item_not_found", "no_eligible_lot", "despatch_advice_not_found", "issue_not_found", "method_not_allowed", "not_acceptable", "insufficient_stock", "unsupported_media_type", "unknown_product", "sco_api_error", "internal_error"]},
            "message": {"type": "string"},
            "details": {"type": "array", "items": {"$ref": "#/definitions/ErrorDetail"}},
            "plan": {"$ref": "#/definitions/PickPlan"}
          }
        }
      }
    },
    "ErrorDetail": {
      "type": "object",
      "required": ["message"],
      "properties": {
        "in": {"type": "string", "enum": ["path", "query", "body", "header", "data"]},
        "name": {"type": "string", "description": "Parameter or header name"},
        "pointer": {"type": "string", "description": "JSON pointer into a JSON body, e.g. /lines/0/quantity, or the element path in an XML body, e.g. /DespatchAdvice/cac:DespatchLine[2]/cbc:DeliveredQuantity"},
        "message": {"type": "string"}
      }
    },
    "Page": {
      "type": "object",
      "required": ["limit", "offset", "total"],
      "properties": {
        "limit": {"type": "integer"},
        "offset": {"type": "integer"},
        "total": {"type": "integer"},
        "nextOffset": {"type": "integer", "x-nullable": true}
      }
    },
    "ItemRef": {
      "type": "object",
      "required": ["productId", "name"],
      "properties": {
        "productId": {"type": "string"},
        "name": {"type": "string"}
      }
    },
    "Today": {
      "type": "object",
      "required": ["asOf", "minShelfLifeDays", "answers"],
      "properties": {
        "asOf": {"type": "string", "format": "date"},
        "minShelfLifeDays": {"type": "integer"},
        "answers": {"type": "array", "items": {"$ref": "#/definitions/TodayAnswer"}}
      }
    },
    "TodayAnswer": {
      "type": "object",
      "required": ["id", "title", "detail", "page", "units"],
      "properties": {
        "id": {"type": "string", "enum": ["refuse", "pull", "lastDays", "order"]},
        "title": {"type": "string", "description": "The instruction, e.g. Refuse 17 lots at the dock"},
        "detail": {"type": "string", "description": "One line of figures for people"},
        "page": {"type": "string", "description": "The page that shows the lots, relative to /fefo/ui/"},
        "lots": {"type": "integer"},
        "units": {"type": "number", "description": "Units of those lots; for order, the units missing by the end of the demand plan"},
        "refusedValue": {"type": "number", "description": "refuse: value of the lots at the purchase price"},
        "currency": {"type": "string", "x-nullable": true, "description": "refuse: currency of refusedValue; null without a price, mixed when there are several currencies"},
        "arrivingToday": {"type": "integer", "description": "refuse: lots on trucks whose estimated arrival is the as-of date or earlier"},
        "productId": {"type": "string", "description": "order: the part"},
        "firstShortageDate": {"type": "string", "format": "date", "description": "order: first day the plan needs more than the lots hold"},
        "onOrderUnits": {"type": "number", "description": "order: units on open purchase orders that no shipment carries yet"},
        "next14Days": {
          "type": "object",
          "description": "order: the same for the next 14 days, the as-of date included",
          "properties": {
            "to": {"type": "string", "format": "date", "description": "The last of the 14 days"},
            "units": {"type": "number", "description": "Units missing by then"},
            "onOrderUnits": {"type": "number", "description": "Units on open purchase orders that were asked for by then"}
          }
        }
      }
    },
    "Lot": {
      "type": "object",
      "required": ["lotId", "lot", "productId", "site", "quantity", "available", "expirationDate", "daysLeft", "status", "pickable"],
      "properties": {
        "lotId": {"type": "string", "description": "SCO ProductInventory uid (the contest data has no separate lot number)"},
        "lot": {"type": "string", "description": "The first 8 characters of lotId, as shown to pickers"},
        "productId": {"type": "string"},
        "site": {"type": "string"},
        "quantity": {"type": "number"},
        "reserved": {"type": "number"},
        "available": {"type": "number", "description": "quantity minus reserved"},
        "expiresAt": {"type": "string", "x-nullable": true, "description": "Expiration timestamp as stored (YYYY-MM-DD HH:MM:SS)"},
        "expirationDate": {"type": "string", "format": "date", "x-nullable": true},
        "daysLeft": {"type": "integer", "x-nullable": true},
        "status": {"type": "string", "enum": ["Expired", "TooSoonToShip", "OkToShip", "NoExpiryDate"]},
        "pickable": {"type": "boolean"},
        "skipReason": {"type": "string", "x-nullable": true, "enum": ["expired", "tooSoonToShip", "noStock"]}
      }
    },
    "LotPage": {
      "type": "object",
      "required": ["asOf", "minShelfLifeDays", "item", "items", "page"],
      "properties": {
        "asOf": {"type": "string", "format": "date"},
        "minShelfLifeDays": {"type": "integer"},
        "item": {"$ref": "#/definitions/ItemRef"},
        "items": {"type": "array", "items": {"$ref": "#/definitions/Lot"}},
        "page": {"$ref": "#/definitions/Page"}
      }
    },
    "StockByStatus": {
      "type": "object",
      "required": ["lots", "units"],
      "properties": {
        "lots": {"type": "integer"},
        "units": {"type": "number"}
      }
    },
    "Item": {
      "type": "object",
      "required": ["productId", "name", "kind", "stock"],
      "properties": {
        "productId": {"type": "string"},
        "name": {"type": "string"},
        "type": {"type": "string", "description": "SCO product type (Product or Part)"},
        "category": {"type": "string"},
        "family": {"type": "string"},
        "kind": {"type": "string", "enum": ["part", "kit"]},
        "stock": {
          "type": "object",
          "required": ["lots", "units", "pickableLots", "pickableUnits"],
          "properties": {
            "lots": {"type": "integer"},
            "units": {"type": "number"},
            "pickableLots": {"type": "integer"},
            "pickableUnits": {"type": "number"},
            "Expired": {"$ref": "#/definitions/StockByStatus"},
            "TooSoonToShip": {"$ref": "#/definitions/StockByStatus"},
            "OkToShip": {"$ref": "#/definitions/StockByStatus"}
          }
        },
        "nextLot": {"$ref": "#/definitions/Lot"},
        "components": {
          "type": "array",
          "items": {
            "type": "object",
            "required": ["productId", "name", "perKit"],
            "properties": {
              "productId": {"type": "string"},
              "name": {"type": "string"},
              "perKit": {"type": "number"},
              "pickableUnits": {"type": "number"}
            }
          }
        },
        "buildable": {"type": "integer", "description": "Kits only: complete kits the pickable stock of the components allows"},
        "threshold": {
          "type": "object",
          "x-nullable": true,
          "properties": {
            "lower": {"type": "number"},
            "upper": {"type": "number"},
            "pickableBelowLower": {"type": "boolean", "description": "Pickable units are below the lower inventory threshold"}
          }
        }
      }
    },
    "ItemPage": {
      "type": "object",
      "required": ["asOf", "minShelfLifeDays", "items", "page"],
      "properties": {
        "asOf": {"type": "string", "format": "date"},
        "minShelfLifeDays": {"type": "integer"},
        "items": {"type": "array", "items": {"$ref": "#/definitions/Item"}},
        "page": {"$ref": "#/definitions/Page"}
      }
    },
    "NextLot": {
      "type": "object",
      "required": ["asOf", "minShelfLifeDays", "item", "lot", "instruction", "alsoPickable", "skipped"],
      "properties": {
        "asOf": {"type": "string", "format": "date"},
        "minShelfLifeDays": {"type": "integer"},
        "site": {"type": "string", "x-nullable": true},
        "item": {"$ref": "#/definitions/ItemRef"},
        "lot": {"$ref": "#/definitions/Lot"},
        "instruction": {"type": "string", "description": "e.g. Take from lot 111f92ef (expires Jan 11, 31 days left)"},
        "alsoPickable": {"$ref": "#/definitions/StockByStatus"},
        "skipped": {
          "type": "object",
          "required": ["lots", "units", "expired", "tooSoonToShip"],
          "properties": {
            "lots": {"type": "integer", "description": "Lots with stock that expire before the chosen one and cannot be picked"},
            "units": {"type": "number"},
            "expired": {"type": "integer"},
            "tooSoonToShip": {"type": "integer"}
          }
        }
      }
    },
    "PickPlanRequest": {
      "type": "object",
      "required": ["lines"],
      "additionalProperties": false,
      "properties": {
        "lines": {"type": "array", "minItems": 1, "maxItems": 100, "items": {"$ref": "#/definitions/PickPlanRequestLine"}},
        "asOf": {"type": "string", "pattern": "^(\\d{4}-\\d{2}-\\d{2}|today)$", "x-fefo-format": "date-or-today", "description": "One-off as-of date instead of the application setting"},
        "minShelfLifeDays": {"type": "integer", "minimum": 0, "maximum": 365, "default": 21},
        "site": {"type": "string", "maxLength": 50, "pattern": "^[A-Za-z0-9_.-]+$"},
        "allowPartial": {"type": "boolean", "default": true, "description": "false: refuse (409) unless every line can be filled"},
        "reference": {"type": "string", "maxLength": 64, "description": "Your order or task reference, echoed back"}
      },
      "example": {"lines": [{"productId": "PART003", "quantity": 300}]}
    },
    "PickPlanRequestLine": {
      "type": "object",
      "required": ["productId", "quantity"],
      "additionalProperties": false,
      "properties": {
        "productId": {"type": "string", "minLength": 1, "maxLength": 50, "pattern": "^[A-Za-z0-9_.-]+$"},
        "quantity": {"type": "integer", "minimum": 1, "maximum": 1000000}
      }
    },
    "PickPlan": {
      "type": "object",
      "required": ["asOf", "minShelfLifeDays", "status", "totals", "lines", "picks", "shortages"],
      "properties": {
        "reference": {"type": "string", "x-nullable": true},
        "asOf": {"type": "string", "format": "date"},
        "minShelfLifeDays": {"type": "integer"},
        "site": {"type": "string", "x-nullable": true},
        "status": {"type": "string", "enum": ["complete", "partial", "unfilled"]},
        "totals": {
          "type": "object",
          "required": ["lines", "requestedUnits", "allocatedUnits", "shortUnits", "picks", "lots"],
          "properties": {
            "lines": {"type": "integer"},
            "requestedUnits": {"type": "number", "description": "Units of parts needed, after exploding kits"},
            "allocatedUnits": {"type": "number"},
            "shortUnits": {"type": "number"},
            "picks": {"type": "integer"},
            "lots": {"type": "integer", "description": "Distinct lots touched"}
          }
        },
        "lines": {"type": "array", "items": {"$ref": "#/definitions/PickPlanLine"}},
        "picks": {"type": "array", "items": {"$ref": "#/definitions/Pick"}},
        "shortages": {"type": "array", "items": {"$ref": "#/definitions/Shortage"}}
      }
    },
    "PickPlanLine": {
      "type": "object",
      "required": ["line", "productId", "name", "quantity", "kind", "status", "components"],
      "properties": {
        "line": {"type": "integer", "description": "1-based position in the request"},
        "productId": {"type": "string"},
        "name": {"type": "string"},
        "quantity": {"type": "integer"},
        "kind": {"type": "string", "enum": ["part", "kit"]},
        "status": {"type": "string", "enum": ["complete", "partial", "unfilled"]},
        "buildable": {"type": "integer", "description": "Kits only: complete kits the allocated parts make"},
        "components": {
          "type": "array",
          "items": {
            "type": "object",
            "required": ["productId", "name", "perUnit", "required", "allocated", "short"],
            "properties": {
              "productId": {"type": "string"},
              "name": {"type": "string"},
              "perUnit": {"type": "number"},
              "required": {"type": "number"},
              "allocated": {"type": "number"},
              "short": {"type": "number"}
            }
          }
        }
      }
    },
    "Pick": {
      "type": "object",
      "required": ["seq", "line", "productId", "name", "lotId", "lot", "site", "quantity", "expirationDate", "daysLeft", "lotRemaining", "instruction"],
      "properties": {
        "seq": {"type": "integer"},
        "line": {"type": "integer"},
        "productId": {"type": "string"},
        "name": {"type": "string"},
        "lotId": {"type": "string"},
        "lot": {"type": "string"},
        "site": {"type": "string"},
        "quantity": {"type": "number"},
        "expirationDate": {"type": "string", "format": "date", "x-nullable": true},
        "daysLeft": {"type": "integer", "x-nullable": true},
        "lotRemaining": {"type": "number", "description": "Units left in the lot after this pick (within this plan)"},
        "instruction": {"type": "string", "description": "e.g. Take 300 from lot 111f92ef (expires Jan 11, 31 days left)"}
      }
    },
    "Shortage": {
      "type": "object",
      "required": ["line", "productId", "name", "required", "allocated", "short"],
      "properties": {
        "line": {"type": "integer"},
        "productId": {"type": "string"},
        "name": {"type": "string"},
        "required": {"type": "number"},
        "allocated": {"type": "number"},
        "short": {"type": "number"}
      }
    },
    "Horizon": {
      "type": "object",
      "required": ["from", "days"],
      "properties": {
        "from": {"type": "string", "format": "date"},
        "to": {"type": "string", "format": "date", "x-nullable": true, "description": "Last day with planned demand"},
        "days": {"type": "integer"},
        "next14DaysTo": {"type": "string", "format": "date", "description": "Last of the 14 days of shortageNext14Days"}
      }
    },
    "RiskSummary": {
      "type": "object",
      "required": ["lotsInStock", "unitsInStock", "lotsAtRisk", "unitsAtRisk", "unitsAtRiskPercent", "byReason", "demandUnits", "usedUnits", "shortageUnits"],
      "properties": {
        "lotsInStock": {"type": "integer"},
        "unitsInStock": {"type": "number"},
        "lotsAtRisk": {"type": "integer"},
        "unitsAtRisk": {"type": "number"},
        "unitsAtRiskPercent": {"type": "number"},
        "byReason": {
          "type": "object",
          "properties": {
            "expired": {"$ref": "#/definitions/StockByStatus"},
            "tooSoonToShip": {"$ref": "#/definitions/StockByStatus"},
            "notUsedInTime": {"$ref": "#/definitions/StockByStatus"}
          }
        },
        "demandUnits": {"type": "number", "description": "Part units the plan needs from the as-of date on"},
        "usedUnits": {"type": "number", "description": "Units the simulation could pick for that demand, from stock and incoming lots"},
        "shortageUnits": {"type": "number", "description": "Demand that no lot in stock or on the way could fill"},
        "incoming": {
          "type": "object",
          "description": "The lots on the way (accepted lots of the despatch advices): units, units the plan uses, units not used before their last pick day",
          "properties": {
            "lots": {"type": "integer"},
            "units": {"type": "number"},
            "usedUnits": {"type": "number"},
            "lotsAtRisk": {"type": "integer"},
            "unitsAtRisk": {"type": "number"}
          }
        }
      }
    },
    "RiskLot": {
      "type": "object",
      "required": ["lotId", "lot", "productId", "name", "site", "quantity", "expirationDate", "daysLeft", "status", "usedByPlan", "atRisk", "reason", "severity", "action", "suggestedAction"],
      "properties": {
        "lotId": {"type": "string"},
        "lot": {"type": "string"},
        "productId": {"type": "string"},
        "name": {"type": "string"},
        "site": {"type": "string"},
        "quantity": {"type": "number", "description": "Available units on the as-of date"},
        "expirationDate": {"type": "string", "format": "date", "x-nullable": true},
        "daysLeft": {"type": "integer", "x-nullable": true},
        "status": {"type": "string", "enum": ["Expired", "TooSoonToShip", "OkToShip", "NoExpiryDate"]},
        "lastPickDate": {"type": "string", "format": "date", "x-nullable": true, "description": "Last day the lot can be picked under the minimum shelf life"},
        "usedByPlan": {"type": "number", "description": "Units the demand plan uses before the last pick day"},
        "atRisk": {"type": "number", "description": "Units left in the lot once it is too old to ship"},
        "reason": {"type": "string", "enum": ["expired", "tooSoonToShip", "notUsedInTime"]},
        "severity": {"type": "integer", "enum": [1, 2, 3], "description": "1 act today, 2 this week, 3 plan ahead"},
        "action": {"type": "string", "enum": ["writeOff", "donate", "markdown", "pullForward"]},
        "suggestedAction": {"type": "string", "description": "One line for people; also the SCO issue description (128 characters at most)"},
        "kits": {"type": "array", "items": {"type": "string"}, "description": "Gift baskets that use this part"},
        "issueUid": {"type": "string", "x-nullable": true, "description": "The SCO issue raised for this lot by the last issue sync"}
      }
    },
    "ExpiryRisk": {
      "type": "object",
      "required": ["asOf", "minShelfLifeDays", "demandFactor", "horizon", "summary", "items", "page"],
      "properties": {
        "asOf": {"type": "string", "format": "date"},
        "minShelfLifeDays": {"type": "integer"},
        "demandFactor": {"type": "number"},
        "incoming": {"type": "boolean", "description": "Whether the lots on the way were counted"},
        "site": {"type": "string", "x-nullable": true},
        "horizon": {"$ref": "#/definitions/Horizon"},
        "summary": {"$ref": "#/definitions/RiskSummary"},
        "items": {"type": "array", "items": {"$ref": "#/definitions/RiskLot"}},
        "page": {"$ref": "#/definitions/Page"}
      }
    },
    "RiskProduct": {
      "type": "object",
      "required": ["productId", "name", "lots", "units", "pickableUnitsNow", "demand", "used", "shortage", "shortageNext14Days", "atRisk", "lotsAtRisk"],
      "properties": {
        "productId": {"type": "string"},
        "name": {"type": "string"},
        "lots": {"type": "integer"},
        "units": {"type": "number"},
        "pickableUnitsNow": {"type": "number"},
        "incomingLots": {"type": "integer", "description": "Accepted lots on the way"},
        "incomingUnits": {"type": "number"},
        "firstArrivalDate": {"type": "string", "format": "date", "x-nullable": true, "description": "Expected arrival of the first lot on the way"},
        "incomingAtRisk": {"type": "number", "description": "Units of the lots on the way not used before their last pick day"},
        "demand": {"type": "number"},
        "used": {"type": "number"},
        "shortage": {"type": "number"},
        "shortageNext14Days": {"type": "number", "description": "The shortage of the next 14 days, the as-of date included"},
        "firstShortageDate": {"type": "string", "format": "date", "x-nullable": true, "description": "First day the plan needs more than the pickable lots hold"},
        "atRisk": {"type": "number"},
        "lotsAtRisk": {"type": "integer"},
        "lowerThreshold": {"type": "number", "x-nullable": true},
        "upperThreshold": {"type": "number", "x-nullable": true},
        "belowLowerThreshold": {"type": "boolean", "description": "Pickable units now are below the lower inventory threshold"},
        "kits": {"type": "array", "items": {"type": "string"}}
      }
    },
    "ExpiryRiskProducts": {
      "type": "object",
      "required": ["asOf", "minShelfLifeDays", "demandFactor", "horizon", "summary", "items", "page"],
      "properties": {
        "asOf": {"type": "string", "format": "date"},
        "minShelfLifeDays": {"type": "integer"},
        "demandFactor": {"type": "number"},
        "incoming": {"type": "boolean", "description": "Whether the lots on the way were counted"},
        "site": {"type": "string", "x-nullable": true},
        "horizon": {"$ref": "#/definitions/Horizon"},
        "summary": {"$ref": "#/definitions/RiskSummary"},
        "items": {"type": "array", "items": {"$ref": "#/definitions/RiskProduct"}},
        "page": {"$ref": "#/definitions/Page"}
      }
    },
    "IssueSync": {
      "type": "object",
      "required": ["asOf", "minShelfLifeDays", "dryRun", "triggerObjectId", "lotsAtRisk", "opened", "updated", "unchanged", "closed", "changes"],
      "properties": {
        "asOf": {"type": "string", "format": "date"},
        "minShelfLifeDays": {"type": "integer"},
        "dryRun": {"type": "boolean"},
        "triggerObjectId": {"type": "string"},
        "lotsAtRisk": {"type": "integer"},
        "opened": {"type": "integer"},
        "updated": {"type": "integer"},
        "unchanged": {"type": "integer"},
        "closed": {"type": "integer"},
        "failed": {"type": "integer", "description": "Calls SCO refused; each is listed in failures and retried by the next sync"},
        "failures": {"type": "array", "items": {"type": "object"}},
        "incoming": {"type": "object", "description": "The same for the incoming lots to refuse: triggerObjectId FEFODespatchAdvice, refusedLots, opened, updated, unchanged, closed, failed, changes"},
        "changes": {
          "type": "array",
          "items": {
            "type": "object",
            "required": ["change", "uid", "lotId"],
            "properties": {
              "change": {"type": "string", "enum": ["opened", "updated", "closed"]},
              "uid": {"type": "string"},
              "lotId": {"type": "string"},
              "severity": {"type": "integer"},
              "description": {"type": "string"}
            }
          }
        }
      }
    },
    "Issue": {
      "type": "object",
      "required": ["uid", "status", "severity", "description", "triggerObjectId", "impactedObjectType", "impactedObjectId"],
      "properties": {
        "uid": {"type": "string"},
        "status": {"type": "string", "description": "open or closed"},
        "severity": {"type": "integer", "description": "1 act today, 2 this week, 3 plan ahead"},
        "description": {"type": "string", "description": "The suggested action"},
        "triggerType": {"type": "string"},
        "triggerObjectId": {"type": "string", "description": "FEFOExpiryRisk for a lot in stock, FEFODespatchAdvice for a lot on the way"},
        "impactedObjectType": {"type": "string", "description": "ProductInventory or SupplyShipment"},
        "impactedObjectId": {"type": "string"}
      }
    },
    "DespatchAdviceLot": {
      "type": "object",
      "required": ["lineId", "lotNumber", "productId", "name", "quantity", "expiryDate", "daysLeftAtArrival", "lastPickDate", "pickableDays", "verdict"],
      "properties": {
        "lineId": {"type": "string", "description": "cbc:ID of the despatch line"},
        "lotNumber": {"type": "string", "description": "cac:LotIdentification/cbc:LotNumberID"},
        "productId": {"type": "string", "description": "cac:BuyersItemIdentification/cbc:ID, as SCO spells it"},
        "name": {"type": "string"},
        "quantity": {"type": "number", "description": "cbc:DeliveredQuantity"},
        "unitCode": {"type": "string"},
        "orderId": {"type": "string", "description": "The purchase order (cac:OrderLineReference/cac:OrderReference/cbc:ID)"},
        "orderLineId": {"type": "string", "description": "The purchase order line (cac:OrderLineReference/cbc:LineID)"},
        "manufactureDate": {"type": "string", "format": "date", "x-nullable": true},
        "expiryDate": {"type": "string", "format": "date", "description": "cac:LotIdentification/cbc:ExpiryDate"},
        "daysLeftAtArrival": {"type": "integer", "description": "Expiry date minus expected arrival, in calendar days"},
        "lastPickDate": {"type": "string", "format": "date", "description": "Last day the lot can be picked under the minimum shelf life"},
        "pickableDays": {"type": "integer", "description": "Days from arrival to the last pick day, both included; 0 for a lot to refuse"},
        "verdict": {"type": "string", "enum": ["accept", "refuse"]},
        "reason": {"type": "string", "x-nullable": true, "enum": ["expiredOnArrival", "tooShortToShip"]},
        "value": {"type": "number", "x-nullable": true, "description": "Quantity at the purchase price: value / quantity of the purchase order line in SCO; null when SCO has no such line"},
        "currency": {"type": "string", "x-nullable": true, "description": "Currency of value"},
        "issueUid": {"type": "string", "x-nullable": true, "description": "The SCO issue raised for a lot to refuse"},
        "plan": {
          "type": "object",
          "x-nullable": true,
          "description": "What the expiry simulation does with an accepted lot on the way: units the demand plan uses before its last pick day, units at risk",
          "properties": {
            "usedByPlan": {"type": "number"},
            "atRisk": {"type": "number"},
            "lastPickDate": {"type": "string", "format": "date"}
          }
        }
      }
    },
    "DespatchAdviceCheck": {
      "type": "object",
      "required": ["asOf", "minShelfLifeDays", "id", "issueDate", "supplier", "site", "shipmentId", "expectedArrival", "overdueDays", "daysPastPromised", "timing", "sco", "incoming", "summary", "lots", "warnings"],
      "properties": {
        "asOf": {"type": "string", "format": "date"},
        "minShelfLifeDays": {"type": "integer"},
        "id": {"type": "string", "description": "cbc:ID"},
        "uuid": {"type": "string"},
        "ublVersion": {"type": "string"},
        "issueDate": {"type": "string", "format": "date"},
        "supplier": {"$ref": "#/definitions/PartyRef"},
        "site": {"$ref": "#/definitions/PartyRef"},
        "shipmentId": {"type": "string", "description": "cac:Shipment/cbc:ID, the SCO supply shipment uid"},
        "carrier": {"$ref": "#/definitions/PartyRef"},
        "despatchDate": {"type": "string", "format": "date", "x-nullable": true},
        "estimatedArrival": {"type": "string", "format": "date", "x-nullable": true, "description": "cac:EstimatedDeliveryPeriod, or SCO's estimated arrival of the shipment when the document has none"},
        "requestedDelivery": {"type": "string", "format": "date", "x-nullable": true, "description": "cac:RequestedDeliveryPeriod, or SCO's requested arrival"},
        "promisedDelivery": {"type": "string", "format": "date", "x-nullable": true, "description": "The date the supplier promised: cac:PromisedDeliveryPeriod, or SCO's committed arrival"},
        "expectedArrival": {"type": "string", "format": "date", "description": "The estimated arrival, or the as-of date once that has passed"},
        "overdueDays": {"type": "integer", "description": "Days since the estimated arrival (ETA) passed without delivery; 0 when it has not passed"},
        "daysPastPromised": {"type": "integer", "description": "Days since the date the supplier promised passed without delivery; 0 when it has not passed"},
        "daysVersusRequested": {"type": "integer", "x-nullable": true, "description": "Expected arrival minus the requested delivery date: above 0 late, below 0 early"},
        "timing": {"type": "string", "enum": ["early", "onTime", "late", "unknown"]},
        "sco": {
          "type": "object",
          "properties": {
            "shipmentFound": {"type": "boolean"},
            "status": {"type": "string"},
            "delivered": {"type": "boolean"},
            "supplierMatches": {"type": "boolean"}
          }
        },
        "incoming": {"type": "boolean", "description": "SCO knows the shipment and it is not delivered: its accepted lots are incoming supply"},
        "summary": {
          "type": "object",
          "required": ["lots", "units", "acceptedLots", "acceptedUnits", "refusedLots", "refusedUnits", "refusedValue"],
          "properties": {
            "lots": {"type": "integer"},
            "units": {"type": "number"},
            "acceptedLots": {"type": "integer"},
            "acceptedUnits": {"type": "number"},
            "refusedLots": {"type": "integer"},
            "refusedUnits": {"type": "number"},
            "refusedValue": {"type": "number", "description": "Value of the lots to refuse at the purchase price"},
            "currency": {"type": "string", "x-nullable": true, "description": "Currency of refusedValue; null without a price, mixed when there are several currencies"}
          }
        },
        "lots": {"type": "array", "items": {"$ref": "#/definitions/DespatchAdviceLot"}},
        "warnings": {"type": "array", "items": {"type": "string"}, "description": "Where the document and SCO disagree"},
        "received": {"type": "string", "enum": ["created", "replaced", "unchanged", "checked"], "description": "POST only: what happened to the document"},
        "receivedAt": {"type": "string", "x-nullable": true},
        "source": {"type": "string", "description": "api, or file:NAME for the documents of the dataset"},
        "issues": {"type": "object", "description": "POST and DELETE: the result of bringing the SCO issues in line"}
      }
    },
    "PartyRef": {
      "type": "object",
      "x-nullable": true,
      "properties": {
        "id": {"type": "string", "description": "cac:PartyIdentification/cbc:ID"},
        "name": {"type": "string", "description": "cac:PartyName/cbc:Name"}
      }
    },
    "DespatchAdvicePage": {
      "type": "object",
      "required": ["asOf", "minShelfLifeDays", "summary", "items", "page"],
      "properties": {
        "asOf": {"type": "string", "format": "date"},
        "minShelfLifeDays": {"type": "integer"},
        "summary": {
          "type": "object",
          "description": "Totals over every received despatch advice, before the filters",
          "properties": {
            "advices": {"type": "integer"},
            "shipmentsInTransit": {"type": "integer"},
            "overdueShipments": {"type": "integer", "description": "In transit although their estimated arrival has passed"},
            "pastPromisedShipments": {"type": "integer", "description": "In transit although the date the supplier promised has passed"},
            "lots": {"type": "integer"},
            "units": {"type": "number"},
            "acceptedLots": {"type": "integer"},
            "acceptedUnits": {"type": "number"},
            "refusedLots": {"type": "integer"},
            "refusedUnits": {"type": "number"},
            "refusedValue": {"type": "number", "description": "Value of the lots to refuse at the purchase price"},
            "currency": {"type": "string", "x-nullable": true, "description": "Currency of refusedValue; null without a price, mixed when there are several currencies"}
          }
        },
        "items": {"type": "array", "items": {"$ref": "#/definitions/DespatchAdviceCheck"}},
        "page": {"$ref": "#/definitions/Page"}
      }
    },
    "SupplierFigures": {
      "type": "object",
      "required": ["deliveries", "onTime", "late", "onTimePercent", "shipmentsInTransit", "overdueShipments", "pastPromisedShipments", "refusedLots", "refusedUnits", "refusedValue"],
      "properties": {
        "supplierId": {"type": "string", "description": "SCO supplier id; absent in the total"},
        "name": {"type": "string"},
        "deliveries": {"type": "integer", "description": "Supply shipments that arrived and had a promised date"},
        "onTime": {"type": "integer", "description": "Arrived at most 8 hours after the promised time"},
        "late": {"type": "integer"},
        "onTimePercent": {"type": "number", "x-nullable": true, "description": "Two decimals; null without a delivery"},
        "shipmentsInTransit": {"type": "integer"},
        "overdueShipments": {"type": "integer", "description": "In transit although their estimated arrival has passed"},
        "pastPromisedShipments": {"type": "integer", "description": "In transit although the date the supplier promised has passed"},
        "refusedLots": {"type": "integer"},
        "refusedUnits": {"type": "number"},
        "refusedValue": {"type": "number", "description": "Value of the lots to refuse at the purchase price"},
        "currency": {"type": "string", "x-nullable": true, "description": "Currency of refusedValue; null without a price, mixed when there are several currencies"}
      }
    },
    "SupplierPage": {
      "type": "object",
      "required": ["asOf", "minShelfLifeDays", "summary", "items", "page"],
      "properties": {
        "asOf": {"type": "string", "format": "date"},
        "minShelfLifeDays": {"type": "integer"},
        "summary": {"$ref": "#/definitions/SupplierFigures"},
        "items": {"type": "array", "items": {"$ref": "#/definitions/SupplierFigures"}},
        "page": {"$ref": "#/definitions/Page"}
      }
    },
    "DespatchAdviceDeleted": {
      "type": "object",
      "required": ["id", "deleted"],
      "properties": {
        "id": {"type": "string"},
        "deleted": {"type": "boolean"},
        "issues": {"type": "object"}
      }
    },
    "InventoryExpiry": {
      "type": "object",
      "required": ["asOf", "shipWindowDays", "lots", "units", "unitsInStock", "percent", "value", "currency"],
      "properties": {
        "asOf": {"type": "string", "format": "date"},
        "shipWindowDays": {"type": "integer"},
        "lots": {"type": "object", "additionalProperties": {"type": "integer"}},
        "units": {"type": "object", "additionalProperties": {"type": "number"}},
        "unitsInStock": {"type": "number"},
        "percent": {"type": "object", "additionalProperties": {"type": "number"}, "description": "Share of units in stock per status, two decimals"},
        "value": {"type": "object", "additionalProperties": {"type": "number"}, "description": "Value of the units per status at the purchase price of their product: value / quantity over its purchase order lines in SCO; products without an order line, or with order lines in several currencies, are left out"},
        "currency": {"type": "string", "x-nullable": true, "description": "Currency of value; null without a price, mixed when there are several currencies"}
      }
    },
    "Health": {
      "type": "object",
      "required": ["status", "application", "version", "namespace", "asOf"],
      "properties": {
        "status": {"type": "string"},
        "application": {"type": "string"},
        "version": {"type": "string"},
        "namespace": {"type": "string"},
        "asOf": {"type": "string", "format": "date"},
        "dataset": {"type": "object"},
        "startup": {"type": "object"},
        "issues": {"type": "object", "description": "Result of the last issue sync"},
        "inboundIssues": {"type": "object", "description": "Result of the last sync of the issues for incoming lots to refuse"},
        "despatchAdvices": {"type": "integer", "description": "Despatch advices received"},
        "ipm": {"type": "object", "description": "Whether IPM knows the module (false when the image build had to compile the sources directly)"}
      }
    },
    "AsOf": {
      "type": "object",
      "required": ["setting", "date", "default", "shipWindowDays"],
      "properties": {
        "setting": {"type": "string"},
        "date": {"type": "string", "format": "date"},
        "default": {"type": "string"},
        "shipWindowDays": {"type": "integer"},
        "rules": {"type": "object"},
        "rebuiltCubes": {"type": "array", "items": {"type": "string"}},
        "issues": {"type": "object"}
      }
    },
    "AsOfChange": {
      "type": "object",
      "required": ["value"],
      "additionalProperties": false,
      "properties": {
        "value": {"type": "string", "pattern": "^(\\d{4}-\\d{2}-\\d{2}|today)$", "x-fefo-format": "date-or-today", "description": "YYYY-MM-DD or today"}
      },
      "example": {"value": "2026-12-11"}
    },
    "Dataset": {
      "type": "object",
      "required": ["rows", "expected", "loaded"],
      "properties": {
        "rows": {"type": "integer"},
        "expected": {"type": "integer"},
        "loaded": {"type": "boolean"},
        "source": {"type": "object", "x-nullable": true, "description": "Where the contest dataset was downloaded from: repository, pinned commit, and each file with its SHA-256"},
        "tables": {"type": "array", "items": {"type": "object"}}
      }
    },
    "PythonInfo": {
      "type": "object",
      "required": ["python", "asOf"],
      "properties": {
        "python": {"type": "string"},
        "implementation": {"type": "string"},
        "asOf": {"type": "string", "format": "date"},
        "lotsInStock": {"type": "integer"},
        "medianDaysLeft": {"type": "number", "x-nullable": true},
        "lotsPastWindow": {"type": "integer"}
      }
    }
  }
}
}

}
