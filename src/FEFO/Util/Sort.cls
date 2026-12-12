/// Sorting with local arrays: IRIS keeps subscripts in order, numbers before text, so an array whose subscripts are
/// the sort keys is already sorted. <method>Values</method> reads it out.
Class FEFO.Util.Sort
{

/// The values of <var>array</var> in the order of its subscripts, however many there are.
ClassMethod Values(ByRef array, list As %DynamicArray = "") As %DynamicArray
{
	if '$isobject(list) set list = []
	if $data(array) # 2 do list.%Push(array)
	set key = ""
	for {
		set key = $order(array(key))
		quit:key=""
		kill branch
		merge branch = array(key)
		do ..Values(.branch, list)
	}
	quit list
}

}
