Include %occInclude

/// Installation and runtime entry points of the application.
/// <ul>
/// <li><method>Activate</method>: run by IPM after the module is compiled (and by the Docker installer
/// if IPM cannot be installed). Makes sure the REST API is generated from its OpenAPI document, copies
/// the web, Python, KPI and data files, creates the web application, enables Analytics on the
/// namespace's CSP application, downloads the contest dataset from its pinned commit (SHA-256 checked)
/// and loads it, receives the suppliers' despatch advices of data/own/, loads the IRIS BI dashboard and
/// schedules the as-of refresh task. Running it again is harmless.</li>
/// <li><method>FinishInstall</method>: builds the cubes after zpm "load" has committed the install
/// (zpm runs Activate inside a transaction).</li>
/// <li><method>AfterStart</method>: run by the container each time it starts. Applies AS_OF_DATE,
/// deploys the Business KPIs through SCO's Analytics API and raises the SCO issues for lots at expiry
/// risk and for incoming lots to refuse, then marks the container ready.</li>
/// <li><method>RunTests</method>: the ObjectScript unit tests, for people and CI.</li>
/// <li><method>Verify</method>: checks an installation, one line per check.</li>
/// </ul>
Class FEFO.Setup
{

Parameter APPNAME = "sco-fefo-picker";

Parameter VERSION = "1.2.0";

/// The web application with the pages (/ui/) and the REST API (/api/v1/).
Parameter WEBAPP = "/fefo";

/// The IRIS BI dashboard shipped in src/dfi/.
Parameter DASHBOARD = "FEFO/Expiry at risk.dashboard";

/// Written when AfterStart has finished; the container healthcheck looks for it.
Parameter READYFILE = "/tmp/fefo-ready";

/// Folder holding the installed web, python, kpi and data files: &lt;mgr&gt;/fefo/.
ClassMethod Home() As %String
{
	quit ##class(%File).NormalizeDirectory("fefo", $system.Util.ManagerDirectory())
}

/// IPM Activate step. <var>root</var> is the module's source folder (IPM passes ${root}).
ClassMethod Activate(root As %String = "", verbose As %Boolean = 1) As %Status
{
	set sc = $$$OK
	try {
		if root = "" set root = $get(^FEFO.Config("root"))
		if root = "" $$$ThrowStatus($$$ERROR($$$GeneralError, "Module source folder not given"))
		set root = ##class(%File).NormalizeDirectory(root)
		set ^FEFO.Config("root") = root
		if $get(^FEFO.Config("asOf")) = "" set ^FEFO.Config("asOf") = ##class(FEFO.AsOf).#DEFAULT
		do ..Step("REST API generated from its OpenAPI document (FEFO.API.disp)", ..GenerateAPI(), verbose)
		do ..Step("Files copied to "_..Home(), ..CopyFiles(root), verbose)
		do ..Step("Web application "_..#WEBAPP, ..WebApplication(), verbose)
		do ..Step("Analytics enabled on /csp/"_$zconvert($namespace, "L"), ..EnableAnalytics(), verbose)
		set loadedNow = 0
		if verbose write "Transaction level: ", $tlevel, !
		if ..DemoData() {
			do ..Step("Contest dataset downloaded from its pinned commit, SHA-256 checked", ##class(FEFO.Data.Contest).Fetch(root, verbose), verbose)
			do ..Step("Contest dataset", ##class(FEFO.Data.Loader).Load(, .loadedNow, verbose), verbose)
			do ..Step("Despatch advices received (data/own/despatch-advices)", ##class(FEFO.Inbound.GoodsIn).ReceiveFolder(..Home()_"data/own/despatch-advices/", verbose), verbose)
		} elseif verbose {
			write "SC_Data already holds this instance's own data: the demo data (the contest dataset and the despatch advices of data/own/) is left out", !
		}
		set ^FEFO.Config("finish") = $select(loadedNow:"scoCubes ", 1:"")_"cubes"
		if $tlevel {
			// zpm "load" runs this step inside a transaction. SCO's per-minute task synchronizes cubes over
			// the rows just loaded and can keep a cube locked until they are committed, so building cubes
			// here could wait for ever: FinishInstall builds them after the commit.
			if verbose write "Cubes: built after the install is committed (FinishInstall)", !
		} else {
			do ..Step("Cubes", ..FinishInstall(verbose), verbose)
		}
		// the dashboard is not needed by the API: a failure is reported, and the tests catch it
		do ..Note("IRIS BI pivots and dashboard", ..LoadDashboards(root_"src/dfi/", verbose))
		do ..Step("Daily as-of refresh task", ..ScheduleTask(), verbose)
	} catch ex {
		set sc = ex.AsStatus()
	}
	quit sc
}

/// Container start hook (docker/after-start.sh). Output goes to /tmp/fefo-after-start.log.
ClassMethod AfterStart() As %Status
{
	set sc = $$$OK, t0 = $zhorolog
	kill ^FEFO.State("ready")
	try {
		write "After start, ", $zdatetime($horolog, 3), !
		set env = $zstrip($system.Util.GetEnviron("AS_OF_DATE"), "<>W")
		if env '= "" {
			if ##class(FEFO.AsOf).Resolve(env) = "" {
				write "AS_OF_DATE '", env, "' is neither YYYY-MM-DD nor 'today'; keeping ", ##class(FEFO.AsOf).Setting(), !
			} else {
				set ^FEFO.Config("asOf") = $zconvert(env, "L")
			}
		}
		do ..Step("Install finished", ..FinishInstall(1), 1)
		set rebuilt = ""
		do ..Step("As-of date "_##class(FEFO.AsOf).Date()_" (setting: "_##class(FEFO.AsOf).Setting()_")", ##class(FEFO.AsOf).Refresh(0, .rebuilt), 1)
		if rebuilt '= "" write "  rebuilt cubes: ", rebuilt, !
		set version = ""
		do ..Step("SCO REST API through "_##class(FEFO.Util.SCORest).Base(), ##class(FEFO.Util.SCORest).WaitReady(300, .version), 1)
		write "  SCO backend version ", version, !
		do ..Step("Business KPIs", ##class(FEFO.KPI.Deploy).All(), 1)
		// The issue sync talks to SCO's issue API; if it fails the application still starts, the failure
		// shows in /api/v1/health and the next sync (POST /api/v1/expiry-risk/issues) repairs it.
		set issues = ""
		set issueStatus = ##class(FEFO.Risk.Issues).Sync(0, .issues)
		if $$$ISOK(issueStatus) {
			write "SCO issues for lots at expiry risk: OK (", issues.lotsAtRisk, " lots at risk; opened ", issues.opened, ", updated ", issues.updated, ", unchanged ", issues.unchanged, ", closed ", issues.closed, ")", !
		} else {
			write "SCO issues for lots at expiry risk: FAILED ", $system.Status.GetErrorText(issueStatus), !
		}
		set inbound = ""
		set inboundStatus = ##class(FEFO.Inbound.Issues).Sync(0, .inbound)
		if $$$ISOK(inboundStatus) {
			write "SCO issues for incoming lots to refuse: OK (", inbound.refusedLots, " lots; opened ", inbound.opened, ", updated ", inbound.updated, ", unchanged ", inbound.unchanged, ", closed ", inbound.closed, ")", !
		} else {
			write "SCO issues for incoming lots to refuse: FAILED ", $system.Status.GetErrorText(inboundStatus), !
		}
		if '..IPMRegistered() write "WARNING: the module ", ..#APPNAME, " is NOT registered with IPM (see the image build log); FEFO.Test.IPMTest fails", !
		set ^FEFO.State("ready") = $zdatetime($horolog, 3)
		do ..WriteFile(..#READYFILE, ^FEFO.State("ready"))
		write "Ready after ", $fnumber($zhorolog - t0, "", 1), " s", !
	} catch ex {
		set sc = ex.AsStatus()
		write "After start FAILED: ", $system.Status.GetErrorText(sc), !
	}
	quit sc
}

/// Run the ObjectScript unit tests (tests/FEFO/Test/*.cls) and print a summary.
/// The process ends with exit status 1 when a test fails, so the calling shell (and CI) sees it.
ClassMethod RunTests(dir As %String = "") As %Status
{
	if dir = "" set dir = $get(^FEFO.Config("root"))_"tests/"
	set dir = ##class(%File).NormalizeDirectory(dir)
	if '##class(%File).DirectoryExists(dir_"FEFO") {
		write "No unit tests found in ", dir, !
		do $system.Process.Terminate($job, 1)
	}
	set ^UnitTestRoot = dir
	set previous = $order(^UnitTest.Result(""), -1)
	set sc = ##class(%UnitTest.Manager).RunTest("FEFO", "/nodelete")
	set id = $order(^UnitTest.Result(""), -1), passed = 0, failed = 0
	if (id = "") || (id = previous) {
		write "UNIT TESTS FAILED: no test results were recorded", !
		if $$$ISERR(sc) write "RunTest: ", $system.Status.GetErrorText(sc), !
		do $system.Process.Terminate($job, 1)
	}
	set suite = ""
	for {
		set suite = $order(^UnitTest.Result(id, suite))
		quit:suite=""
		set case = ""
		for {
			set case = $order(^UnitTest.Result(id, suite, case))
			quit:case=""
			set method = "", methods = 0
			for {
				set method = $order(^UnitTest.Result(id, suite, case, method))
				quit:method=""
				set methods = methods + 1
				set node = $get(^UnitTest.Result(id, suite, case, method))
				if $listget(node, 1) = 1 {
					set passed = passed + 1
					continue
				}
				set failed = failed + 1
				write !, "FAILED ", case, ":", method, "  ", $listtostring(node, " | ", 1), !
				set n = ""
				for {
					set n = $order(^UnitTest.Result(id, suite, case, method, n))
					quit:n=""
					set assert = $get(^UnitTest.Result(id, suite, case, method, n))
					if $listget(assert, 1) '= 1 write "    ", $listtostring(assert, " | ", 1), !
				}
			}
			if 'methods && ($listget($get(^UnitTest.Result(id, suite, case)), 1) '= 1) {
				set failed = failed + 1
				write !, "FAILED ", case, "  ", $listtostring($get(^UnitTest.Result(id, suite, case)), " | ", 1), !
			}
		}
	}
	write !, "Unit tests: ", passed, " passed, ", failed, " failed (result ", id, ")", !
	if $$$ISERR(sc) write "RunTest: ", $system.Status.GetErrorText(sc), !
	if failed || 'passed || $$$ISERR(sc) {
		write "UNIT TESTS FAILED", !
		do $system.Process.Terminate($job, 1)
	}
	write "UNIT TESTS PASSED", !
	quit $$$OK
}

/// Check the installation; one line per check. Returns an error when a check fails.
ClassMethod Verify() As %Status
{
	set failed = ""
	do ..Check("web application "_..#WEBAPP, ..WebApplicationExists(), "", .failed)
	// dataset
	set state = ##class(FEFO.API.impl).DatasetState()
	do ..Check("dataset loaded", state.loaded, state.rows_" of "_state.expected_" rows", .failed)
	// as-of cube versus SQL
	set facts = "", sc = $$$OK
	try {
		set rs = ##class(%DeepSee.ResultSet).%ExecuteDirect("SELECT FROM [FEFOLotExpiry]", , .sc)
		if $isobject(rs) set facts = rs.%GetOrdinalValue()
	} catch ex { set sc = ex.AsStatus() }
	set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) AS n FROM SC_Data.ProductInventory WHERE quantity > 0")
	set lots = $select(rs.%Next():rs.%Get("n"), 1:-1)
	do ..Check("as-of cube FEFOLotExpiry", (facts = lots) && (lots > 0), facts_" facts, "_lots_" lots in stock"_$select($$$ISERR(sc):" "_$system.Status.GetErrorText(sc), 1:""), .failed)
	// Embedded Python
	set version = ""
	try { set version = ##class(FEFO.Py).Version() } catch ex { set version = ex.DisplayString() }
	do ..Check("Embedded Python", $extract(version, 1, 2) = "3.", version, .failed)
	// as-of refresh task
	do ..Check("as-of refresh task", ..FindTask() '= "", "", .failed)
	// REST API generated from the OpenAPI document, with the contract checks as its parent class
	set disp = ##class(%Dictionary.CompiledClass).%OpenId("FEFO.API.disp", 0)
	do ..Check("REST API dispatch class generated from the OpenAPI document", $isobject(disp) && (disp.Super [ "FEFO.API.DispatchBase"), $select($isobject(disp):"extends "_disp.Super, 1:"missing"), .failed)
	// expiry risk simulation (Embedded Python)
	set lotsAtRisk = "", detail = ""
	try { set lotsAtRisk = ##class(FEFO.Risk.Simulation).Run().summary.lotsAtRisk } catch ex { set detail = ex.DisplayString() }
	do ..Check("expiry risk simulation (Embedded Python)", lotsAtRisk > 0, $select(detail '= "":detail, 1:lotsAtRisk_" lots at risk"), .failed)
	// despatch advices of the own dataset
	set advices = -1
	try {
		set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) AS n FROM FEFO_Data.DespatchAdvice")
		if rs.%Next() set advices = rs.%Get("n")
	} catch {}
	do ..Check("despatch advices received", advices > 0, advices_" documents", .failed)
	// IRIS BI dashboard
	// informational: the dashboard is not needed by the API
	set item = "", detail = ""
	try { set item = ##class(%DeepSee.UserLibrary.Utils).%OpenFolderItem(..#DASHBOARD, .sc) } catch ex { set detail = ex.DisplayString() }
	write "INFO IRIS BI dashboard ", ..#DASHBOARD, ": ", $select($isobject(item):"present", 1:"not found "_detail), !
	if failed '= "" quit $$$ERROR($$$GeneralError, "Failed checks:"_failed)
	quit $$$OK
}

/// Compile the OpenAPI document (FEFO.API.spec) if the dispatch class IRIS generates from it is missing, then
/// the implementation class. IPM compiles the whole package first; this only repairs a compile order in
/// which the generated class could not be built.
ClassMethod GenerateAPI() As %Status
{
	set sc = $$$OK
	if '##class(%Dictionary.CompiledClass).%ExistsId("FEFO.API.disp") {
		set sc = $system.OBJ.Compile("FEFO.API.DispatchBase,FEFO.API.spec", "ck-d")
		if $$$ISOK(sc) set sc = $system.OBJ.Compile("FEFO.API.impl", "ck-d")
	}
	if $$$ISOK(sc) && '##class(%Dictionary.CompiledClass).%ExistsId("FEFO.API.disp") {
		set sc = $$$ERROR($$$GeneralError, "FEFO.API.disp was not generated from FEFO.API.spec")
	}
	quit sc
}

/// Load the IRIS BI pivots and dashboards shipped as DFI files (the folder holds Export XML files).
ClassMethod LoadDashboards(dir As %String, verbose As %Boolean = 1) As %Status
{
	set sc = $$$OK, dir = ##class(%File).NormalizeDirectory(dir)
	if '##class(%File).DirectoryExists(dir) quit $$$ERROR($$$GeneralError, "No DFI folder "_dir)
	set files = ##class(%ResultSet).%New("%File:FileSet")
	do files.Execute(dir, "*.xml", "Name", 0)
	set count = 0
	while files.Next() {
		set file = files.Get("Name")
		set sc1 = $system.OBJ.Load(file, "-d")
		if $$$ISERR(sc1) {
			set sc = $$$ADDSC(sc, sc1)
		} else {
			set count = count + 1
		}
	}
	if verbose write "  ", count, " DFI file(s) loaded from ", dir, !
	if $$$ISOK(sc) && 'count set sc = $$$ERROR($$$GeneralError, "No DFI files in "_dir)
	quit sc
}

/// True when the demo data belongs in this namespace: SC_Data has no products and no inventory yet, or this
/// module loaded the contest dataset before. An SCO instance with its own data keeps it, and the module works
/// on that data.
ClassMethod DemoData() As %Boolean
{
	if $get(^FEFO.Config("dataset")) '= "" quit 1
	quit (##class(FEFO.Data.Loader).Count("Product") <= 0) && (##class(FEFO.Data.Loader).Count("ProductInventory") <= 0)
}

/// True when IPM is installed and knows this module (the image build loads it with zpm "load").
ClassMethod IPMRegistered() As %Boolean
{
	if '..IPMInstalled() quit 0
	set known = 0
	try { set known = $classmethod("%IPM.Storage.Module", "NameExists", ..#APPNAME) } catch {}
	quit known
}

ClassMethod IPMInstalled() As %Boolean [ Private ]
{
	new $namespace
	set $namespace = "%SYS"
	quit ##class(%Dictionary.CompiledClass).%ExistsId("%IPM.Main")
}

/// Copy web/, python/, kpi/, data/own/ and data/contest/ (the manifest; the dataset itself is downloaded by
/// <class>FEFO.Data.Contest</class> into the same folder, which is therefore not emptied) from the source folder
/// to <method>Home</method>.
ClassMethod CopyFiles(root As %String) As %Status
{
	set home = ..Home()
	for dir = "web", "python", "kpi", "data/own", "data/contest" {
		set from = ##class(%File).NormalizeDirectory(root_dir)
		set to = ##class(%File).NormalizeDirectory(home_dir)
		if (from = to) || '##class(%File).DirectoryExists(from) continue
		if dir '= "data/contest" do ##class(%File).RemoveDirectoryTree(to)
		if '##class(%File).DirectoryExists(to) && '##class(%File).CreateDirectoryChain(to) return $$$ERROR($$$GeneralError, "Cannot create "_to)
		if '##class(%File).CopyDir(from, to, 1) return $$$ERROR($$$GeneralError, "Cannot copy "_from_" to "_to)
	}
	quit $$$OK
}

/// Create or update the web application. IRIS admits requests without valid credentials as
/// UnknownUser (with the application role for the namespace's code database, so the dispatch class
/// can run), and FEFO.API.Base answers them 401 with a Basic challenge. With password-only
/// authentication IRIS itself would answer such requests 404, and a browser would never ask for a login.
ClassMethod WebApplication() As %Status
{
	set ns = $namespace, resource = ..CodeDatabaseResource(ns)
	new $namespace
	set $namespace = "%SYS"
	set props("NameSpace") = ns
	set props("DispatchClass") = "FEFO.API.Dispatch"
	set props("Enabled") = 1
	set props("AutheEnabled") = 96
	set props("MatchRoles") = ":"_resource
	set props("Description") = "FEFO Picker: pages and REST API"
	if ##class(Security.Applications).Exists(..#WEBAPP) quit ##class(Security.Applications).Modify(..#WEBAPP, .props)
	quit ##class(Security.Applications).Create(..#WEBAPP, .props)
}

/// Resource of the database that holds the namespace's code, e.g. %DB_SC.
ClassMethod CodeDatabaseResource(ns As %String) As %String [ Private ]
{
	new $namespace
	set $namespace = "%SYS"
	set db = "", resource = ""
	if $$$ISOK(##class(Config.Namespaces).Get(ns, .nsprops)) set db = $get(nsprops("Routines"))
	if (db '= "") && $$$ISOK(##class(Config.Databases).Get(db, .dbprops)) {
		try { set resource = ##class(SYS.Database).%OpenId($get(dbprops("Directory"))).ResourceName } catch {}
	}
	quit $select(resource '= "":resource, 1:"%DB_"_$zconvert($select(db '= "":db, 1:ns), "U"))
}

ClassMethod WebApplicationExists() As %Boolean
{
	new $namespace
	set $namespace = "%SYS"
	quit ##class(Security.Applications).Exists(..#WEBAPP)
}

/// SCO ships the namespace's CSP application without Analytics, so the IRIS BI portal answers 403.
ClassMethod EnableAnalytics() As %Status
{
	set app = "/csp/"_$zconvert($namespace, "L")
	new $namespace
	set $namespace = "%SYS"
	if '##class(Security.Applications).Exists(app) quit $$$OK
	set sc = ##class(Security.Applications).Get(app, .props)
	if $$$ISERR(sc) quit sc
	if $get(props("DeepSeeEnabled")) quit $$$OK
	set change("DeepSeeEnabled") = 1
	quit ##class(Security.Applications).Modify(app, .change)
}

/// Build SCO's built-in cubes with SCO's own task (the one its daily schedule runs at midnight).
/// SCO's per-minute task synchronizes the same cubes and can hold a cube's lock for a minute or more
/// (ERROR #20005), even while the image is built, so a build refused by a lock is tried again every
/// 10 seconds for up to 5 minutes.
ClassMethod BuildSCOCubes(verbose As %Boolean = 1) As %Status
{
	if '##class(%Dictionary.CompiledClass).%ExistsId("SC.Core.Tasks.BuildCubes") quit $$$OK
	set sc = $$$OK
	for attempt = 1:1:30 {
		set task = $classmethod("SC.Core.Tasks.BuildCubes", "%New")
		set sc = task.OnTask()
		if $$$ISOK(sc) || '..Locked(sc) quit
		if verbose write "  a cube is locked by SCO's per-minute task; trying again in 10 s (attempt ", attempt, " of 30)", !
		hang 10
	}
	quit sc
}

/// Build one of this application's IRIS BI cubes, trying again every 10 seconds for up to 5 minutes
/// while another process (SCO's per-minute task) holds its lock (ERROR #20005). SCO's KPI values and the
/// dashboard are answered from IRIS BI's result cache when they can be, so the cube's part of it is cleared.
ClassMethod BuildCube(cube As %String, verbose As %Boolean = 0) As %Status
{
	set sc = $$$OK
	for attempt = 1:1:30 {
		set sc = ##class(%DeepSee.Utils).%BuildCube(cube, 0, 0)
		if $$$ISOK(sc) || '..Locked(sc) quit
		if verbose write "  cube ", cube, " is locked by another process; trying again in 10 s (attempt ", attempt, " of 30)", !
		hang 10
	}
	// the cache is kept under the cube's name in upper case
	if $$$ISOK(sc) set sc = ##class(%DeepSee.Query.Engine).%ClearCache($zconvert(cube, "U"))
	quit sc
}

ClassMethod Locked(sc As %Status) As %Boolean [ Private ]
{
	quit $system.Status.GetErrorText(sc) [ "#20005"
}

/// Work that must run outside the install's transaction: SCO's built-in cubes (after a fresh dataset
/// load), the as-of cubes, and the expiry risk table and its cube. Called by the image build after
/// zpm "load" returns, by <method>Activate</method> when it runs outside a transaction, and at container
/// start as a safety net. Running it again is harmless.
ClassMethod FinishInstall(verbose As %Boolean = 1) As %Status
{
	set pending = $get(^FEFO.Config("finish"))
	if pending = "" quit $$$OK
	set sc = $$$OK
	try {
		if pending [ "scoCubes" do ..Step("SCO built-in cubes", ..BuildSCOCubes(verbose), verbose)
		do ..Step("As-of cubes built for "_##class(FEFO.AsOf).Date(), ##class(FEFO.AsOf).Refresh(1), verbose)
		do ..Step("Expiry risk table and cube (simulation as of "_##class(FEFO.AsOf).Date()_")", ##class(FEFO.Data.LotRisk).Refresh(), verbose)
		kill ^FEFO.Config("finish")
	} catch ex {
		set sc = ex.AsStatus()
	}
	quit sc
}

/// Schedule <class>FEFO.Task.AsOfRefresh</class> daily at 00:05 (once).
ClassMethod ScheduleTask() As %Status
{
	if ..FindTask() '= "" quit $$$OK
	set task = ##class(%SYS.Task).%New()
	set task.Name = ##class(FEFO.Task.AsOfRefresh).#TaskName
	set task.Description = "Rebuilds the as-of cubes when the date or the stock has changed and syncs the SCO issues for lots at expiry risk and lots on the way to refuse"
	set task.NameSpace = $namespace
	set task.TaskClass = "FEFO.Task.AsOfRefresh"
	set task.TimePeriod = 0
	set task.TimePeriodEvery = 1
	set task.DailyFrequency = 0
	set task.DailyStartTime = 300
	quit task.%Save()
}

/// ID of the as-of refresh task, or "".
ClassMethod FindTask() As %String
{
	set id = ""
	try { set id = ##class(%SYS.Task).FindId(##class(FEFO.Task.AsOfRefresh).#TaskName) } catch {}
	quit id
}

ClassMethod Step(title As %String, sc As %Status, verbose As %Boolean = 1) [ Private ]
{
	if verbose write title, ": ", $select($$$ISOK(sc):"OK", 1:"FAILED "_$system.Status.GetErrorText(sc)), !
	$$$ThrowOnError(sc)
}

/// Report a step that does not stop the installation when it fails.
ClassMethod Note(title As %String, sc As %Status) [ Private ]
{
	write title, ": ", $select($$$ISOK(sc):"OK", 1:"FAILED (installation continues) "_$system.Status.GetErrorText(sc)), !
}

ClassMethod Check(name As %String, ok As %Boolean, detail As %String, ByRef failed As %String) [ Private ]
{
	write "CHECK ", name, ": ", $select(ok:"PASS", 1:"FAIL"), $select(detail '= "":" ("_detail_")", 1:""), !
	if 'ok set failed = failed_" "_name_";"
}

ClassMethod WriteFile(path As %String, text As %String) [ Private ]
{
	set file = ##class(%Stream.FileCharacter).%New()
	do file.LinkToFile(path)
	do file.WriteLine(text)
	do file.%Save()
}

}
