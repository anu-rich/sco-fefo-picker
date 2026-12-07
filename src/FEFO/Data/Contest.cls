Include %occInclude

/// The contest dataset, downloaded at install time. Neither this repository nor its IPM package ships the
/// CSV files: data/contest/manifest.json names the contest setup repository, a pinned commit, the download
/// address and the size and SHA-256 sum of each of the 17 files. <method>Fetch</method> downloads every file
/// that is missing or differs into &lt;mgr&gt;/fefo/data/contest/, keeps it only when size and SHA-256 match,
/// and stops the install with a message naming the file, the address and the reason when one cannot be had.
/// Files already present with the right sum are kept, so running the install again downloads nothing.
Class FEFO.Data.Contest
{

/// Where the installed dataset lives: &lt;mgr&gt;/fefo/data/contest/.
ClassMethod Folder() As %String
{
	quit ##class(%File).NormalizeDirectory(##class(FEFO.Setup).Home()_"data/contest/")
}

/// The manifest: from the module's source folder <var>root</var> when given, else the installed copy.
ClassMethod Manifest(root As %String = "") As %DynamicObject
{
	set path = ""
	if root '= "" set path = ##class(%File).NormalizeDirectory(root)_"data/contest/manifest.json"
	if (path = "") || '##class(%File).Exists(path) set path = ..Folder()_"manifest.json"
	if '##class(%File).Exists(path) $$$ThrowStatus($$$ERROR($$$GeneralError, "The dataset manifest data/contest/manifest.json is missing"))
	set stream = ##class(%Stream.FileCharacter).%New()
	$$$ThrowOnError(stream.LinkToFile(path))
	quit {}.%FromJSON(stream)
}

/// Download and check the dataset. <var>report</var> returns the source (repository, commit) and, per file,
/// its name, bytes, SHA-256 and whether it was downloaded now; it is also kept for GET /api/v1/dataset.
ClassMethod Fetch(root As %String = "", verbose As %Boolean = 1, Output report As %DynamicObject) As %Status
{
	set sc = $$$OK, report = ""
	try {
		set manifest = ..Manifest(root), dir = ..Folder()
		if '##class(%File).DirectoryExists(dir) && '##class(%File).CreateDirectoryChain(dir) {
			$$$ThrowStatus($$$ERROR($$$GeneralError, "Cannot create "_dir))
		}
		set report = {"repository":(manifest.repository), "commit":(manifest.commit), "baseUrl":(manifest.baseUrl), "checkedAt":($zdatetime($horolog, 3)), "files":[]}
		set downloaded = 0, iter = manifest.files.%GetIterator()
		while iter.%GetNext(.k, .file) {
			set path = dir_file.name, now = 0
			if ##class(FEFO.Util.Http).FileSHA256(path) '= file.sha256 {
				$$$ThrowOnError(..Download(manifest.baseUrl_file.name, path, file.bytes, file.sha256))
				set now = 1, downloaded = downloaded + 1
			}
			set entry = {"name":(file.name), "bytes":(file.bytes), "sha256":(file.sha256)}
			do entry.%Set("downloadedNow", now, "boolean")
			do report.files.%Push(entry)
		}
		set ^FEFO.Config("datasetSource") = report.%ToJSON()
		if verbose {
			write "  ", report.files.%Size(), " files of ", manifest.repository, " at ", $extract(manifest.commit, 1, 7), ": ",
				downloaded, " downloaded, ", report.files.%Size() - downloaded, " already present; every SHA-256 matches", !
		}
	} catch ex {
		set sc = ex.AsStatus()
	}
	quit sc
}

/// Download one file and keep it only when its size and SHA-256 match. A failed connection or a server error
/// is tried three times; a missing file or a wrong checksum is final at once.
ClassMethod Download(url As %String, path As %String, bytes As %Integer, sha256 As %String) As %Status
{
	set problem = "", code = 0
	for attempt = 1:1:3 {
		set problem = ""
		try {
			set code = ##class(FEFO.Util.Http).Get(url, .body, .error, 60)
			if code '= 200 {
				set problem = $select(code = 0:error, 1:"HTTP "_code)
			} else {
				set size = $select($isobject(body):body.Size, 1:$length(body))
				set hash = ##class(FEFO.Util.Http).SHA256(body)
				if size '= bytes {
					set problem = "received "_size_" bytes, the manifest says "_bytes
				} elseif hash '= sha256 {
					set problem = "SHA-256 "_hash_" differs from the pinned "_sha256
				} else {
					set file = ##class(%Stream.FileBinary).%New()
					$$$ThrowOnError(file.LinkToFile(path_".part"))
					if $isobject(body) {
						do body.Rewind()
						$$$ThrowOnError(file.CopyFrom(body))
					} else {
						$$$ThrowOnError(file.Write(body))
					}
					$$$ThrowOnError(file.%Save())
					kill file
					do ##class(%File).Delete(path)
					if '##class(%File).Rename(path_".part", path) set problem = "cannot write "_path
				}
			}
		} catch ex {
			set problem = ex.DisplayString()
		}
		if problem = "" return $$$OK
		// only a failed connection or a server error is worth another try
		if (code '= 0) && (code < 500) quit
		if attempt < 3 hang attempt * 3
	}
	quit $$$ERROR($$$GeneralError, "Contest dataset download failed: "_url_" ("_problem_"). The install needs HTTPS access to raw.githubusercontent.com; check the network or proxy and run it again.")
}

/// The dataset's source as last checked by <method>Fetch</method>, or "" when it never ran.
ClassMethod Source() As %DynamicObject
{
	set report = ""
	try { set report = {}.%FromJSON($get(^FEFO.Config("datasetSource"))) } catch {}
	quit report
}

}
