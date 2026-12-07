/// The application is installed as an IPM module. The image build installs IPM and loads the module with
/// zpm "load"; if that fails it compiles the sources directly so the application still works, but then
/// IPM does not know the module and this test fails, as it should.
Class FEFO.Test.IPMTest Extends %UnitTest.TestCase
{

Method TestModuleRegistered()
{
	set installed = ..IPMInstalled()
	do $$$AssertTrue(installed, "IPM is installed (without it the module cannot be registered)")
	quit:'installed
	do $$$AssertTrue($classmethod("%IPM.Storage.Module", "NameExists", "sco-fefo-picker"), "module sco-fefo-picker is registered with IPM (zpm ""load"" succeeded during the image build)")
}

ClassMethod IPMInstalled() As %Boolean
{
	new $namespace
	set $namespace = "%SYS"
	quit ##class(%Dictionary.CompiledClass).%ExistsId("%IPM.Main")
}

}
