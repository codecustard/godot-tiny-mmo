class_name ContinuumLicense
## Licenses on Continuum records (docs/content.md "license"). Conformance section: license.
##   ContinuumLicense.reuse_of(record.get("license"))  # "free" | "credit" | "share-alike" | "ask"

const FREE := ["CC0-1.0", "Unlicense", "0BSD"]
const CREDIT := ["CC-BY-4.0", "CC-BY-3.0", "CC-BY-2.5", "CC-BY-2.0", "MIT", "Apache-2.0", "BSD-2-Clause", "BSD-3-Clause", "ISC", "Zlib"]
const SHARE_ALIKE := ["CC-BY-SA-4.0", "CC-BY-SA-3.0", "CC-BY-SA-2.5", "CC-BY-SA-2.0"]

static var _re: RegEx


## True if `v` is a well-formed SPDX id or LicenseRef-<name>.
static func is_license(v) -> bool:
	if typeof(v) != TYPE_STRING:
		return false
	if _re == null:
		_re = RegEx.create_from_string("^(LicenseRef-[A-Za-z0-9.-]{1,64}|(?!LicenseRef-)[A-Za-z0-9][A-Za-z0-9.+-]{0,63})$")
	return _re.search(v) != null


## What another game may do with a record under this license. No license, or one this
## list doesn't know, means "ask": don't reuse without the author's OK.
static func reuse_of(v) -> String:
	if not is_license(v):
		return "ask"
	if v in FREE:
		return "free"
	if v in CREDIT:
		return "credit"
	if v in SHARE_ALIKE:
		return "share-alike"
	return "ask"
