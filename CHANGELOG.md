# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Changed

- Build the usage corpus once per run instead of once per strategy. A partials-only scan skips it entirely ([#126](https://github.com/kerrizor/keela/issues/126)).

## [1.0.2] - 2026-12-21

### Fixed

- **Dead `!=`, `<=` and `>=` methods are now reported.** Their names end in `=`, so the methods strategy treated them as setters and looked for the name minus its last `=`, which matched almost any `=` in the source. They are now matched as operators, and a longer operator no longer counts as a use of a shorter one (`<=>` does not use `<=`). `==` and `===` had the same bug but are now always treated as used (see the protocol methods entry below). `[]=` keeps its old match for now, because it is called as `h[k] = v` and never appears by name. A baseline may now list these operators as new, so review them or run `--update-baseline` after upgrading ([#155](https://github.com/kerrizor/keela/issues/155))
- **The methods strategy no longer reports Ruby protocol methods.** Ruby and the standard library call these without naming them: `p` calls `inspect`, `Enumerable` calls `each`, `5 + money` calls `coerce`, `"x" + money` calls `to_str`. They were reported as unused unless the name happened to appear somewhere else in the scanned code, which it usually does in a big repo and usually doesn't in a small one. They are now always treated as used, like `initialize`: `to_s`, `inspect`, `to_str`, `to_ary`, `to_hash`, `to_int`, `to_io`, `to_path`, `to_regexp`, `to_proc`, `==`, `eql?`, `hash`, `===`, `<=>`, `each`, `coerce`, `marshal_dump`, `marshal_load`, `_dump`, `_load`, `encode_with` and `init_with`, plus their `self.` forms. This is deliberate: a protocol method that really is dead won't be reported, so every reported entry stays safe to delete. `call` and Rails methods such as `to_param` and `as_json` are left out, since `call` is also a common ordinary method name. Exclusions for these names keep working and are not reported as stale. A baseline that lists them will show them as removed, so run `--update-baseline` after upgrading ([#154](https://github.com/kerrizor/keela/issues/154))
- **A `def` inside a regex or string is no longer read as a method definition.** The methods strategy matched `def` anywhere on a line, so `/^def run\(/` was reported as an unused method named `run\`, and `old_def, new_def = pair` as one named `=`. A `def` now has to start the statement, optionally after plain words such as `private` or `private_class_method`. Constants were not affected. A baseline that lists one of these phantom names will show it as removed, so run `--update-baseline` after upgrading ([#157](https://github.com/kerrizor/keela/issues/157))
- **Text inside a multi-line string or regex is no longer read as definitions.** The heredoc fix in 1.0.1 left out `"..."`, `%Q{}` and other string literals that span lines, so a line inside one that looked like `SETTINGS = 1` or `def fake_method` was reported as unused. keela now uses Ruby's own parser (Prism, part of Ruby since 3.3, so no new dependency) to find every string, heredoc and regex body, and skips the lines that lie wholly inside one. Code after a closing quote on the same line is still read. Files Ruby can't parse, such as HAML and ERB templates, keep the old heredoc scan. Usage detection is unchanged, so a name used in a `#{}` interpolation still counts as used. On the GitLab monolith this adds about 1 to 2 seconds to a `--type all,partials` run ([#152](https://github.com/kerrizor/keela/issues/152))
- **Methods called through RSpec predicate matchers are no longer reported.** RSpec turns `have_item("apple")` into a call to `has_item?` and `be_empty` into `empty?`, so the method name never appears at the call site, and specs that were scanned as usage did not count. The methods strategy now treats `have_foo` as a use of `has_foo?`, and `be_foo`, `be_a_foo` and `be_an_foo` as a use of `foo?` or `foos?`, the same names RSpec tries. This only marks more methods as used, so it cannot add a finding. It only matters where specs are scanned. On the GitLab monolith with `spec/` added, it settles `Ci::Pipeline#parent?`, which only `be_parent` calls. A baseline that lists such a method will show it as removed, so run `--update-baseline` after upgrading ([#156](https://github.com/kerrizor/keela/issues/156))

## [1.0.1] - 2026-12-17

### Fixed

- **`--quiet` no longer hides why a run failed.** It suppressed all output, so a failing run in CI or a git hook exited 1 with nothing to read. `--quiet` now hides only the progress bar, strategy headers, timing and success messages. Newly unused code, removed baseline entries and stale exclusions still print whenever they fail the run. A passing run, or a `--report` or `--update-baseline` run, still prints nothing. Structured formats such as `--format json` are unchanged. The progress bar is also turned off whenever stdout is not a terminal, so CI no longer needs `--quiet` to keep it out of the log ([#145](https://github.com/kerrizor/keela/issues/145))
- **The methods strategy no longer reports methods Ruby calls itself.** `initialize` is called by `.new`, so it never appears at a call site, and every constructor was reported as unused unless the word `initialize` happened to appear somewhere else in the scanned code. The same went for `initialize_copy`, `initialize_dup`, `initialize_clone`, `method_missing`, `respond_to_missing?`, `const_missing`, `inherited`, `included`, `extended`, `prepended`, `method_added`, `method_removed` and `singleton_method_added`, including their `self.` forms. Exclusions for these names keep working and are not reported as stale. A baseline that lists them will now show them as removed, so run `--update-baseline` after upgrading ([#146](https://github.com/kerrizor/keela/issues/146))
- **Text inside a heredoc is no longer read as definitions.** A line such as `ENGINE = ReplacingMergeTree(applied_at)` in a `<<~SQL` heredoc was reported as an unused constant, and a `def` or `delegate` in a heredoc was read the same way by the other strategies. Heredoc bodies are now skipped when finding definitions, for `<<~`, `<<-` and bare `<<` heredocs, quoted or not, chained (`<<~SQL.squish`), passed as an argument, or two started on one line. Custom strategies that use the default line-by-line parsing get this too. Usage detection is unchanged, so a constant used in a `#{}` interpolation inside a heredoc still counts as used. A baseline that lists heredoc text will now show it as removed, so run `--update-baseline` after upgrading. Multi-line string literals other than heredocs are still read as code ([#144](https://github.com/kerrizor/keela/issues/144))
- **A baseline key with nothing under it no longer crashes the run.** Deleting the last name under a file by hand left a key with no list, and keela died with a `TypeError` instead of printing a report. Empty file keys and empty strategy keys are now read as empty, and `--update-baseline` leaves them out of the saved file ([#149](https://github.com/kerrizor/keela/issues/149))

## [1.0.0] - 2026-12-15

### Changed

- **Usage detection is about 9× cheaper in CPU on large codebases, with an unchanged report.** Each strategy used to match one regexp per definition against the whole concatenated source, so a run cost N definitions × the codebase. The methods, constants, scopes, attributes and delegations strategies now scan the source once for every token their usage regexp could accept and settle a definition with a `Set` lookup. Names the index can't vouch for (operators, and names that really are unused) still go through the per-name regexp, so the result is exact. A new `Strategy#known_used?` hook carries this, and it may only return true where `#used?` would. On the GitLab monolith, `--type all,partials` went from 226 s to 24 s of CPU, and from 126 s to 29 s of wall time on 2 cores
- **The methods token index now answers setter checks (`foo=`, `self.foo=`) too.** The setter usage regexp counts `foo=` as used wherever `foo` is followed by any non-word character outside a `def`, so the tokens the methods index already collects (`foo`, `foo?`, `foo!`) prove it without a new scan. A setter only ever written inside a longer word (`xfoo` for `foo=`) and operator methods (`[]=`, `==`) still go through the per-name regexp, so the report is unchanged. On the GitLab monolith this settles 266 of 269 setters, and the methods checks that fall through to the regexp drop from 574 to 308 ([#124](https://github.com/kerrizor/keela/issues/124))
- **Loading files walks each directory pattern once instead of once per extension.** Every directory pattern used to be globbed once per extension, and each `**` walk stats the whole tree whatever extension it is looking for. Each pattern is now globbed once with `*` in place of the extension and filtered per extension with `File.fnmatch?`. The result is the same files in the same extension-major order, matched case-insensitively wherever `Dir.glob` would (a case-insensitive filesystem such as the macOS default). On the GitLab monolith (4 patterns × 5 extensions), listing the files went from 4.2 s to 1.2 s ([#125](https://github.com/kerrizor/keela/issues/125))
- **Newly unused code is printed ready to paste into the exclusions file.** The list under "Please remove these…" is now indented to sit under a strategy key, and each entry reads `- name: REASON`, so it can be pasted under `methods:` (or any strategy) and the reasons filled in. Names YAML would misread, such as `[]=`, are quoted. With `source_location` on, the line number moves into a trailing YAML comment. Only this message changed: `--report`, the baseline and the exclusions file are written as before ([#116](https://github.com/kerrizor/keela/issues/116))
- **`Strategy#skip_comments?` now defaults to `true`.** Every built-in strategy already returned `true`, so only custom strategies change: lines starting with `#` are no longer read as definitions. A custom strategy that needs them can override `skip_comments?` to return `false`. The built-ins no longer override it
- **The public `Strategy` API is now documented.** The README's Custom Strategies section lists the methods a strategy can implement, which follow semantic versioning. `used?`, `known_used?` and `prepare` are marked `@api private`: they are performance hooks that take a `Keela::Source` and may change in any release. The README example also overrode `definition_file_pattern`, which silently turned off the `definition_paths` config. It now implements `default_definition_file_pattern`
- **Entries for deleted files are listed apart from entries for deleted code.** When a whole file was gone, its baseline or exclusion entries were listed method by method, the same as a single deleted method, which read like a false positive. Both the "removed unused" and "stale exclusions" messages now list missing files on their own, under "These files no longer exist. Remove their whole entries from …" ([#117](https://github.com/kerrizor/keela/issues/117))

### Fixed

- **A directory named like a source file no longer crashes the scan.** `Dir.glob` returns directories too, so a directory such as `app/models/concern.rb/` matched `*.rb` and `File.readlines` raised `Errno::EISDIR`. Loading now skips directories. The files inside them are still scanned
- **`--test-exclusions` now validates the `partials:` section.** The validator skipped it, so a partial exclusion whose file was deleted or renamed still passed as valid. An exclusions file containing only `partials:` crashed with a `NoMethodError`. Partial exclusions are now checked like every other type: a missing file or a name that doesn't match the file is reported as stale ([#118](https://github.com/kerrizor/keela/issues/118))
- **`--normalize-exclusions` no longer crashes on a file with only a `partials:` section.** The normalizer didn't recognize `partials` as a section name, so it read such a file as the legacy flat format and raised `NoMethodError` without rewriting it. Files with `partials:` alongside another section were already sorted correctly
- **The methods strategy no longer reports method definitions inside comments.** A commented-out `def`, or a `def` in a doc-comment example, was read as a real definition and reported as unused. Every other strategy already skipped comment lines. A baseline that lists such methods will now show them as removed ([#115](https://github.com/kerrizor/keela/issues/115))
- **A strategy that finds no files to check now says so.** When no source file matched a strategy's definition pattern, it reported 0 unused, which looked like a clean pass. The common case is `i18n_keys` on a gettext project, which has no `config/locales/*.yml`. keela now prints `keela: <strategy>: no files matched <pattern>, so nothing was checked` to stderr. It prints even with `--quiet` or a structured `--format`, and stdout is unchanged ([#91](https://github.com/kerrizor/keela/issues/91))

## [0.6.0] - 2026-10-30

### Added

- **Stale exclusions are now reported during a normal run, not just under `--test-exclusions`.** An entry in the excluded YAML whose definition no longer exists (removed, renamed, or its file deleted) was previously only caught by the separate `--test-exclusions` command, so the exclusions file silently rotted. A normal run now flags these inline, elevated to the same behavior as newly unused findings: in baseline mode it fails the run (exit 1), and structured output (`--format json|toon`) carries a `stale_exclusions` section and a `stale_total` summary count. Detection is scoped to the current strategy's section; legacy flat-format entries are skipped to avoid cross-strategy false positives ([#103](https://github.com/kerrizor/keela/issues/103))
- **New `--normalize-exclusions` flag rewrites the exclusions file in sorted, normalized order.** An explicit write mode (modeled on `--update-baseline`) that deep-sorts the excluded YAML: strategy keys, then file keys within each strategy, then the `name: reason` entries by name. It is reorder-only and non-destructive, it never prunes stale entries, and it preserves every reason verbatim (reasons containing colons stay quoted). Both the strategy-aware and legacy flat formats are handled, output is idempotent, and the file is rewritten with a fixed header (freeform comments are not preserved) ([#93](https://github.com/kerrizor/keela/issues/93))

### Changed

- Relaxed the `parallel` dependency from `~> 1.20` to `>= 1.20, < 3`, so keela no longer forces a downgrade in projects already on parallel 2.x, while still supporting 1.x ([#101](https://github.com/kerrizor/keela/pull/101))

### Fixed

- **`has_scope :name` is no longer swallowed as a false positive by the `scopes` strategy.** The usage regex excluded any line ending in `scope :` to skip the `scope :name` definition, but `has_scope :name` (common in Rails controllers and ActiveAdmin) also ends in `scope :`, so real usages were rejected and the scope was wrongly reported unused. The lookbehind now requires a whitespace character before `scope`, so an indented definition is still excluded while `has_scope` (preceded by `_`) counts as usage ([#100](https://github.com/kerrizor/keela/issues/100))
- **A method named only in a comment is no longer counted as used.** Usage detection matched its regex against the whole source, comments included, so a method whose name appeared in a comment was treated as called and genuinely dead code was never flagged. Whole-line Ruby comments (`.rb`, `.rake`, `.builder`) are now dropped from the usage corpus before matching. HAML is left alone (a leading `#` there is an element id), and `#{}` interpolation and trailing comments are kept, since telling a real `#` from one inside a string or regexp needs a tokenizer ([#104](https://github.com/kerrizor/keela/pull/104))
- Run every selected strategy in baseline mode even when an earlier strategy fails, so text and structured reports include all unused code findings ([#102](https://github.com/kerrizor/keela/pull/102)).
- **Lazy i18n lookups (`t(".key")`) in mailers, controllers, and `.text.` mailer templates are no longer reported as false-positive unused keys.** The `i18n_keys` strategy only expanded lazy lookups inside `.html.` view templates, so a lazy key used in a mailer/controller Ruby method or a `.text.erb` template was flagged unused. The view-path matcher now also covers `.text.` templates, and a pragmatic line scan of `app/mailers` and `app/controllers` (plus `ee/` variants) resolves each lazy `t(".x")` against its enclosing class and method scope, keeping `_mailer` for mailers and dropping `_controller` for controllers ([#73](https://github.com/kerrizor/keela/issues/73))
- **Multi-line `delegate` declarations now detect every delegated method, not just the one on the first line.** The `delegations` strategy parsed files line by line, so a `delegate` wrapped across several lines only matched the methods on the opening line; the continuation lines did not match `delegate` and the opening line had no `to:` for target/prefix detection. The strategy now joins each `delegate` statement, across continuation lines while a line ends in a comma (after a trailing comment is stripped), into one logical statement before extracting, so target, `prefix:`, and every method resolve correctly. Single-line delegates and comment skipping are preserved ([#52](https://github.com/kerrizor/keela/issues/52))

## [0.5.1] - 2026-10-06

### Changed

- **The `partials` strategy is dramatically faster on large codebases, up to ~27× less CPU.** It now collects every rendered partial in a single pass over the source instead of re-scanning the whole codebase once per partial. Measured against a large reference Rails monolith, partials went from the slowest strategy to effectively free, and no longer meaningfully slows a combined `--type all,partials` run. The report is unchanged ([#96](https://github.com/kerrizor/keela/pull/96))

## [0.5.0] - 2026-09-21

### Added

- **`partials` strategy**, which detects unused Rails view partials (`_*.html.{erb,haml,slim}`) in `app/views` and `ee/app/views`. It resolves explicit renders (`render "users/form"`, `render partial:`/`layout:`), relative bareword renders against the calling view or controller directory, `render_to_string`/`render_to_body`, and positional underscore paths (`render_to_string("shared/notes/_note")`). Opt-in via `--type partials` (not in the default set) while its false-positive rate is validated. Collection renders (`render @users`) and dynamic renders are documented limitations ([#82](https://github.com/kerrizor/keela/pull/82))
- **`partials` strategy: configurable custom render-helper allowlist.** App-specific helpers that render a partial from an explicit string path (e.g. GitLab's `view_to_html_string`, `tabs_json`) can be registered under `strategies.partials.render_helpers`, so they are recognized as usages instead of false-flagging the partial as unused. Configured helpers are matched only for explicit paths (positional path strings, positional underscore paths, and `partial:`/`layout:` keys), never for bareword-relative resolution, which stays limited to `render`/`render_to_string`/`render_to_body`. Default behavior is unchanged when unset ([#87](https://github.com/kerrizor/keela/pull/87))
- `Keela::Source`, which holds the concatenated source and its case-folded view
- `Strategy#used?` and `Strategy#prepare`, so a strategy can give a cheaper equivalent of its `usage_regex`. `Strategy#usage_regex` is unchanged, so existing custom strategies keep working

### Changed

- CI now tests against Ruby 3.3, 3.4, and 4.0; dropped end-of-life Ruby 3.1 and 3.2. Minimum required Ruby is now 3.3.0
- **Usage detection is faster.** On a 47.5 MB codebase of 24,783 files and 42,053 definitions, a full run went from 41s to 18.5s of wall time, and from 438s to 130s of CPU time. The report is unchanged
- **The `attributes` strategy checks its two patterns separately.** It matched one pattern built as an alternation of a bare reference and an `@ivar` reference. An alternation has no single mandatory literal, so the regexp engine cannot fast-forward to a candidate position and scans the whole source instead. Each pattern now keeps its literal
- **The `delegations` strategy folds the source instead of matching case-insensitively.** Only three ASCII fold targets have a non-ASCII source: U+017F folds to `s`, U+212A folds to `k`, and the eszett folds to `ss`. So once the scanned source is not entirely 7-bit ASCII, a `//i` pattern whose literal begins with `s` or `k` can no longer be found with a plain byte search, and takes 100x longer or worse. A single non-ASCII character in any scanned file is enough to put a whole run on that path, and method names beginning with `s` are common, so delegations such as `squash_never?` and `sentry_issue` each cost about a second. The source is now case-folded once per run and matched with a case-sensitive pattern. It falls back to the case-insensitive pattern when folding would not give the same answer, which only happens with non-ASCII source, for example a character that folds to two characters, or a non-ASCII character that folds into ASCII

### Fixed

- **`partials` strategy: a render inside a single-line ERB comment no longer counts as a usage.** A commented-out `<%# render "users/old_form" %>` (including the trim variants `<%-# ... %>` and `<%# ... -%>`) previously marked the partial used, hiding effectively dead partials. Single-line ERB comment tags are now stripped before render-matching in both the explicit-path and bareword/positional-underscore paths. Multi-line ERB comments and HAML comments remain out of scope and are still counted ([#88](https://github.com/kerrizor/keela/pull/88))
- Usage matches can no longer span a file boundary. The concatenated source joined files with no separator, so a file whose last line lacked a trailing newline glued onto the next file's first line, letting a match exist across a gap that is in no single file. This silently marked some unused code as used. Each file is now newline-terminated before concatenation, affecting every strategy ([#86](https://github.com/kerrizor/keela/pull/86))
- Unused entries are no longer listed more than once per file in reports and baselines when a single definition is extracted from multiple lines (e.g. the same method delegated twice, or a constant declared and referenced) ([#72](https://github.com/kerrizor/keela/pull/72))

## [0.4.1] - 2026-08-21

### Fixed

- Constants used as hash keys (`CONST => value`) or in rescue splats (`rescue *ERRORS => e`) are now correctly detected as used ([#63](https://github.com/kerrizor/keela/pull/63))
- Methods referenced as literal symbols (`:method_name`) are now detected as used, including Rails callbacks, `send(:method)`, `validate :method`, etc. ([#64](https://github.com/kerrizor/keela/issues/64))
- I18n pluralization keys (`one`, `other`, `zero`, etc.) are now detected as used when the parent key is called with `t('key', count: n)` ([#69](https://github.com/kerrizor/keela/pull/69))
- I18n lazy lookup (`t('.title')` in views) now correctly resolves to the full key based on the view path ([#17](https://github.com/kerrizor/keela/issues/17))

## [0.4.0] - 2026-08-14

### Added

- **Verbose mode** via `--verbose` flag to show files being scanned, glob patterns, and configuration for debugging ([#53](https://github.com/kerrizor/keela/pull/53))
- **Source location** via `--source-location` flag to show line numbers in reports for easier navigation ([#55](https://github.com/kerrizor/keela/pull/55))
- **Exclusion validation** via `--test-exclusions` flag to find stale entries in exclusion files ([#56](https://github.com/kerrizor/keela/pull/56))
- **TOON output format** via `--format toon` for token-efficient LLM-friendly output ([#58](https://github.com/kerrizor/keela/pull/58))
- **Configurable definition paths** per strategy via `strategies.<name>.definition_paths` in config file ([#59](https://github.com/kerrizor/keela/pull/59))

### Changed

- **`--quiet` now suppresses all output**, not just the progress bar. Use exit code for success/failure in scripts. ([#54](https://github.com/kerrizor/keela/pull/54))

### Fixed

- Multi-method delegate declarations now detect all methods, not just the first ([#51](https://github.com/kerrizor/keela/pull/51))
- Class methods (`def self.foo`) are now correctly detected as unused ([#60](https://github.com/kerrizor/keela/pull/60))

## [0.3.0] - 2026-08-05

### Added

- **Strategy-aware exclusion file format** - Exclusion files can now be organized by strategy (methods, scopes, etc.) to match the baseline file format. This allows excluding the same name in one strategy while flagging it in another. The legacy flat format is still supported for backward compatibility. ([#35](https://github.com/kerrizor/keela/pull/35))

### Changed

- **Performance: Share source files across strategies** - When scanning multiple strategies, source files are now loaded once and shared, reducing scan time by ~33% on large codebases. ([#37](https://github.com/kerrizor/keela/pull/37))

### Fixed

- CLI options now correctly override config file settings ([#36](https://github.com/kerrizor/keela/pull/36))

## [0.2.3] - 2026-07-31

### Fixed

- Constants strategy no longer detects regex match operator (`=~`) usage as constant definitions ([#31](https://github.com/kerrizor/keela/pull/31))

### Changed

- Stop tracking `Gemfile.lock` - gems should not commit their lockfile ([#33](https://github.com/kerrizor/keela/pull/33))

## [0.2.2] - 2026-07-27

### Changed

- Config file lookup now includes `.keela/config.yml` as the first option ([#30](https://github.com/kerrizor/keela/pull/30))
  - Lookup order: `.keela/config.yml` → `keela.yml` → `.keela.yml`

## [0.2.1] - 2026-07-27

### Added

- **Quiet mode** via `--quiet` / `-q` CLI flag to suppress progress bar output ([#26](https://github.com/kerrizor/keela/issues/26))

### Changed

- Default suggested excluded filename changed from `excluded.yml` to `keela_excluded.yml` for consistency with `keela_baseline.yml` ([#28](https://github.com/kerrizor/keela/pull/28))
- Default file locations now support `.keela/` directory with fallback to root ([#29](https://github.com/kerrizor/keela/pull/29))
  - Excluded: `.keela/excluded.yml` → `keela_excluded.yml`
  - Baseline: `.keela/baseline.yml` → `keela_baseline.yml`

## [0.2.0] - 2026-07-17

### Added

- `Baseline` class for managing multi-strategy baseline files ([#1](https://github.com/kerrizor/keela/pull/1))
- Single baseline file now supports multiple strategy sections (methods, scopes)
- **Constants strategy** for detecting unused constant definitions ([#2](https://github.com/kerrizor/keela/pull/2))
- **Delegations strategy** for detecting unused `delegate :method, to: :target` declarations ([#4](https://github.com/kerrizor/keela/pull/4))
- **Attributes strategy** for detecting unused `attr_accessor`, `attr_reader`, `attr_writer` declarations ([#5](https://github.com/kerrizor/keela/pull/5))
- **Config file support** (`keela.yml` or `.keela.yml`) for project-specific settings ([#11](https://github.com/kerrizor/keela/pull/11))
- **Exclude patterns** via `--exclude` CLI flag or `exclude_patterns` in config file ([#12](https://github.com/kerrizor/keela/pull/12))
- **Include patterns** via `--include` CLI flag or `include_patterns` in config file ([#14](https://github.com/kerrizor/keela/pull/14))
- **Configuration validation** - raises `ConfigurationError` if `directory_patterns` is customized while also using `include_patterns` or `exclude_patterns` ([#15](https://github.com/kerrizor/keela/pull/15))
- **I18n keys strategy (beta)** for detecting unused translation keys in locale files ([#16](https://github.com/kerrizor/keela/pull/16))
- **Multiple types** can now be specified with `--type methods,scopes,constants` ([#18](https://github.com/kerrizor/keela/pull/18))
- **JSON output** via `--format json` for machine-readable results ([#19](https://github.com/kerrizor/keela/pull/19))

### Fixed

- Running strategies separately no longer overwrites previous strategy data ([#1](https://github.com/kerrizor/keela/pull/1))

## [0.1.0] - 2026-07-16

### Added

- Initial release
- `Scanner` class for detecting unused code
- Built-in strategies for methods and scopes detection
- CLI tool with `--report` and `--update-baseline` modes
- Configurable file extensions and directory patterns
- Baseline comparison for CI integration
- Exclusion file support for false positives
