# Slipcase Specification

**Version:** 1.1  
**Status:** final

A Slipcase container is a ZIP archive that binds a single content file to a flyleaf describing it, so that the two travel as one file.

## 1. Terminology

The key words **MUST**, **MUST NOT**, and **MAY** are to be interpreted as described in BCP 14 ([RFC 2119](https://www.rfc-editor.org/rfc/rfc2119), [RFC 8174](https://www.rfc-editor.org/rfc/rfc8174)) when, and only when, they appear in capitals.

**Container**: a ZIP archive conforming to §2.  
**Flyleaf**: the archive member named `slipcase.flyleaf.toml`.  
**Content file**: the archive member named by the `content.file` key.  
**Implementation**: a program that reads or writes containers.

Section 2 states properties of a container, each of which can be checked against a file. Section 3 states requirements on implementations. Some of those can be put to an implementation by handing it a container and reading what it reports; the rest govern what it then writes or displays, and can be checked only by watching it work.

## 2. The container

### 2.1 Structure

A container MUST be a ZIP archive containing:

- exactly one member named `slipcase.flyleaf.toml`, conforming to §2.2; and
- exactly one member whose name equals the value of `content.file`, conforming to §2.3.

A container MAY contain any number of additional members. They have no defined meaning. A container is not made non-conformant by their presence, whatever their names.

Member names are taken from the central directory. Where a member's local file header records a different name, the central directory is authoritative.

The archive's structure is its end of central directory record, its Zip64 records where present, and its central directory, and each MUST be readable whole. A member's own bytes, its local file header and its data, are not structure. Damage confined to the flyleaf member's own bytes leaves the flyleaf unreadable (§2.2). Damage to any other member has no bearing on conformance: a validator need not read that member, and a content file that cannot be extracted is an extraction failure, not a property of the container.

The archive is located by scanning backwards from the end of the file for the end of central directory record. The offsets that record holds are taken from the start of the file, so a file whose central directory does not lie where they say is not a container. This excludes an archive preceded by other data, such as a self-extracting stub, and a file holding one archive after another. Some ZIP implementations read both by adjusting the recorded offsets against wherever the archive begins; a container needs no such adjustment.

That record MUST also end the file, its own comment included, and MUST describe a single-disk archive: the count of records on this disk and the count in total are equal, and both disk numbers are zero. Where a Zip64 end of central directory record is present, the two MUST agree about how many entries the directory holds and where it begins. Each of these is a field two readers can be made to read differently, and a file whose member list depends on which reader opened it is not a container whatever else it may be.

Names are decoded before they are compared: as UTF-8 where general purpose bit 11 is set, and as CP437 otherwise. Comparison is then exact over the decoded sequence of code points. It is case-sensitive, and no Unicode normalization is applied to either side. An implementation MUST apply the same decoding and the same comparison when matching `content.file` against member names.

### 2.2 The flyleaf

The flyleaf MUST be a valid [TOML 1.1.0](https://toml.io/en/v1.1.0) document, encoded as UTF-8. Where the member is encrypted, this applies to its decrypted bytes.

The document MAY begin with a byte order mark (U+FEFF). An implementation MUST skip a leading byte order mark before parsing and MUST NOT treat its presence as an error.

A container whose flyleaf cannot be read at all (because it is encrypted and the key is not held, or for any other reason) is **undetermined**: its conformance cannot be established from the file. A flyleaf cannot be read where its local file header is invalid or missing, where it is stored uncompressed and its recorded compressed and uncompressed sizes differ, so that which bytes are the flyleaf depends on which size a reader believes, or where its data does not decompress, decompresses to a size other than the one recorded, or does not match its recorded CRC-32. A flyleaf whose bytes are read whole and match their CRC-32 has been read, wherever in the file they lie. This is not the same as non-conformance, and §2.5 continues to forbid rejecting a container on the grounds that a member is encrypted.

It MUST contain the following two keys, and MAY contain any others:

```toml
slipcase_version = "1.1"

[content]
file = "report.pdf"
```

- **`slipcase_version`**: string. The version of this specification that the container conforms to. See §2.4.
- **`content.file`**: string. The name of the content file, subject to §2.3.

Additional keys are permitted at any depth. A container carrying keys not defined here, or not defined by any version of this specification, is conformant. This specification defines no other key and assigns no meaning to any key beyond the two above.

This specification defines no canonical TOML serialization, because TOML defines none. Two writers producing the same flyleaf will not necessarily produce identical bytes.

### 2.3 The content file

A container has exactly one content file. It MAY be of any type and any length, including zero.

`content.file` MUST:

- be non-empty;
- not be `.` or `..`;
- not contain `/` (U+002F) or `\` (U+005C);
- not contain `:` (U+003A);
- not contain any character in the range U+0000 to U+001F, or U+007F;
- not equal `slipcase.flyleaf.toml`.

In short, `content.file` is a plain filename and never a path.

Only the names `.` and `..` are excluded, not the sequence `..` wherever it occurs. `a..b` is a permitted name.

The content file MUST be a regular file entry. Directory entries, symbolic links, and every other entry type a ZIP implementation can record are excluded. The entry type is taken from the central directory's external file attributes. Where its version made by names a Unix host and the upper 16 bits hold a nonzero mode, the mode's file type decides it. Otherwise the MS-DOS directory attribute (0x10) marks a directory entry, and an entry without it is a regular file.

A content file MAY itself be a container. This requires no special handling and has no defined meaning.

### 2.4 The version key

`slipcase_version` names the version of this specification, not the version of the content file and not the revision of this document. Editorial revisions, such as corrections, clarifications and added examples, do not change it. It changes only when what counts as a conformant container changes.

Conformance is relative to a version. This document states whether a container declaring `1.1` conforms to it and states nothing about one declaring any other value. A container declaring `2.0`, or a value naming no version at all, is outside this document's conformance question rather than failing it. This specification constrains the value's type and not its shape.

**The value implies no compatibility, at any level.** An implementation written against one version cannot assume it can read a container declaring a higher one, including one differing only in its minor component. The minor component indicates the size of a revision to a reader of this document; it is not a promise to a program.

### 2.5 Unconstrained properties

The following are stated so that an implementer does not assume a restriction that is not present. A container MUST NOT be rejected on any of these grounds:

- the order of members;
- the compression method of any member;
- timestamps, external attributes except as they make the content file other than a regular file entry (§2.3), or extra fields;
- encryption of either member, by ZIP's own mechanisms or otherwise;
- the presence of additional members of any name, including `__MACOSX/`, `.DS_Store`, and `desktop.ini`, subject to the uniqueness required by §2.1;
- the use of Zip64.

## 3. Implementation requirements

An implementation:

- MUST NOT depend on the order of members;
- MUST establish the uniqueness required by §2.1 by enumerating central directory entries, and MUST NOT rely on a name-keyed lookup that resolves duplicate names to a single entry;
- MUST locate the content file by `content.file` alone, never by position, and never by the naming convention in Appendix B;
- MUST preserve keys in the flyleaf that it does not recognize, and MUST NOT reject a container because of them;
- MUST preserve members that it does not recognize when rewriting a container;
- MUST write only the content file, and the flyleaf if it needs it, when extracting, unless the caller has explicitly asked for other members, by name or all together;
- MUST pass over a directory entry among the members asked for, neither writing it nor refusing the request because of it, since writing a member creates the directories its name needs;
- MUST write another member only if it is a regular file entry whose name has a decoding under §2.1 and, split at `/`, yields segments that are each non-empty, not `.` or `..`, and free of `\` (U+005C), `:` (U+003A), and the characters U+0000 to U+001F and U+007F;
- MUST check everything a request will write, the content file and flyleaf included, before writing any of it, and MUST refuse the request, rather than sanitizing a name, if a member fails the rule above, if two share a name, or if one is named as a directory that another's name passes through;
- MUST NOT follow a symbolic link, or any other entry that redirects to another location, when creating or passing through a directory beneath the one the caller chose, and MUST NOT write outside the directory the caller chose;
- MUST NOT replace an existing file when writing a member, unless the caller has explicitly asked for replacement;
- MUST, where writing fails after part of a request has been written, remove the files and directories that request created before reporting the failure;
- MUST create each file and directory it writes with the permissions a newly created one would ordinarily receive, and MUST NOT apply permission bits recorded in the archive;
- MUST reject a container whose `content.file` violates §2.3, rather than sanitizing it;
- MUST render the Unicode bidirectional formatting characters (U+061C, U+200E–U+200F, U+202A–U+202E, U+2066–U+2069) in an escaped form when it displays `content.file` or a member name, rather than applying them;
- MUST NOT report a container whose `slipcase_version` it does not recognize as conformant to a version it does recognize;
- MUST NOT report a container as conformant, or as non-conformant, when it cannot read the flyleaf (§2.2).

The bidirectional requirement is one instance of a general obligation: a name is displayed and never interpreted. Where an implementation renders `content.file` into a medium that parses what it is handed (markup in a graphical toolkit or a desktop notification, HTML in a generated report), the characters that medium reserves have to be neutralized there as well. That is not stated as a requirement because the medium belongs to the implementation rather than to this specification, and a conformance suite cannot observe it.

Several of these are security requirements. The one that is not stated here is in §6, because bounding what a reader spends is something it must do before it knows whether it is holding a container at all.

## 4. File extension and media type

The file extension is `.slpc`. The media type is [`application/vnd.excelano.slipcase+zip`](https://www.iana.org/assignments/media-types/application/vnd.excelano.slipcase+zip), registered in the vendor tree of [RFC 6838](https://www.rfc-editor.org/rfc/rfc6838). It supersedes `application/x.slipcase+zip`, provisional in the unregistered `x.` tree, which the registration records as a deprecated alias.

Neither appears inside a container. A container is identified by opening it and finding a conformant flyleaf; this specification reserves no magic bytes and defines no identification by content.

## 5. Out of scope for this version

This version defines no signature or attestation mechanism, no encryption of its own, no aggregation of multiple content files, no checksum or fixity key, and no vocabulary of descriptive metadata keys. It takes no position on whether a container may be modified after it is written.

## 6. Security considerations

**Identifying a container is a parse of untrusted input.** A reader cannot know whether a file is a container without decompressing the flyleaf and parsing it as TOML, and it must do that before anything about the file has been established. This is not the position of a general ZIP consumer, which chooses what to extract and may decline. Deflate can return a little over a thousand bytes for every byte it is given, before whatever the TOML parser then spends, and a reader invoked automatically (a scanner, an indexer, a shell extension asked for a preview) is invoked on whatever happens to be in the directory.

An implementation MUST bound the decompressed size of the flyleaf, and the depth to which it parses that member, and MUST report a container exceeding either bound as undetermined rather than as non-conformant.

The size a central directory records for a member is not that bound. Nothing checks it against what the member inflates to, and mainstream ZIP implementations do not enforce it, so a directory entry declaring a hundred bytes may still yield two hundred megabytes. It is worth reading before inflating, because it refuses the ordinary case cheaply, but the bound has to be applied to the bytes as they arrive.

The bounds themselves are a matter for the implementation. Undetermined is the verdict because §2.2 already gives that answer for a flyleaf that cannot be read.

**Undetermined can be arranged.** A container whose flyleaf is encrypted is undetermined by §2.2, which follows from the format defining no encryption of its own and forbidding none. A program treating undetermined as *skip* can be made to skip on purpose, while the content file sits in the same archive unencrypted and legible to anything that never consulted the flyleaf. Undetermined is a reason to look further, not a reason to stop.

**Nesting is not bounded.** §2.3 permits a container as its own content file and assigns the arrangement no meaning, and nothing in this specification limits how deep it may go. Anything that follows a content file into another container needs a depth limit of its own. A reader that does not recurse has nothing to do here.

**A member name is attacker-controlled text.** §2.3 constrains `content.file` enough that it cannot express a path, and no further: every remaining name is one a writer was entitled to pack. It is still a string a person reads in order to decide whether to open something, which is what the display rule in §3 is for, and it is still a string that will become a filename on some filesystem whose rules this specification does not know. An implementation that cannot write the name it was given has a problem to report rather than a name to change.

**Every other member name can express a path.** §2.1 permits additional members whatever their names, and §3 permits writing them when a caller asks, so the rules on the write are all that stand between a name like `../../.ssh/authorized_keys` and the file it names. The segment rule in §3 settles what a name can say, and the check that runs before anything is written refuses every failure a name can predict. Some it cannot: two names differing only in case are distinct here and the same file on many filesystems, and a member can be encrypted or fail to inflate. Removing what the request created is what keeps a container from getting part of a request written by arranging for the rest to fail. A name cannot see the destination either: a directory already there may be a link to somewhere else, and on some platforms a name is altered on its way to the filesystem in ways the segment rule does not anticipate. That is why §3 also forbids following a link and writing outside the chosen directory, which hold whatever the filesystem does to the name.

## Appendix A. Example (non-normative)

A container holding `report.pdf`, built with standard tools:

```bash
cat > slipcase.flyleaf.toml <<'TOML'
slipcase_version = "1.1"

[content]
file = "report.pdf"
TOML

zip report.pdf.slpc slipcase.flyleaf.toml report.pdf
```

`unzip report.pdf.slpc` recovers both members.

## Appendix B. Naming convention (non-normative)

By convention a container is named for its content file with `.slpc` appended: `foo.pdf.slpc` holds `foo.pdf`. This keeps the content file's own extension visible and survives content files with double extensions or none at all.

It is a convention and nothing more. Nothing enforces it, a container may be named anything, and `content.file` is the only authority on the content file's name.

## Appendix C. Relationship to version 1.0

A container declaring `1.0` is governed by [version 1.0](https://github.com/excelano/slipcase/blob/v1.0/SPEC.md) of this specification, which names the flyleaf `slipcase.metadata.toml` and the content file key `payload.file`. Under this version those names carry no meaning: a member named `slipcase.metadata.toml` is an additional member under §2.1, and a `payload` table is an additional key under §2.2.

A reader establishes which version a container declares by reading its flyleaf, and the flyleaf's name is one of the things that differs. A reader that knows only this version's name finds no flyleaf in a 1.0 container and cannot reach the verdict §2.4 describes; reaching it takes knowing the 1.0 name as well. The name is the one thing in a container a reader has to know before it can learn anything else, and a version that changes it is unreadable, rather than out of scope, to every reader written before it.

Nothing else differs between the two versions. A conformant 1.0 container becomes a conformant 1.1 container by renaming its flyleaf, renaming the key within it, and changing the value of `slipcase_version`, and the reverse holds. §2.4 still applies: an implementation that recognizes one version and not the other reports a container declaring the other as outside its conformance question, not as non-conformant.
