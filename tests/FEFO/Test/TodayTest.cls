/// The four answers of the home page. tests/py/test_today.py recomputes their figures from the raw files on four
/// dates; here the words for the day of the contest's data and for days without anything to do.
Class FEFO.Test.TodayTest Extends %UnitTest.TestCase
{

Method TestTheAnswersOnDec11()
{
	set today = ##class(FEFO.Core.Today).Answers("2026-12-11")
	do $$$AssertEquals(today.asOf_"|"_today.minShelfLifeDays_"|"_today.answers.%Size(), "2026-12-11|21|4")
	for i = 0:1:3 {
		set answer = today.answers.%Get(i)
		do $$$AssertEquals(answer.title, $listget($listbuild("Refuse 17 lots at the dock", "Pull 8 expired lots", "Ship or promote 2 lots by tomorrow", "Order Dark Chocolate Santas"), i + 1), answer.detail)
	}
}

/// The delivery notes that the install loads are examples of this entry, and the answer says so, with lots to refuse or
/// without any. A supplier's own notes, received over the API, are not. (Nothing is asserted inside the transaction: the
/// record of an assertion would be rolled back with it.)
Method TestWhoseTheDeliveryNotesAre()
{
	set said = "The delivery notes are this entry's own examples."
	do $$$AssertTrue(##class(FEFO.Core.Today).Refuse("2026-12-11", 21).detail [ said, "the notes of the install")
	do $$$AssertTrue(##class(FEFO.Core.Today).Refuse("2026-12-01", 0).detail [ said, "also when no lot is to be refused")
	tstart
	set rs = ##class(%SQL.Statement).%ExecDirect(, "UPDATE FEFO_Data.DespatchAdvice SET Source = 'api'")
	set changed = rs.%SQLCODE_"|"_rs.%ROWCOUNT, detail = ##class(FEFO.Core.Today).Refuse("2026-12-11", 21).detail
	trollback 1
	do $$$AssertEquals(changed, "0|110", "every note as if it had come over the API")
	do $$$AssertEquals(detail, "3,004 units, USD 20,706 at purchase price, would arrive too old to ship. 8 of the lots are on trucks expected today or already past their ETA.")
	do $$$AssertTrue(##class(FEFO.Core.Today).Refuse("2026-12-11", 21).detail [ said, "put back")
}

/// Nothing to refuse, pull, promote or order: each answer says so.
Method TestNothingToDo()
{
	set risk = {"asOf":"2026-12-11", "horizon":{"to":"2027-03-12"}, "summary":{"byReason":{"expired":{"lots":0, "units":0}}}, "lots":[], "products":[]}
	do $$$AssertEquals(##class(FEFO.Core.Today).Refuse("2026-12-11", 0).title, "Refuse 1 lot at the dock", "under a 0-day rule, only the lot that has expired by its arrival")
	do $$$AssertEquals(##class(FEFO.Core.Today).Refuse("2026-12-01", 0).title, "No lot to refuse at the dock", "ten days earlier, not even that one")
	do $$$AssertEquals(##class(FEFO.Core.Today).Pull(risk).title, "No expired lot to pull")
	do $$$AssertEquals(##class(FEFO.Core.Today).LastDays(risk).title, "No lot on its last day")
	do $$$AssertEquals(##class(FEFO.Core.Today).Order(risk).title, "No part to order")
}

/// What is missing within 14 days comes first; without any, only the end of the plan is named.
Method TestTheFirstShortage()
{
	set risk = {"asOf":"2026-12-11", "horizon":{"to":"2027-03-12", "next14DaysTo":"2026-12-24"}, "products":[
		{"productId":"NONE-1", "name":"Alpha (8 oz)", "shortage":50, "shortageNext14Days":5, "firstShortageDate":"2026-12-20"},
		{"productId":"NONE-2", "name":"Beta", "shortage":1200, "shortageNext14Days":0, "firstShortageDate":"2027-01-05"}
	]}
	set answer = ##class(FEFO.Core.Today).Order(risk)
	do $$$AssertEquals(answer.title_"|"_answer.units_"|"_answer.next14Days.units, "Order Alpha|50|5")
	do $$$AssertEquals(answer.detail, "The demand plan runs short on Dec 20, even with the trucks on the way: 5 units missing by Dec 24. Open orders should bring none by then. By Mar 12: 50 missing, none on order.")
	do risk.products.%Remove(0)
	set answer = ##class(FEFO.Core.Today).Order(risk)
	do $$$AssertEquals(answer.title_"|"_answer.detail, "Order Beta|The demand plan runs short on Jan 5, even with the trucks on the way. By Mar 12: 1,200 missing, none on order.")
}

/// More than three lots on their last days: the last day first, then the most units, and the rest as a number.
Method TestManyLotsOnTheirLastDays()
{
	set risk = {"asOf":"2026-12-11", "lots":[
		{"lotId":"a", "name":"Alpha (8 oz)", "reason":"notUsedInTime", "atRisk":5, "lastPickDate":"2026-12-12"},
		{"lotId":"b", "name":"Beta", "reason":"notUsedInTime", "atRisk":1, "lastPickDate":"2026-12-11"},
		{"lotId":"c", "name":"Gamma", "reason":"notUsedInTime", "atRisk":7, "lastPickDate":"2026-12-12"},
		{"lotId":"d", "name":"Delta", "reason":"notUsedInTime", "atRisk":9, "lastPickDate":"2026-12-13"},
		{"lotId":"e", "name":"Epsilon", "reason":"notUsedInTime", "atRisk":2, "lastPickDate":"2026-12-12"}
	]}
	set answer = ##class(FEFO.Core.Today).LastDays(risk)
	do $$$AssertEquals(answer.title_"|"_answer.units, "Ship or promote 4 lots by tomorrow|15", "the lot with two days to go is not among them")
	do $$$AssertEquals(answer.detail, "Beta: 1 unit, last day today. Gamma: 7 units, last day tomorrow. Alpha: 5 units, last day tomorrow. 1 more. After that no store takes them.")
}

}
