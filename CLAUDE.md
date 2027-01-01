# LinguINI

A lean INI file reader and writer for Perl. It reads INI text into an
object that gets and sets each part and writes it back, and uses only
core modules. This file is not distributed.

## Layout

* `lib/LinguINI.pm` is the module, with its docs.
* `lib/LinguINI/Writer.pm` is private to it, and has the code for `write`.
* `lib/LinguINI/Lint.pm` is the linter, and `bin/lintguini` prints what
  it finds. LinguINI never loads it.
* `$VERSION` is in all four of those files.
* `Makefile.PL` is a modulino. Run it to build, or `require` it and call
  `arguments` to get the `WriteMakefile` data.
* `t/` holds the tests, and `xt/` holds author tests.
* `MANIFEST` lists the files in the distribution. Add new files to it.
* `Changes` is the change log. It's written at release time.

## Perl and prerequisites

* The minimum perl is v5.36 (`MIN_PERL_VERSION` in `Makefile.PL`).
* The only runtime prerequisite is Scalar::Util, which comes with Perl. The
  module loads it only when it needs it. `lintguini` also
  uses Getopt::Long, and JSON::PP for `--json`, which come with Perl too.
* Don't add anything that isn't in core, and nothing that involves Moose
  or Moo.

## Tests

* `prove -l t` runs the tests. `perl Makefile.PL` followed by `make test`
  runs them too.
* With Test::Manifest installed, `make test` runs only the files listed
  in `t/test_manifest`, in that order. Add new test files there.
* `prove -lv xt/benchmark.t` compares the parsing speed and load time with
  Config::Tiny and Config::IniFiles, and shows the times. It skips a module
  that doesn't load. If they aren't installed, add `-I` with the `lib`
  directory of an unpacked copy of each. Don't run anything else heavy at
  the same time.

## Behavior to preserve

* The three class methods, `read_file`, `read_string`, and
  `read_fh`, return an object of the class they're called on, or
  die.
* LinguINI reads and writes only UTF-8. Anyone who wants something else
  converts it.
* Lines end in newlines, and a `\r` anywhere in the text is an error. brian:
  "everything must be newline line endings, and \r\n is not converted". A
  handle with a `:crlf` layer is one way to convert.
* Every section name, key, and value that the module returns is a decoded
  string. `read_file` dies if the file isn't UTF-8, and `write` expects
  decoded strings from `set`.
* The handle for `read_fh` has to give UTF-8 bytes, and it dies if it
  doesn't. It doesn't look at the handle's layers. brian: "it's either
  UTF-8 or it's their fault". `read_string` takes characters.
* The object is a hash with `data`, the hash of hashes, and `order`, the
  section names in the order they first came in the text. Each name is in
  `order` once, `GLOBAL` never is, and `set` adds a new section to the end.
  It doesn't keep the text that was read.
* `write` to a path always writes UTF-8.
* `write` to a handle prints characters if the handle's last output layer
  is `utf8`, and UTF-8 bytes otherwise.
* `utf8::is_utf8` can't decide any of this, since it shows how perl
  stores a string.
* `_croak` makes its own message with `caller` and doesn't use Carp. It
  skips every `LinguINI` package and any subclass, so the message points at
  the same line that Carp would give.
* Each `require` in a sub is `state $rc = require ...`, so it runs only
  once. brian: "use the state trick with all `require` statements".
* `set` only changes the hash. brian, about checking the value: "that's
  only a problem when you write to a file, and that only happens in write.
  just quote the values."
* `write` builds its whole output before it opens anything. It puts double
  quotes around a value that needs them to read back the same, and dies for
  anything that can't be written, such as a value with a newline or a key
  with `=`.
* Reading takes double quotes off a whole value. Inside them, `;` and `#`
  aren't comments and `\"` is a quote. brian: "there is no interpolation",
  and "interior quotes are escaped though, and unescaped only if inside
  quotes". Other backslashes are only backslashes. The last quote that can
  end the value does, so `"C:\dir\"` is `C:\dir\`.
* A value with a quote inside that has no backslash, such as `"a" "b"`,
  isn't in quotes, so it keeps all of them.
* A `\` at the end of a line, after any comment is gone, continues the line
  on the next one, and spaces at the start of the next line go away. brian:
  "the \ at the end will just have to be quoted", so `write` puts a value
  that ends in `\` in quotes, and `dir=C:\dir\` takes in the next line.
* `write` takes an object that overloads `""` as a path, unless it's an
  open handle.
* `write` writes only the data: global keys, then each section after a
  blank line, as `key=value` lines that end in LF. `read_file` uses
  `:raw`, and so does `write` to a path.
* `sections` and `write` keep the sections in order. brian: "it's very
  important that sections retain their order". The keys are in any order, so
  tests can't depend on it. brian: "don't sort the keys."
* `write` can write everything that the `read_*` methods can read, and it
  reads back the same. The one exception is a key that starts with a byte
  order mark, as when someone joins two files: the mark is lost if that key
  comes first. brian: "that's their fault".
* `set` and `write` leave the caller's `$@`, `$!`, `$/`, `$,`, and `$\`
  unchanged.
* Getting something that isn't there returns `undef`, and never dies or
  creates it. It doesn't warn either, except for an undefined name, which
  does warn, since that's a mistake in the caller's code.
* `as_hash` returns a new, unblessed copy of the data.
* Every input gives the right answer or a clear error, never a silent
  guess.
* A read that fails partway dies with the system's error. The module
  never parses part of a file. A good read can leave `$!` set, so data
  is refused only when the handle also reports an error.
* A NUL is an ordinary character. brian had the check for undecoded UTF-16
  taken out of `_parse`. The linter warns about NULs.
* A long, strange line must not make parsing slow. `t/long_lines.t`
  checks that.
* The module doesn't change the caller's `$!`, `$@` (unless it dies),
  `$/`, or strings.
* The linter has at least one error exactly when `read_file` refuses the
  file's contents. It gives `_parse` one line at a time, with any lines that
  a `\` joins to it, and asks `_parse` if the line continues. It repeats only
  four of the parser's rules: the line endings, what starts a header, what
  isn't a comment, and where a value in quotes starts. `t/lint.t` checks
  that they agree about errors.

## Settled decisions

* A space goes between `sub` or a sub's name and its signature, as in
  `sub get ( $self, $key )` and `sub ( $text )`.
* `_parse` walks the text with `\G` and takes a whole line, or a run of
  blank lines and comments, with each match. Splitting the text into lines
  first was slower. It works out a line number only for an error.
* In a pattern with `\G`, don't require a character that can be far ahead.
  Perl looks for it in all the text that's left before each try, so the
  time grows with the square of the text's length. That's why `_parse`'s
  key patterns have `[=\r]` and `["\r]`: the text has no `\r` there.
  `t/long_lines.t` checks that.
* Global keys are under `.`, the value of `GLOBAL`. `[.]` is refused, so
  nothing can collide with it.
* `GLOBAL` is a sub with an empty prototype, so perl inlines it. The
  `constant` module would load other modules.
* `write` loads `LinguINI::Writer` the first time it's called, since a
  program that only reads doesn't need that code.
* `_parse` puts a `\r` before each `;` and `#` in a value in quotes, so
  that removing the comments doesn't touch them, and takes it out with the
  backslashes. It does that only if a quote follows a comment marker on
  some line. Skipping those values while removing the comments took five
  times as long.
* `_parse` joins lines with one substitution over the whole text, which
  brian asked for. The comments have to be gone by then, and so does each
  `\r`, since joining can turn a value in quotes into one that isn't. The
  text from before joining gives the line number for an error.
* `write` looks at each key and value with `tr` and `index`, and gives only
  the odd ones to `_line`. Using patterns for all of them made `write` of
  1,000 lines take 1.3 ms, not 0.24.
* On perl v5.36, a line with more than 65,534 `\"` in it isn't read as
  a value in quotes, and perl warns.
* `_parse` is a class method, and blesses the object.
* `write` ignores the file that was read, so comments and the order of the
  keys are lost. brian: "I want to ignore the original file and just write
  out the new one, not caring about order or comments." It used to keep
  them, which took about half of its time. The sections do keep their
  order, since brian said later that it's very important. Recording it
  while parsing takes about 4% longer on ordinary files.
* `write` puts no space after the `=`. With one, a value such as the `; x`
  in `e=; x` would become a comment.
* The linter doesn't have to be fast. brian: "the Linter can be as slow as
  it likes". Keep its code simple.
* The linter depends on four of `_parse`'s rules: the line endings, what
  starts a header, what isn't a comment, and where a value in quotes
  starts. `lintguini` depends on what a `[.]` header looks like. Check those
  when you change `_parse`.
* `write` used to parse its output and compare it with the data. brian had
  that dropped, since it took about two thirds of the time.
* `write` appends each line to the output. Joining a list of lines took
  about 50% longer for a whole `write` of 1,000 lines.
* `write` empties a file when it opens it. Writing over the old text and
  then cutting the file to length is faster for small files, but it broke
  writing to `/dev/stdout`, and an interrupted write could leave old lines
  after the new ones.
* The class methods' result is an object, so callers ask it for each part
  and don't depend on how it's stored.
* `section` blesses the section's hash when it's called. Blessing each
  one during the parse made parsing up to 2.5% slower.
* `LinguINI::Section::get` is in the same file, with no `package` block,
  which would be another scope.
* brian's rule: "we document that we only read and write UTF-8. If they
  want something else, they have to convert". So there are no options, not
  even for the encoding. For `write`, a handle with an encoding layer is
  one way to convert.
* Decoding and encoding use `utf8::decode` and `utf8::encode`, which are
  built in. `Encode` would be another module to load. `utf8::decode` also
  takes surrogates and code points above U+10FFFF.
* `read_file` opens the file with `:raw`, and `read_fh` decodes. brian
  tried `:encoding(UTF-8)` with no decoding in `read_fh`, and went back.
  That layer loads Encode, so a program that reads one file took 9.4 ms
  instead of 3.0, and a file that wasn't UTF-8 gave a warning and escapes
  such as `\xE9` in the strings, where now it dies.
* `read_file` opens the file and calls `read_fh` with the handle and the
  path. The path is private to them. It's for the messages, and it means
  that the handle is known to be open, so reading a file doesn't load
  Scalar::Util, which takes almost 2 ms.
* `read_string` goes straight to `_parse`, not through a handle, since
  perl can't open a string with characters over 0xFF.
* `write` finds a tied handle with `tied`, since perl shows the layers of a
  handle that was opened before it was tied.
* A byte order mark is only `\x{FEFF}`, since the text is decoded. The
  three bytes of a UTF-8 one are ordinary characters to `read_string`.
* The module starts with `use v5.36` instead of `use strict` and
  `use warnings`. It turns both on without loading either file, which
  keeps startup fast.
* The module uses neither `use warnings` nor `no warnings`. Both load
  warnings.pm, which slows startup.
* Avoid creating scopes in the module, because entering a scope costs
  time. Flattening the loop's if/elsif chain made typical files 3 to 5%
  faster to parse, and files that are half section headers about 1.5%
  slower.
* Only spaces and tabs are trimmed. Under `use v5.36`, `\s` also matches
  characters such as `\xA0` and `\x85`, which are part of a value.
* After a value, `;` or `#` starts a comment only with a space or tab
  before it, and a space, a tab, or the end of the line after it. That
  keeps colors such as `#fff` and URLs such as `http://h/#frag` whole.
