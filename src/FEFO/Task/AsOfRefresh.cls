Include %occInclude

/// Daily Task Manager task (00:05): rebuilds the as-of dependent cubes when the effective as-of date has
/// changed, which only happens when the setting is "today", then brings the SCO issues for lots at
/// expiry risk in line with the data of the day. Scheduled by <class>FEFO.Setup</class>.
Class FEFO.Task.AsOfRefresh Extends %SYS.Task.Definition
{

Parameter TaskName = "FEFO as-of refresh";

Method OnTask() As %Status
{
	set sc = ##class(FEFO.AsOf).Refresh(0)
	quit $$$ADDSC(sc, ##class(FEFO.Risk.Issues).Sync(0))
}

}
