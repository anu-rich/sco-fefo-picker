Include %occInclude

/// Image build step (see Dockerfile and docker/install.script). Runs once, while the image is built:
/// <ol>
/// <li>un-expires the predefined accounts' passwords: SCO Community Edition ships them expired, so
/// REST calls answer 401 until they are changed;</li>
/// <li>installs IPM (the image has none) from the community registry, pinned to one version, in
/// %SYS, and enables it in the application namespace. Observed in CI on this image: installed straight
/// into SC, as the IPM installer does by default, every module.xml import ended in ERROR #5770 after
/// SQLCODE -30 errors (an IPM table not found) from IPM's embedded SQL; installed in %SYS and enabled in
/// SC, the same version loads the module;</li>
/// <li>loads this module with <code>zpm "load"</code>, which compiles it and runs its Activate step (the
/// Activate step downloads the contest dataset from its pinned commit and checks every file's SHA-256).
/// If IPM cannot be installed (no network to the registry) or <code>zpm "load"</code> fails, it compiles
/// the sources and runs the same Activate step directly, so the application still works, and prints a
/// warning, at that point and again at the end of the build, that the module is NOT registered with IPM
/// (the unit test FEFO.Test.IPMTest then fails). When the contest dataset cannot be downloaded, the build
/// stops at once with the reason: the application cannot work without it;</li>
/// <li>builds the cubes (FEFO.Setup.FinishInstall) once zpm "load" has committed the install: zpm runs
/// the install step inside a transaction, and SCO's per-minute task can keep a cube locked over the
/// uncommitted rows;</li>
/// <li>verifies the result and writes the marker file the Dockerfile checks.</li>
/// </ol>
/// It lives outside the application package so that loading the module never recompiles the code
/// that is running.
Class FEFODocker.Installer
{

Parameter IPMVERSION = "0.10.10";

ClassMethod Run(root As %String) As %Status
{
	set root = ##class(%File).NormalizeDirectory(root), sc = $$$OK
	try {
		write !, "== Un-expire the predefined accounts' passwords", !
		$$$ThrowOnError(..UnexpirePasswords())

		write !, "== IPM ", ..#IPMVERSION, !
		set ipm = ..EnsureIPM(), reason = $select(ipm:"", 1:"IPM "_..#IPMVERSION_" could not be installed")
		if ipm {
			write !, "== zpm ""load ", root, """", !
			set loaded = $classmethod("%IPM.Main", "Shell", "load "_root_" -v")
			if $$$ISERR(loaded) {
				write !, "zpm load failed: ", $system.Status.GetErrorText(loaded), !
				// without the dataset the application cannot work: stop here, with the reason
				if $system.Status.GetErrorText(loaded) [ "Contest dataset download failed" $$$ThrowStatus(loaded)
				set ipm = 0, reason = "zpm ""load"" failed: "_$system.Status.GetErrorText(loaded)
			}
		}
		if 'ipm {
			do ..WarnNotRegistered(reason)
			write !, "== Without IPM: compiling the sources directly and running the module's Activate step", !
			$$$ThrowOnError($system.OBJ.ImportDir(root_"src", "*.cls", "ck", .errors, 1))
			$$$ThrowOnError($classmethod("FEFO.Setup", "Activate", root))
		}

		write !, "== Finish the install outside its transaction (cubes)", !
		$$$ThrowOnError($classmethod("FEFO.Setup", "FinishInstall", 1))
		write !, "== Verify", !
		$$$ThrowOnError($classmethod("FEFO.Setup", "Verify"))
		set file = ##class(%Stream.FileCharacter).%New()
		do file.LinkToFile(root_".install-ok")
		set registered = ..Registered()
		do file.WriteLine("installed "_$zdatetime($horolog, 3)_" with "_$select(ipm:"IPM "_..#IPMVERSION, 1:"the direct fallback")_$select(registered:"", 1:"; the module is NOT registered with IPM"))
		$$$ThrowOnError(file.%Save())
		write !, "== Image build step finished", !
		// said again at the very end, where a reader of the build log looks
		if 'registered do ..WarnNotRegistered($select(reason '= "":reason, 1:"the module is not in IPM's registry after the load"))
	} catch ex {
		set sc = ex.AsStatus()
		write !, "== Image build step FAILED: ", $system.Status.GetErrorText(sc), !
	}
	quit sc
}

/// A warning nobody can miss in the build log: the application works, but IPM does not know the module.
ClassMethod WarnNotRegistered(reason As %String)
{
	set line = "WARNING: ", bar = ""
	for i = 1:1:100 { set bar = bar_"#" }
	write !, bar, !
	write line, "the module sco-fefo-picker is NOT registered with IPM.", !
	write line, "Reason: ", reason, !
	write line, "The sources are compiled directly so that the application still works, but zpm ""list""", !
	write line, "does not show the module and the unit test FEFO.Test.IPMTest fails.", !
	write bar, !
}

/// True when IPM is installed and knows the module.
ClassMethod Registered() As %Boolean
{
	if '..IPMInstalled() quit 0
	set known = 0
	try { set known = $classmethod("%IPM.Storage.Module", "NameExists", "sco-fefo-picker") } catch {}
	quit known
}

ClassMethod UnexpirePasswords() As %Status
{
	new $namespace
	set $namespace = "%SYS"
	set sc = ##class(Security.Users).UnExpireUserPasswords("*", .count)
	if $$$ISOK(sc) write "accounts updated: ", +$get(count), !
	quit sc
}

/// Install IPM in %SYS unless it is there, then enable it in this namespace.
/// Returns 1 when IPM is usable afterwards.
ClassMethod EnsureIPM() As %Boolean
{
	if ..IPMInstalled() {
		write "IPM already installed", !
	} else {
		do ..InstallIPM()
	}
	if '..IPMInstalled() {
		write "IPM usable: no", !
		quit 0
	}
	set sc = $classmethod("%IPM.Main", "Shell", "enable -community")
	write "IPM enabled in ", $namespace, ": ", $select($$$ISOK(sc):"yes", 1:"no, "_$system.Status.GetErrorText(sc)), !
	quit $$$ISOK(sc)
}

ClassMethod IPMInstalled() As %Boolean
{
	new $namespace
	set $namespace = "%SYS"
	quit ##class(%Dictionary.CompiledClass).%ExistsId("%IPM.Main")
}

/// Download the pinned IPM installer and run it in %SYS.
ClassMethod InstallIPM()
{
	set ssl = ..SSLConfiguration()
	new $namespace
	set $namespace = "%SYS"
	try {
		set request = ##class(%Net.HttpRequest).%New()
		set request.Server = "pm.community.intersystems.com"
		set request.Https = 1
		set request.SSLConfiguration = ssl
		set request.Timeout = 120
		set sc = request.Get("/packages/zpm/"_..#IPMVERSION_"/installer")
		if $$$ISERR(sc) || (request.HttpResponse.StatusCode '= 200) {
			write "IPM installer download failed: ", $select($$$ISERR(sc):$system.Status.GetErrorText(sc), 1:"HTTP "_request.HttpResponse.StatusCode), !
			quit
		}
		set sc = $system.OBJ.LoadStream(request.HttpResponse.Data, "c")
		write "IPM installer: ", $select($$$ISOK(sc):"OK", 1:$system.Status.GetErrorText(sc)), !
	} catch ex {
		write "IPM install failed: ", ex.DisplayString(), !
	}
}

/// A client TLS configuration in %SYS for the registry download.
ClassMethod SSLConfiguration() As %String
{
	new $namespace
	set $namespace = "%SYS"
	if ##class(Security.SSLConfigs).Exists("ISC.FeatureTracker.SSL.Config") quit "ISC.FeatureTracker.SSL.Config"
	if '##class(Security.SSLConfigs).Exists("FEFOClient") do ##class(Security.SSLConfigs).Create("FEFOClient")
	quit "FEFOClient"
}

}
