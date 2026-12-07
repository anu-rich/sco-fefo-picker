/// Short texts for people: dates like "Jan 11", units like "1,240" and pick instructions such as
/// "Take 300 from lot 111f92ef (expires Jan 11, 31 days left)".
Class FEFO.Core.Text
{

/// "Jan 11" for a YYYY-MM-DD date or timestamp; "" for "".
ClassMethod ShortDate(date As %String) As %String
{
	if date = "" quit ""
	set h = $zdateh($extract(date, 1, 10), 3, , , , , , , -1)
	if h = -1 quit date
	quit $piece($zdate(h, 5), ",", 1)
}

/// Whole numbers with thousands separators: 1240 -> 1,240.
ClassMethod Units(number As %Numeric) As %String
{
	quit $fnumber(number, ",")
}

/// "31 days left", "1 day left", "expired 2 days ago", "expires today".
ClassMethod DaysLeft(days As %String) As %String
{
	if days = "" quit "no expiration date"
	if days = 0 quit "expires today"
	if days < 0 quit "expired "_(-days)_" day"_$select(days = -1:"", 1:"s")_" ago"
	quit days_" day"_$select(days = 1:"", 1:"s")_" left"
}

/// Pick instruction for a lot. Without a quantity: "Take from lot ...".
ClassMethod Instruction(quantity As %String, lot As %String, expirationDate As %String, daysLeft As %String) As %String
{
	set text = "Take "_$select(quantity '= "":..Units(quantity)_" ", 1:"")_"from lot "_lot
	if expirationDate = "" quit text_" (no expiration date)"
	quit text_" (expires "_..ShortDate(expirationDate)_", "_..DaysLeft(daysLeft)_")"
}

}
