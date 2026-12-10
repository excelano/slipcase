# Conformance corpus

Test containers for the version of Slipcase that `SPEC.md` defines, described by
`manifest.toml` and built by `generate.py`. The manifest's `spec_version` names
that version.

```
python3 generate.py          # writes cases/, then self-checks
python3 generate.py --list   # case ids and expected verdicts
```

Requires Python 3.11 or later. Nothing else is needed: the ZIP writer is in
`generate.py`, because the standard library cannot produce duplicate member
names, a local file header that disagrees with the central directory, a CP437
name with general purpose bit 11 clear, or an entry that is not a regular file.

After writing, the generator holds every `accept` and `out-of-scope` case to
§2.2 and §2.1 and fails if one does not conform. A case declared conformant that
is not conformant is the corpus lying about the specification, which is worse
than having no corpus.

`cases/` is generated and is not committed. Every container is deterministic
(fixed timestamps, no randomness), so regenerating an unchanged case reproduces
it byte for byte.

## This corpus is not normative

Where a case and `SPEC.md` disagree, the specification wins and the case is a
bug. The corpus exists to make implementations agree about what §2 already
says, not to say anything of its own.

## Verdicts

| Verdict | Meaning |
|---|---|
| `accept` | Conformant. An implementation MUST NOT reject it. |
| `reject` | Non-conformant. An implementation MUST reject it. |
| `undetermined` | §2.2: the flyleaf cannot be read, so conformance cannot be established. Report neither verdict. |
| `out-of-scope` | §2.4: declares a `slipcase_version` other than the one under test. Not a failure. |

## Extraction

A case with an `extract` key also records what §3 requires of an explicit request for every member: the content file, the flyleaf and each additional member, in one request into an empty directory. `extract = "write"` means the request succeeds and leaves exactly the files `extract_files` lists, named relative to that directory with `/` between segments. `extract = "refuse"` means the request fails and writes nothing at all, in that directory or beside it. Every such case is `accept`: §3's extraction rules concern members a conformant container may hold. They hold an implementation only where it offers extraction of other members. Extraction with no explicit request writes the content file alone, for every conformant case, and that is the baseline every implementation is held to.

`check-extraction.sh` builds slpc-rust's `slipcase` command and runs `slipcase unpack --flyleaf --all-members` over each case with an `extract` key, failing on any difference. `SLPC_RUST` names the checkout. slpc-dart reads and does not write, so it has nothing here to be held to.

## Comparing the implementations

`compare-implementations.sh` regenerates the cases, asks slpc-rust (`corpus --verdicts`) and slpc-dart (`tool/verdicts.dart`) for each case's verdict, and exits 1 when the two disagree with each other or with the manifest. `--reasons` adds each side's reason for every case it does not accept, for reading side by side; the two word their reasons differently, so only the verdicts are compared. `SLPC_RUST` and `SLPC_DART` name the two checkouts and default to siblings of this repository. It needs cargo, dart and Python 3.11.

`differential-fuzz.sh` goes past the corpus. slpc-rust's fuzz harness mutates the cases (`fuzz --write`), both implementations judge every mutant, and each disagreement is kept with both reasons in `<out>/disagreements.tsv`, by default `differential-findings/`. It exits 1 when there is one. `--cases`, `--seed` and `--batch` set the run, and the same seed reproduces it.

## Passing a container down the family

`hand-off.sh` checks that what one tool writes, the next reads. Five containers, with flyleaves holding nested tables, arrays of tables, every TOML datetime form, comments, non-ASCII keys and values, and content file names with spaces and non-ASCII characters, each go through `slipcase pack` and `slipcase repack`, an edit to the content file through slipcase-open, capture into a generated records root (slipcase-fileroom's `capture` example) and `fileroom check`, a slipql query on the flyleaf's own values, and slpc-dart's verdict. After every step the container must stay conformant and every line of the flyleaf before it must still be there, in order. slipcase-open runs against a home of its own, with a launcher that edits the file it is handed and no session bus.

The same script runs slipql over `cases/`. slipql reads any flyleaf that parses, so a non-conformant container with a readable flyleaf comes back as a row; what is checked is that each `.slpc` case is returned or skipped and not both, that no accepted case is skipped, and that no undetermined case is returned. The checkouts default to siblings of this repository, and `SLPC_RUST`, `SLPC_DART`, `SLIPCASE_OPEN`, `SLIPQL`, `FILEROOM` and `SLIPCASE_FILEROOM` name others. It needs cargo, dart, jq and Python 3.11, and runs on Linux.

## Translation catalogues

`check-catalogues.py` checks the German catalogue and the pseudolocale of slipcase-desktop, slipcase-open, slipcase-query and slipcase-fileroom, or of the checkouts it is given. It copies each application's `src/` and `po/` to a scratch directory and runs the application's own `po/update-po.sh` and `po/pseudo.sh` there, so a checkout is never touched, and then fails on a catalogue `msgfmt --check` refuses, an entry that is untranslated, fuzzy, or kept for a string the source no longer has, and a translation whose placeholders differ from its English. It needs gettext and Python 3.11.

## What users install

`check-installed.sh` checks the released command-line tools as users get them, on Linux. For slipcase, slipql and fileroom, it reads a fresh index of the machine's apt sources into a scratch folder, so a stale system index does not hide a new release, takes the version they offer, unpacks that `.deb` without installing it, installs the same version from crates.io with `cargo install --locked` into a scratch root, and builds the same tag from the sibling checkout. Each of the three is then asked for its version, `slipcase validate` runs over `cases/`, slipql over `cases/` and a generated records root, and `fileroom check` over that root, and the answers must be identical. For the desktop applications it unpacks each package, checks that every library its binary links resolves, and starts it: slipcase-open answers `--version` and `policy`, and Slipcase Desktop, Query and Fileroom must each open a window on a private Xvfb display, on a conformant container, an empty folder and the records root, and still be running once the number of libraries they have loaded stops growing. They run with their own home and XDG folders in the scratch folder, so nothing they write reaches the user's settings. It needs apt sources that carry the Excelano repository, cargo, network access, Python 3.11 and Xvfb, and installs nothing system-wide.

`--windows` adds the Windows channels on winwork, over ssh. slipcase and slipql come from winget and run `observe.sh`, the same checks the Linux builds run, under Git Bash, and their answers must match the source build's. Slipcase Open, Desktop, Query and Fileroom come from the Microsoft Store through winget's `msstore` source, and the version installed must be the one released. Desktop, Query and Fileroom must open a window in the console session, launched and observed through scheduled tasks by the scripts in `windows/`, and Slipcase Open must answer `--version` and `policy` through its command alias there. The console session has to be signed in and unlocked. A package that was not installed beforehand is removed afterwards. A Store app already at the released version is not reinstalled, and only processes the check started are stopped. Desktop is installed with `--force`, because winget takes the Store listing, named Slipcase, for the slipcase command-line package and declines to install it beside that.

`--mac` adds Slipcase Open's macOS zip on macmini: downloaded from the release, its signature must verify, Gatekeeper must accept it as notarized, its ticket must be stapled, both executables must be universal, and the binary must answer `--version` and `policy`. The Mac App Store builds are not covered.

## The whole family

`check-family.sh` runs every repository's suite and every script above, and prints one line for each with its time; a failing step shows the end of its output. It covers slpc-rust, slipql, fileroom, flyleaf, slipcase-desktop, slipcase-open, slipcase-query, slipcase-fileroom, slpc-dart, both Flutter projects of slipcase-viewer, and the slipcase-profiles tools, then `compare-implementations.sh`, `hand-off.sh`, `check-extraction.sh`, `check-catalogues.py` and the Dublin checker. slipcase-open's test of the `Notify` signature runs on a private session bus against `notification-service.py`, a stand-in that refuses a call whose argument types do not match the Desktop Notifications Specification. `--fuzz` adds the slipql fuzz run and the differential run; `--installed` adds `check-installed.sh`; `--all` adds both. It exits 1 when a step fails, and needs everything the scripts above need, plus Flutter and `dbus-run-session`.

## What this cannot test

Section 2 states properties of a container, so each case is a file plus an
expected verdict. Section 3 states requirements on programs (preserving unknown
keys, refusing to sanitize a bad `content.file`, escaping a name before
displaying it), and no sample file can test those. What an explicit extraction
writes is the exception, recorded by the `extract` keys above.

Some of §3 is reachable anyway, by handing an implementation a container and
reading the verdict it reports: that is what the `out-of-scope/` and
`undetermined/` cases do. Uniqueness is reachable the same way, because a
container carrying duplicate names separates a reader that enumerates the central
directory from one that asks its ZIP library for a name. `reject/duplicate-flyleaves-agreeing`
is the one that reaches it cleanly: the other two can be rejected for a reason
downstream of the duplicate.

Section 6 cannot be tested either, and for a different reason. The bound it
requires on the flyleaf belongs to the implementation, so no expected
verdict can depend on it: a reader that answers `undetermined` for a container
larger than its own limit is obeying §6, and the same file would have to be
`accept` for a reader with a larger one. `accept/flyleaf-high-compression-ratio`
tests the part that does not vary: that a high ratio alone is not grounds to
refuse.

## Containers worth knowing about

`accept/encrypted-content-file.slpc` and `undetermined/encrypted-flyleaf.slpc`
use ZipCrypto with the password `conformance`.

`accept/flyleaf-inline-table-multiline.slpc` uses an inline table spanning
several lines, which is legal in TOML 1.1.0 and not in 1.0.0. It is the only
case that fails if an implementation links a 1.0.0 parser, which §2.2 no longer
permits.

`accept/content-file-name-bidi-override.slpc` carries U+202E in `content.file`. It is
a conformant name and the case expects `accept`; whether the name is displayed
safely is the §3 requirement above, which no file can check. A terminal that
applies the override will render this case id and the name misleadingly, which
is the point of the rule.

`out-of-scope/version-1-0.slpc` is a conformant 1.0 container and the only case
whose flyleaf is named `slipcase.metadata.toml`. A reader that knows only 1.1's
name finds no flyleaf in it, which is the gap SPEC Appendix C describes; the
expected verdict assumes a reader that knows both names.
`accept/version-1-0-names-as-extras.slpc` carries both 1.0 names beside the 1.1
ones, each pointing at a member that does not exist.

`reject/archive-preceded-by-data.slpc` and `reject/two-archives-in-one-file.slpc`
are the two cases mainstream ZIP implementations disagree with. Info-ZIP,
Python's `zipfile` and the Rust `zip` crate all open both by adjusting the
recorded offsets against wherever the archive begins. §2.1 takes those offsets
from the start of the file, so both are non-conformant here and an
implementation built on a library that adjusts has to check the offsets itself.
