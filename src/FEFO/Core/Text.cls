/// Short texts for people: dates like "Jan 11", units like "1,240", amounts like "USD 20,706" and pick
/// instructions such as "Take 300 from lot 111f92ef (expires Jan 11, 31 days left)".
Class FEFO.Core.Text
{

/// A date further away than this many days is written with its year.
Parameter YEARFROMDAYS = 300;

/// "Jan 11" for a YYYY-MM-DD date or timestamp; "" for "". With <var>days</var>, the days from the as-of date
/// to it (negative when it is past), a date more than 300 days away gets its year: "Jan 14, 2028".
ClassMethod ShortDate(date As %String, days As %String = "") As %String
{
	if date = "" quit ""
	set h = $zdateh($extract(date, 1, 10), 3, , , , , , , -1)
	if h = -1 quit date
	set text = $zdate(h, 5)
	quit $select($zabs(days) > ..#YEARFROMDAYS:text, 1:$piece(text, ",", 1))
}

/// Whole numbers with thousands separators: 1240 -> 1,240.
ClassMethod Units(number As %Numeric) As %String
{
	quit $fnumber(number, ",")
}

/// An amount in whole currency units: "USD 20,706".
ClassMethod Money(amount As %Numeric, currency As %String) As %String
{
	quit currency_" "_$fnumber(amount, ",", 0)
}

/// "1 lot", "17 lots".
ClassMethod Count(number As %Integer, word As %String) As %String
{
	quit ..Units(number)_" "_word_$select(number = 1:"", 1:"s")
}

/// "31 days left", "1 day left", "expired 2 days ago", "expires today".
ClassMethod DaysLeft(days As %String) As %String
{
	if days = "" quit "no expiration date"
	if days = 0 quit "expires today"
	if days < 0 quit "expired "_..Count(-days, "day")_" ago"
	quit ..Count(days, "day")_" left"
}

/// Pick instruction for a lot. Without a quantity: "Take from lot ...".
ClassMethod Instruction(quantity As %String, lot As %String, expirationDate As %String, daysLeft As %String) As %String
{
	set text = "Take "_$select(quantity '= "":..Units(quantity)_" ", 1:"")_"from lot "_lot
	if expirationDate = "" quit text_" (no expiration date)"
	quit text_" (expires "_..ShortDate(expirationDate, daysLeft)_", "_..DaysLeft(daysLeft)_")"
}

}
