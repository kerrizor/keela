# Keela 🐕

**Your Ruby codebase's forensic investigator.**

Like her namesake (the famous springer spaniel who helped solve cases by finding microscopic traces that eluded forensic teams), Keela sniffs out the dead code that `grep` missed.

```
🔍 7 strategies: methods, scopes, constants, delegates, attrs, i18n, partials
🎯 Baseline mode: only bark at NEW dead code
📊 JSON output for CI pipelines
```

## Why Remove Unused Code?

Dead code isn't harmless. It's actively costly:

- **Cognitive overhead**: Developers read and try to understand code that doesn't matter, slowing down onboarding and feature work
- **CI minutes**: Tests for unused methods still run, burning compute time on every pipeline
- **False confidence**: Test coverage metrics include dead code, masking gaps in the code that actually runs
- **Refactoring friction**: Unused code creates dependencies that make refactoring harder ("wait, is this called somewhere?")
- **Security surface**: More code means more potential vulnerabilities, even in paths users never hit

Most codebases accumulate dead code gradually: a feature flag that's always on, a method replaced but never deleted, a scope that lost its last caller. Keela helps you find it and clean it up.

## Installation

```bash
gem install keela
```

Or add to your Gemfile:

```ruby
gem 'keela', group: :development
```

## Quick Start

```bash
# First time: generate a baseline of current unused code
keela --update-baseline

# This creates .keela_baseline.yml in your project root

# From now on, just run:
keela

# Keela will fail if:
#   - NEW unused code is detected (someone added dead code)
#   - Previously unused code was REMOVED (time to update the baseline!)
```

## How It Works

Keela operates in two modes:

### Baseline Mode (Default)

If a `.keela_baseline.yml` file exists, Keela compares the current scan against it:

| Scenario | Result |
|----------|--------|
| No changes from baseline | ✅ Pass (silent, exit 0) |
| NEW unused code detected | ❌ Fail (shows new items) |
| Code REMOVED from baseline | ❌ Fail (prompts to update baseline) |
| STALE exclusion (its definition is gone) | ❌ Fail (shows stale entries to remove) |

This lets you gradually pay down tech debt while preventing new dead code from sneaking in.

The baseline file is organized by strategy:

```yaml
# .keela_baseline.yml
methods:
  app/models/user.rb:
    - legacy_method
    - old_callback
  app/helpers/application_helper.rb:
    - unused_helper
scopes:
  app/models/user.rb:
    - inactive
    - archived
constants:
  app/models/user.rb:
    - OLD_STATUS
```

**Note:** The baseline file only stores names, not line numbers. This prevents false positives when code moves within a file.

### Report Mode

If no baseline exists (or you use `--report`), Keela shows all unused code:

```bash
keela --report
```

## What "Unused" Means

Keela defines "unused" as **unused in production code**, not just unused anywhere.

By default, Keela scans `app/`, `lib/`, and `config/` directories. It intentionally
excludes `spec/` and `test/` directories because:

1. **Tests aren't usage.** Code that only exists to be tested isn't providing
   application value. If you delete the unused code, you delete its tests too.

2. **Tests can cover dead code.** A method with 100% test coverage can still be
   dead if nothing in the application calls it.

3. **Cleaner signal.** Including test files would hide genuinely unused code
   behind "but it has tests!" false negatives.

If Keela flags something that's only used in tests, consider whether the code
(and its tests) can be removed entirely. If the code is intentionally test-only
(e.g., test helpers defined in `app/`), add it to your exclusion file.

To include test directories in usage scanning (not recommended), use `--include`:

```bash
keela --include 'test/**/*.rb' --include 'spec/**/*.rb'
```

## Command Line Options

```bash
# Scan for all unused code (methods, scopes, constants, delegations, attributes)
keela

# Scan for specific types
keela --type methods
keela --type scopes

# Opt-in strategies (not in the default run)
keela --type i18n_keys
keela --type partials

# Combine multiple types
keela --type methods,scopes,constants

# Force report mode (ignore baseline)
keela --report

# Update the baseline file
keela --update-baseline

# Use a custom baseline path
keela --baseline config/unused_baseline.yml

# Specify excluded items file
keela --excluded config/keela_excluded.yml

# Custom file extensions
keela --extensions rb,rake,haml

# Exclude files matching patterns
keela --exclude 'vendor/**/*' --exclude 'tmp/**/*'

# Include additional directories (adds to defaults)
keela --include 'engines/**/*.rb' --include 'custom/**/*.rb'

# Use a custom config file
keela --config path/to/keela.yml

# Output as JSON (for CI integrations)
keela --format json

# Print only failures: no progress bar, headers, timing or success messages.
# A failing run still prints what failed. The progress bar is already off when
# stdout is not a terminal, so CI does not need this flag.
keela --quiet
keela -q

# Show verbose debugging output (files scanned, patterns used)
keela --verbose

# Show source location (file:line) for each unused item
keela --source-location

# Validate exclusion file entries (find stale exclusions)
keela --test-exclusions

# Rewrite the exclusion file in sorted, normalized order
keela --normalize-exclusions

# Show version
keela --version
```

## Detection Strategies

Keela detects several types of unused code:

| Strategy | Detects | Example |
|----------|---------|---------|
| **methods** | Unused method definitions | `def unused_method` |
| **scopes** | Unused ActiveRecord scopes | `scope :unused_scope, -> { }` |
| **constants** | Unused constants | `UNUSED_CONSTANT = 'value'` |
| **delegations** | Unused delegate declarations | `delegate :unused, to: :target` |
| **attributes** | Unused attr_* declarations | `attr_accessor :unused_attr` |
| **i18n_keys** _(beta)_ | Unused translation keys | `en.users.unused_key` in locale YAML |
| **partials** _(beta)_ | Unused Rails view partials | `app/views/users/_unused.html.erb` |

Run all strategies (default) or target specific ones with `--type`.

The methods strategy never reports methods Ruby calls itself: `initialize`, `initialize_copy`, `initialize_dup`, `initialize_clone`, `method_missing`, `respond_to_missing?`, `const_missing`, `inherited`, `included`, `extended`, `prepended`, `method_added`, `method_removed` and `singleton_method_added`. It also never reports the protocol methods Ruby and the standard library call without naming them: `to_s`, `inspect`, `to_str`, `to_ary`, `to_hash`, `to_int`, `to_io`, `to_path`, `to_regexp`, `to_proc`, `==`, `eql?`, `hash`, `===`, `<=>`, `each`, `coerce`, `marshal_dump`, `marshal_load`, `_dump`, `_load`, `encode_with` and `init_with`. A dead one of these won't be reported either. `call` is not on the list, so exclude it if your code relies on `.()` or passes objects as callables.

**Note:** The `i18n_keys` and `partials` strategies are not included in `--type all`. Run them explicitly with `--type i18n_keys` or `--type partials`.

**What beta means:** a beta strategy's detection can change in a minor release. As false positives get fixed it may report fewer (or different) items, so a baseline that includes `i18n_keys` or `partials` may need `--update-baseline` after an upgrade. Its config options, the CLI, and the file formats follow semantic versioning like the rest of keela.

### I18n Keys (Beta)

The `i18n_keys` strategy is **beta** and may produce false positives. It cannot detect:

- **Dynamic keys** - `t("users.#{action}.title")` with interpolated segments
- **Model translations** - `User.human_attribute_name(:email)` and `User.model_name.human`

The following patterns ARE now supported:
- **Lazy lookup** - `t('.title')` in views resolves based on the view path
- **Pluralization siblings** - `t('key', count: n)` marks all plural forms as used

Review results carefully and use the exclusion file for known false positives.

### Partials (Beta)

The `partials` strategy is **beta** and may produce false positives. It detects unused Rails view partials (`_*.html.{erb,haml,slim}`) in `app/views` and `ee/app/views`, and resolves usage through `render` (and `render_to_string`/`render_to_body`) calls in views and controllers: explicit paths (`render "users/form"`, `render partial:`/`layout:`), relative bareword renders against the calling file's directory, and positional underscore paths (`render_to_string("shared/notes/_note")`).

It cannot detect:

- **Collection/object rendering** - `render @users` infers the partial from the object's class at runtime, which static analysis cannot resolve
- **Dynamic rendering** - `render partial_name` where the partial name is a variable

**Custom render helpers** (project-specific methods that render a partial from a string path, e.g. `view_to_html_string`) are not recognized by default, but you can register them with the `render_helpers` option so their partials are not false-flagged. See [Customizing Render Helpers Per Strategy](#customizing-render-helpers-per-strategy).

Partials only reached via the undetectable patterns above may be reported as unused. Review results carefully and use the exclusion file (or baseline) for known false positives.

## Limitations

Keela uses static analysis: it reads your code without executing it. This means some patterns are **fundamentally undetectable**.

### What Keela CAN Detect

Keela detects **literal references** to methods, constants, etc.:

```ruby
# ✅ Direct calls
user.save
User.find(1)

# ✅ Literal symbol references
before_save :ensure_token
validate :check_valid
send(:process_data)
respond_to?(:optional_method)
```

### What Keela CANNOT Detect

**Dynamic dispatch** with interpolation or variables cannot be analyzed statically:

```ruby
# ❌ Interpolated symbols: what method does this call?
public_send(:"add_#{role}", user)

# ❌ Variable method names: could be anything
send(method_name)

# ❌ Computed method names
define_method(compute_name) { }
```

To detect these, Keela would need to trace all possible runtime values, essentially becoming a Ruby interpreter. This is not a bug; it's a fundamental limitation of static analysis.

### Handling False Positives

When Keela reports a method as unused but it's actually called dynamically, add it to your exclusion file:

```yaml
# .keela/excluded.yml
methods:
  app/models/project_team.rb:
    - add_owner: "Called via public_send(:\"add_\#{role}\")"
    - add_maintainer: "Called via public_send(:\"add_\#{role}\")"
    - add_developer: "Called via public_send(:\"add_\#{role}\")"
```

**Tip:** If you see `send`, `public_send`, or `define_method` with interpolation in a file, expect some false positives for methods in that file.

## Configuration File

Create a `keela.yml` or `.keela.yml` in your project root:

```yaml
# keela.yml
extensions:
  - rb
  - haml
  - erb

exclude_patterns:
  - "vendor/**/*"
  - "tmp/**/*"

include_patterns:
  - "engines/**/*.%<ext>s"

excluded_path: ".keela_excluded.yml"
baseline_path: ".keela_baseline.yml"

# Per-strategy configuration
strategies:
  methods:
    definition_paths:
      - app/helpers
      - app/models
      - lib/
```

Keela automatically loads `keela.yml` or `.keela.yml` from the current directory. Use `--config` to specify a different path.

### Customizing Definition Paths Per Strategy

By default, each strategy looks for definitions in specific directories (e.g., `methods` looks in `app/helpers` and `app/models`). You can customize this per-strategy:

```yaml
# keela.yml
strategies:
  methods:
    definition_paths:
      - app/helpers
      - app/models
      - lib/
      - ee/app/models
  scopes:
    definition_paths:
      - app/models
      - ee/app/models
```

This is useful when your project has code in non-standard locations (like `lib/` or enterprise edition directories) that you want Keela to check for unused definitions.

### Customizing Render Helpers Per Strategy

The `partials` strategy recognizes `render`, `render_to_string`, and `render_to_body` when detecting partial usage. If your project renders partials through custom helper methods that take a string path, register them under `render_helpers` so their partials are not reported as unused:

```yaml
# keela.yml
strategies:
  partials:
    render_helpers:
      - view_to_html_string
      - tabs_json
```

With the above, a call like `view_to_html_string("shared/notes/_note")` marks `shared/notes/note` as used.

Configured helpers are matched for **explicit paths only** (positional path strings, positional underscore paths, and `partial:`/`layout:` keys). They are deliberately not used for relative bareword resolution (`view_to_html_string("form")` is not resolved against the calling file's directory), since an arbitrary helper name is too ambiguous to safely resolve a bare name. Relative bareword resolution stays limited to `render`/`render_to_string`/`render_to_body`.

### Customizing Which Files to Scan

There are two approaches:

**1. Tweak the defaults** with `--include` and `--exclude` (or `include_patterns`/`exclude_patterns` in config):

```bash
# Add engines/ to the default app/, lib/, config/ directories
keela --include 'engines/**/*.rb'

# Exclude vendor files from scanning
keela --exclude 'vendor/**/*'
```

**2. Full control** with `directory_patterns` - replaces the defaults entirely:

```yaml
# keela.yml - scan ONLY these directories
directory_patterns:
  - "src/**/*.%<ext>s"
  - "custom/**/*.%<ext>s"
```

Use `directory_patterns` when you need complete control. Use `--include`/`--exclude` when you just want to tweak the defaults.

**Note:** Mixing both approaches raises a `ConfigurationError`. Choose one or the other.

**Available options:**

| Key | Description | Default |
|-----|-------------|---------|
| `directory_patterns` | Glob patterns for files to scan (replaces defaults) | `app/`, `lib/`, `config/` |
| `extensions` | File extensions to scan | `rb`, `haml`, `erb` |
| `include_patterns` | Additional patterns to scan (added to defaults) | `[]` |
| `exclude_patterns` | Patterns for files to exclude | `[]` |
| `excluded_path` | Path to YAML file of excluded items | `nil` |
| `baseline_path` | Path to baseline YAML file | `.keela_baseline.yml` |
| `required_directory` | Directory that must exist for scanning to proceed | `nil` |

## CI Integration

Keela is designed for CI pipelines. Add it to catch dead code before it merges:

```yaml
# .gitlab-ci.yml
unused_code:
  script:
    - bundle exec keela
  rules:
    - if: $CI_MERGE_REQUEST_IID
```

```yaml
# .github/workflows/ci.yml
- name: Check for unused code
  run: bundle exec keela
```

The workflow:

1. **Initial setup**: Run `keela --update-baseline` and commit `.keela_baseline.yml`
2. **CI runs**: `keela` compares against baseline, fails on new dead code
3. **After cleanup**: Run `keela --update-baseline` to update the baseline

### Structured Output Formats

Use `--format` for machine-readable output:

```bash
keela --format json --report   # JSON output
keela --format toon --report   # TOON output (token-efficient for LLMs)
```

#### JSON

```json
{
  "strategies": ["methods", "scopes"],
  "unused": {
    "methods": {
      "app/models/user.rb": ["unused_method", "old_helper"]
    },
    "scopes": {
      "app/models/post.rb": ["inactive"]
    }
  },
  "summary": {
    "total": 3,
    "by_strategy": {
      "methods": 2,
      "scopes": 1
    }
  }
}
```

#### TOON

[TOON (Token-Oriented Object Notation)](https://toonformat.dev/) is a compact format optimized for LLM prompts, using ~40-50% fewer tokens than JSON:

```
strategies[2]: methods,scopes
unused:
  methods:
    "app/models/user.rb"[2]: unused_method,old_helper
  scopes:
    "app/models/post.rb"[1]: inactive
summary:
  total: 3
  by_strategy:
    methods: 2
    scopes: 1
```

These formats are useful for integrating with other tools, generating reports, processing results programmatically, or including in LLM context windows.

## Exclusion File

Some code appears unused but is actually called dynamically. Exclude it using the **strategy-aware format** (recommended):

```yaml
# .keela/excluded.yml (strategy-aware format)
methods:
  app/models/user.rb:
    - legacy_method: "Called via metaprogramming"
    - callback_method: "Used as ActiveRecord callback"
  app/helpers/application_helper.rb:
    - helper_method: "Called from views dynamically"
scopes:
  app/models/user.rb:
    - active: "Called dynamically via send()"
```

This format mirrors the baseline file structure and allows you to exclude the same name in one strategy while flagging it in another. For example, if you have both `scope :active` and `def active` in the same file, you can exclude them independently.

### Legacy Flat Format

The flat format is still supported for backward compatibility:

```yaml
# .keela_excluded.yml (legacy flat format)
app/models/user.rb:
  - legacy_method: "Called via metaprogramming"
  - callback_method: "Used as ActiveRecord callback"
```

**Note:** With the flat format, an exclusion applies to ALL strategies. If you exclude `active`, both the method and scope named `active` will be excluded.

### Usage

```bash
keela --excluded .keela/excluded.yml
```

Or configure in `keela.yml`:

```yaml
excluded_path: ".keela/excluded.yml"
```

### Normalizing the Exclusion File

As the exclusion file grows, entries tend to land in whatever order they were added, which makes diffs noisy. Rewrite it in a sorted, canonical order with:

```bash
keela --normalize-exclusions
```

This sorts the strategy sections, the files within each section, and the entries within each file, then rewrites the file with a fixed header. It is reorder-only: no entry is removed, and every `name: reason` pair is preserved (use `--test-exclusions` to find stale entries). Running it twice produces identical output.

Freeform comments are not preserved: the rewrite regenerates a fixed header, so any hand-written comments in the file are dropped.

## Ruby API

```ruby
require 'keela'

# Configure Keela
Keela.configure do |config|
  config.extensions = %w[rb haml erb]
  config.directory_patterns = %w[
    app/**/*.%<ext>s
    lib/**/*.%<ext>s
  ]
  config.include_patterns = %w[engines/**/*.%<ext>s]
  config.exclude_patterns = %w[vendor/**/* tmp/**/*]
  config.excluded_path = '.keela_excluded.yml'
  config.baseline_path = '.keela_baseline.yml'
end

# Run a scan
strategy = Keela::Strategies::Methods.new
scanner = Keela::Scanner.new(strategy: strategy)
success = scanner.run

# Access results
scanner.unused_collection  # Hash of file => [unused_names]
scanner.new_unused         # Items not in baseline
scanner.removed            # Items in baseline but no longer unused
```

## Custom Strategies

Detect other patterns by creating your own strategy:

```ruby
class CallbackStrategy < Keela::Strategy
  def name
    "callbacks"
  end

  def default_definition_file_pattern
    %r{app/models}
  end

  def extract_definition(line)
    # Match: before_save :do_something
    line =~ /(?:before|after|around)_\w+\s+:(\w+)/ ? Regexp.last_match(1) : nil
  end

  def usage_regex(name)
    /def #{Regexp.quote(name)}\b/
  end
end

scanner = Keela::Scanner.new(strategy: CallbackStrategy.new)
scanner.run(force_report: true)
```

These are the methods a strategy can implement. They are the public API and follow semantic versioning:

| Method | Required | Purpose |
|--------|----------|---------|
| `name` | Yes | Strategy name, used for `--type`, config, and the baseline |
| `default_definition_file_pattern` | Yes | Regexp for files that may hold definitions. Implement this, not `definition_file_pattern`, so `definition_paths` in the config can still override it |
| `extract_definition(line)` | Yes | The name (or array of names) defined on a line, or `nil` |
| `usage_regex(name)` | Yes | Regexp that matches a use of `name` anywhere in the source |
| `skip_comments?` | No | Whether lines starting with `#` are skipped when finding definitions. Defaults to `true` |
| `extract_definitions_from_file(path, lines)` | No | Definitions from a whole file, as `[{ name:, file: }]`, for definitions that aren't line-based (YAML keys, file names). Return `nil` to use `extract_definition` |
| `additional_used_names(source_files)` | No | A `Set` of names used in ways a regexp can't express. `source_files` is `{ path => [lines] }` |
| `detects_all_usage?` | No | Return `true` when `additional_used_names` finds every use, so the per-name `usage_regex` scan is skipped. Defaults to `false` |

Other methods on `Keela::Strategy` (`used?`, `known_used?`, `prepare`) are performance hooks used by the built-in strategies. They are internal and may change in any release.

## About the Name

Keela was a famous English Springer Spaniel known as the "CSI dog." She could detect microscopic traces of blood that other forensic methods missed, helping solve cases that had gone cold for decades. Her nose was so sensitive she found evidence that luminol and DNA testing couldn't.

Like her namesake, this gem finds the dead code that `grep` and your IDE missed.

*Good girl, Keela.* 🦴

## Changelog

See [CHANGELOG.md](CHANGELOG.md) for a list of notable changes to each release.

## License

MIT License. See [LICENSE.txt](LICENSE.txt).
