# LinguINI

A lean INI file reader and writer for Perl. It reads INI text into an
object that gets and sets each part and writes it back, and uses only
core modules. This file is not distributed.

## Layout

* `lib/LinguINI.pm` is the module, with its docs.
* `lib/LinguINI/Writer.pm` is private to it, and has the code for `set`
  and `write`.
* `$VERSION` is in both files.
* `Makefile.PL` is a modulino. Run it to build, or `require` it and call
  `arguments` to get the `WriteMakefile` data.
* `t/` holds the tests, and `xt/` holds author tests.
* `MANIFEST` lists the files in the distribution. Add new files to it.
* `Changes` is the change log. It's written at release time.

## Perl and prerequisites

* The minimum perl is v5.36 (`MIN_PERL_VERSION` in `Makefile.PL`).
* The only runtime prerequisites are Carp and Scalar::Util, which come with
  Perl. The module loads each one only when it needs it.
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
  `read_handle`, return an object of the class they're called on, or
  die.
* The object is a hash with `data`, the hash of hashes, and `text`,
  exactly what was read, with its byte order mark, comments, and line
  endings. From `read_handle` it also has `decoded`, which is true if the
  handle's last layer is `utf8`.
* `write` to a path dies for non-ASCII output from decoded text, so it
  can't silently change a file's encoding. `utf8::is_utf8` can't be used
  for this, since it shows how perl stores a string.
* `_croak` localizes `$!`, because loading Carp changes it.
* `set` checks a key and value by parsing the lines that would hold
  them, so it always agrees with the parser. The key goes first, so both
  `set`s refuse one that starts with a byte order mark.
* `write` builds its whole output and checks that it parses to the data
  before it opens anything, so bad data can't damage a file.
* `write` takes an object that overloads `""` as a path, unless it's an
  open handle.
* `write` with no changes gives exactly the text that was read.
  `read_file` uses `:raw`, and so does `write` to a path.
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
* Text with a NUL character anywhere dies, because it's probably
  undecoded UTF-16.
* A long, strange line must not make parsing slow. `t/long_lines.t`
  checks that.
* The module doesn't change the caller's `$!`, `$@` (unless it dies),
  `$/`, or string.

## Settled decisions

* `_parse` walks the text with `\G` and takes a whole line, or a run of
  blank lines and comments, with each match. Splitting the text into lines
  first was slower. It works out a line number only for an error.
* In a pattern with `\G`, don't require a character that can be far ahead.
  Perl looks for it in all the text that's left before each try, so the
  time grows with the square of the text's length. That's why `_parse`'s
  key pattern has `[=\0]` and not `=`: text with NUL is refused first.
  `t/long_lines.t` checks that.
* Global keys are under `.`, the value of `GLOBAL`. `[.]` is refused, so
  nothing can collide with it.
* `GLOBAL` is a sub with an empty prototype, so perl inlines it. The
  `constant` module would load other modules.
* `set` and `write` load `LinguINI::Writer` the first time either is
  called. With all the code in one file, loading took longer than loading
  Config::Tiny, mostly in compile time, and a program that only reads
  doesn't need that code.
* `write` keeps comments and order. All of that is in `_merge` in the
  writer, which is the only thing that uses `text`, so a writer of just
  the data could replace it.
* `_merge` has its own pattern for keys and headers, so that `_parse`
  doesn't have to record positions and reading stays fast. It has to agree
  with `_parse`'s patterns, so change them together.
* `_merge` searches a copy of the text in which each CR, and the space
  before each comment that follows a value, is a newline. Every position in
  the copy is the same as in the text.
* `_merge` takes the text apart with `unpack`, because many `substr` calls
  on long decoded text took time that grew with the square of its length.
  `t/write.t` checks that.
* `_same` is two loops, since the data always has two levels. Calling
  itself for each value took almost twice as long.
* The class methods' result is an object, so callers ask it for each part
  and don't depend on how it's stored.
* `section` blesses the section's hash when it's called. Blessing each
  one during the parse made parsing up to 2.5% slower.
* `LinguINI::Section::get` is in the same file, with no `package` block,
  which would be another scope.
* There are no options, not even for the encoding. Callers decode by
  opening the file with a layer and using `read_handle`.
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
  characters such as `\xA0` and `\x85`, which can be bytes in the middle
  of a UTF-8 character in undecoded text.
* After a value, `;` or `#` starts a comment only with a space or tab
  before it, and a space, a tab, or the end of the line after it. That
  keeps colors such as `#fff` and URLs such as `http://h/#frag` whole.
