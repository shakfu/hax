# Changelog

Notable user-facing changes, newest first. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/); versions follow
[Semantic Versioning](https://semver.org/). Each release's section becomes its GitHub release
notes (see [docs/releasing.md](docs/releasing.md)).

## [Unreleased]

### Added

- Subagent limits: `subagent.max_depth` replaces the fixed nesting cap, and `subagent.max_agents`,
  `subagent.max_tokens`, and `subagent.max_cost` bound everything a run delegates, across every
  generation. A subagent that spends the budget gets one tool-free request to give its final
  answer, so the parent receives what it found instead of nothing, then stops and stays
  resumable; later subagents refuse to start. Depth alone could not bound fan-out: 32
  concurrent tasks per process allowed over a thousand nested agents. See
  [docs/usage.md](docs/usage.md#background-tasks-and-delegation).
- `hax --acp` serves the Agent Client Protocol, version 1, on stdin and stdout, so an editor
  such as Zed can drive hax as an agent. It streams replies and tool calls, asks the client before
  each `bash`, `edit`, or `write` call, stops on the client's cancel, and reopens recorded sessions.
  It is a separate frontend over the same agent loop, tools, and session files, so the REPL and
  `-p` are unchanged; a wrapper that translated `--json` output could not take part in permission
  requests or cancellation. See [docs/usage.md](docs/usage.md#acp-mode).
- An ACP client can define its own tools in `_meta.hax.tools`, and the model calls them through a
  `_hax/tool_call` request to the client. A tool with a built-in's name replaces it. A host in any
  language can now give the model tools backed by its own state without linking `libhax`. The
  standard ACP route, MCP servers, would need an MCP client in hax. The tool and result shapes
  follow MCP's, so one could reuse them later. [examples/acp_host.cpp](examples/acp_host.cpp) is
  a minimal C++ host. See [docs/usage.md](docs/usage.md#acp-mode).

  A call the client leaves unanswered for `acp.tool_timeout` (default 10 minutes) fails, and the
  model is told why; while hax waits, the client's other requests queue behind it. An answer
  whose id is the right number of the wrong type, or null on an error, is taken with a warning
  on stderr, and any other mismatch is dropped with one, so a client's id bug shows up instead of
  hanging the call. A line hax cannot parse, or an answer with neither `result` nor `error`,
  fails the waiting call at once. When hax gives up on
  a call the client received, it sends `_hax/tool_call_abandoned`, so the client can stop the
  work. The client's text is truncated at `tool_output_cap`, like hax's own tools. hax keeps
  reading the client's messages while its own output waits to be read, so a client that falls
  behind reading can no longer deadlock against it.
- hax's headers declare C linkage under C++, so a C++ host includes them directly instead of
  wrapping them in `extern "C"`. See [docs/embedding.md](docs/embedding.md#c-hosts).
- `bindings/python/hermetic.py` withdraws hax's ambient context from an embedded agent.
  `Agent(system_prompt=...)` replaces only the base prompt, so a worker still carried the
  Environment section, the skills listing and any `AGENTS.md` above the working directory, and
  still held `read`/`edit`/`write`/`bash` -- a worker handed one document could reach the rest of
  the filesystem, and the same script produced different prompts in different directories.
  `confine()` sets the five config keys that drop the appended sections; `seal()` shadows each
  remaining built-in with an argumentless stub that refuses, replacing its advertised definition
  rather than showing the model a working tool it cannot use. The multi-agent examples call both.
- Four multi-agent examples for the Python binding, each against a live provider:
  `example_fanout.py` maps one agent per document and reduces their findings with a further
  agent; `example_supervisor.py` makes delegation a tool, so specialist agents run inside the
  supervisor's turn and keep their conversations between delegations; `example_judge.py` puts one
  question to several providers at once and has a further model rank the answers blind;
  `example_shared_state.py` runs concurrent agents against one in-memory queue with claiming and
  ownership enforced by the host rather than the prompt. See
  [bindings/python/README.md](bindings/python/README.md).
- `bindings/python/example_async.py` drives several agents concurrently from asyncio and cancels
  one of them mid-turn. No async API was needed: `send()` releases the GIL, so a thread executor
  gives real concurrency, and `Agent.cancel()` maps onto task cancellation. The binding README
  documents the pattern.
- Cancellation can be scoped to one agent. `agent_loop_params.cancel` and `tool_run_ctx.cancel`
  select which `struct cancel_state` a run and its tools watch, and a NULL keeps the process-wide
  flags the terminal watcher and signal handlers write. `hax.Agent.cancel()` now stops only the
  agent it was called on, where it previously stopped whichever turns noticed first and could
  swallow a sibling's pending cancel.
- The Python binding can hold several `hax.Agent`s at once, and run their turns concurrently on
  separate threads. `hax_init()` is refcounted behind them, so it is one initialization per
  process rather than one agent; constructing a second `Agent` used to raise. Configuration stays
  process-wide, so each agent copies its provider and model as it is built and `cancel()` remains
  process-wide. See [bindings/python/README.md](bindings/python/README.md).
- In a [herdr](https://herdr.dev) pane, the REPL reports `working` and `idle` to herdr, plus the
  command that resumes the conversation, so herdr reopens it after a restart. See
  [docs/usage.md](docs/usage.md#running-inside-herdr).

### Changed

- `hax PROMPT...` without `-p` now starts the REPL and submits the joined words as its first
  message, also after `-c`/`--resume`; it previously exited with an error. A first word that is
  not a preset is therefore a prompt, no longer a "not a preset" error.
- The Python binding follows v0.7.0's compaction: `send()` compacts before the prompt when the
  context nears the window, and recovers a request rejected as too large. A cancel during that
  compaction raises `HaxCancelled` with the prompt unsent. The loop hooks now take
  `enum agent_signal`, so `HAX_ABI_VERSION` is 2 and an extension built against 1 refuses to load.
- `struct tool_param` gains `item_params` and `n_item_params` from v0.8.0, so a host tool can take an
  array of objects without `schema_json`. A C or C++ host that initializes the struct by position
  must add them or name its fields. `HAX_ABI_VERSION` is 4.
- `make install` installs into `~/.local` instead of `/usr/local`, so it needs no sudo. Set
  `PREFIX` to install elsewhere.
- The wheel is now installable on a machine other than the one that built it. It previously
  linked the packager's own jansson by absolute path -- `/opt/homebrew/opt/jansson/...` -- and
  loaded nowhere else, and on macOS it was tagged for the OS version of the build machine rather
  than a floor. The wheel build now compiles jansson from `subprojects/jansson.wrap` and links it
  statically, leaving `libhax`, the extension, and the bundled `hax` binary dependent only on
  system libraries, and targets macOS 11. Ordinary builds are unchanged and still use the system
  jansson; only `make wheel` forces the fallback. Building the dependency is what makes the macOS
  target honest: package-manager builds carry the build machine's minimum-OS metadata, so a wheel
  reusing them cannot truthfully claim to support anything older.
- Cancellation state moved from the terminal's interrupt watcher into `system/cancel`, so the tool
  layer and an embedder can request and observe cancellation without a terminal.
- [docs/embedding.md](docs/embedding.md) now states what a `tool_call` hook owes for a call the
  loop declined to dispatch: the marker text and the `origin` that go with the requested action,
  rather than whatever the host invents.

### Fixed

- `libhax` hosts can now build and run several `agent_session`s concurrently under one
  `hax_init()`. Two sessions initializing at once previously double-freed the shared provider
  selection that child processes inherit; that selection is now owned per session and reaches the
  bash tool through the tool run context. Idle-sleep inhibition is serialized as well. See
  [docs/embedding.md](docs/embedding.md).
- Concurrent `libhax` sessions can now run background bash tasks. Two sessions polling the shared
  task registry could both reap one finished task, double-freeing its output reader and closing
  its descriptor twice; each session also took the other's completion notes. The registry and
  the temporary-file store are now locked, and each session sees only the tasks it started.
- `system/browser` no longer fails intermittently during a parallel test run. It waited a fixed
  300 polls for the detached opener to record its URL, which is 3.6 seconds -- less than the
  detached grandchild plus three execs can take while the rest of the suite is spawning. The wait
  is now bounded on the clock.
- `catalog_fetch` and `transport/oauth` no longer fail intermittently in a parallel test run.
  `catalog_fetch` waited 300 polls (3 s) for a fetch that can take longer under load; its waits
  are now 10 s on the clock. The oauth IPv6-conflict check squats `[::1]` on a port whose
  `127.0.0.1` side another test can bind first; it now moves to a fresh port when that happens.
- Host tools registered through the Python binding's `@agent.tool` are now advertised to the
  provider, not only dispatched. Previously the decorator recorded a function to run when a call
  arrived but never told the model the tool existed, so a live model could call one only when the
  name matched a built-in it already knew; a tool with a new name was unreachable. Definitions are
  derived from the signature — annotations pick JSON types, a default makes a parameter optional,
  the docstring's first paragraph is the description — and `agent.tools` reports the advertised
  list. A `**kwargs` function still shadows a built-in's dispatch without altering its published
  arguments. A host tool's return value is truncated at `tool_output_cap`, like hax's own tools.
  See [bindings/python/README.md](bindings/python/README.md).
- `hax_embed.h` and `AGENTS.md` no longer claim one embedded agent per process; several
  `agent_session`s run under one `hax_init()`, as [docs/embedding.md](docs/embedding.md) says.

## [0.8.0] - 2026-12-22

### Added

- `hax -p` accepts piped input alongside a prompt, as in `gh pr diff 123 | hax -p "any issues?"`.
- `hax --usage` prints account usage without starting the REPL, for every provider you have
  credentials for that reports it. Add `--provider` or `--preset` to check just one.
- `hax --md [FILE]` shows Markdown formatted on a terminal, with long documents in your pager, and
  passes it through unchanged when piped. `--md=always` formats piped output too.
- `/effort` works with llama.cpp: it offers the reasoning levels the model supports, and `none` if
  thinking can be turned off. Levels need a recent `llama-server`. For other servers that control
  thinking through the chat template, such as SGLang, set `reasoning_format` to `chat-template`.
- Terminals that support program status (OSC 7501) can show whether hax is working, waiting for
  you, done, or failed, and mark the tab that needs you. Set `program_status` to `off` to disable.

### Changed

- The `edit` tool can make several changes to a file in one call. Models, GPT especially, finish
  edits in fewer turns and rely less on Python scripts, so you see diffs instead.
- Markdown is easier to read: links are less cluttered and clickable in terminals that support it,
  file links show as `path:line`, long headings and quotes wrap cleanly, and dividers are a short
  rule.
- `hax -p` formats its answer as Markdown on a terminal. Piped or redirected output is unchanged.
- The default system prompt is shorter. It no longer asks for a build and test run after every
  change, leaving that to the task and your project's guidance, and it steers models away from
  chaining unrelated shell commands, so each step is easier to follow.
- The bell rings only if you switched away from the terminal, and is now used by default on all
  terminals as the notification mechanism. Set `notify` to `bel` to ring every time, or to `osc9`
  for desktop notifications, now with a preview of the answer.
- An effort the model doesn't offer becomes the nearest level in the direction it leans (`xhigh`
  prefers `max` to `high`) and no longer falls to `none`, which turned reasoning off.
- Resuming a conversation shows it right away instead of pausing to fetch model details. When hax
  does need to wait for them, it shows a spinner that Esc cancels.
- The `bash` and `read` tools keep up to 4 KiB of each line instead of 500 bytes, so long paragraphs
  reach the model whole, including answers from subagents.
- `hax -p` prints its session id immediately, on its own line below the banner, so a program running
  hax in the background can pick it up right away.
- llama.cpp models split into several files show without the `-00001-of-00002` suffix.

### Fixed

- Recent GPT models now cache the system prompt on `codex`, `openai`, and the OpenCode providers, so
  turns cost less and use less of your subscription limits. For a custom Responses provider in
  front of OpenAI, set `system_message` to `developer`. Cost estimates for OpenAI models now include
  the higher price of cache writes.
- Compaction recovers when a reply fills the context window, as on a local server with a small
  context, instead of failing with "response incomplete: length".
- A single Esc cancels a wait such as fetching models, usage, or model details, or a Codex
  login step. It took two presses, and the first showed nothing.
- Esc takes effect immediately on a response that has not started streaming, instead of after up
  to a second, and hax no longer takes up to a second to exit while model details or the model
  catalog are still being fetched.
- Shift-Enter inserts a newline in more terminals, such as foot and Rex.
- Markdown with backslash escapes or stray `*` and `_` characters is no longer garbled. Long links
  and URLs wrap without odd gaps, and wide tables no longer show stray colons for empty cells.
- Errors say more: Codex failures in the middle of a reply show the server's message, and `/usage`
  on `opencode-go` says when the API key has no Go subscription.

## [0.7.0] - 2026-11-12

### Added

- Man pages for offline reference: `man hax` for usage, plus `hax-config(5)`, `hax-sessions(5)`,
  and `hax-providers(7)`. Packages and source builds install them; the prebuilt binaries do not.

### Changed

- A persistent, live-updating area below the conversation keeps the spinner, elapsed time, and
  status visible while hax works, even as answers stream and tools run. Pause requests show up
  immediately, and activity labels change without flickering.
- Compaction can now recover conversations that already exceed the context limit. Both `/compact`
  and automatic compaction can summarize a shortened copy, sacrificing older detail first when
  the full conversation will not fit. With automatic compaction enabled, hax tries to recover from
  context-overflow errors and continue, even when the server's context size is unknown.
- Automatic compaction accounts for new tool output and your next message, and leaves room for
  the summary on small context windows. It runs only when the conversation continues, avoiding
  unnecessary summaries after a finished reply. Repeated failures suspend automatic compaction
  instead of retrying indefinitely; one-shot runs now report failures on stderr.
- Esc lets a compaction whose summary has started finish before pausing; a second Esc cancels it.
  If compaction ran for a message you just sent, pausing returns that message to the prompt unsent.
  In one-shot mode, SIGUSR1 likewise lets compaction finish, or pauses immediately if the model
  has not started answering.
- Prompt polish: slash-command hints wait until you pause typing, pasted or edited prompts no
  longer leave empty rows from surrounding whitespace, and quitting removes the empty prompt.
  Prompt indentation is preserved; whitespace-only input is treated as empty.
- `/provider` and its completion offer `openai-compatible` and `anthropic-compatible` only once
  their base URL is configured.
- Subagent guidance now always explains `--preset <name>`, so the model need not discover how to
  use a preset you request by name, even when none of your presets has a description.
- The llama.cpp provider now defaults to port 9931, matching `llama-server` since v0.7.0.
  For an older server, set `HAX_LLAMACPP_PORT=8080` or `providers.llamacpp.port`.

## [0.6.1] - 2026-10-15

### Added

- Releases now include a prebuilt macOS binary for Apple Silicon. It needs only libraries that
  ship with macOS, so it runs without Homebrew.

### Changed

- The prebuilt Linux binaries are a quarter of their former size, about 2 MB, by bundling a
  libcurl built with only what hax needs.

### Fixed

- OpenAI and Codex models no longer have to fill in every optional tool parameter. GPT-6 models
  could hang or run unrequested commands, and had to set a bash timeout on every call, often far
  above the two-minute default after which long commands move to the background.
- The prebuilt Linux binaries connect over HTTPS on openSUSE and other distributions that keep
  their CA bundle somewhere other than `/etc/ssl/certs/ca-certificates.crt`, instead of failing
  every request with "Problem with the SSL CA cert".

## [0.6.0] - 2026-10-09

### Added

- DeepSeek provider (`deepseek`): set `DEEPSEEK_API_KEY`; `/usage` shows the account balance. See
  [docs/providers.md](docs/providers.md#deepseek) for pricing and privacy caveats.
- Shell-like Tab completion for `/` commands and their arguments, including model ids and config
  keys and values. Press Tab again to list matches; a dim hint shows the next argument.
- `/provider <id>`, `/model <id>`, and `/effort <level>` switch directly without a picker.
  `/model <id>` also works when the provider cannot list models; `/provider <id>` uses its default
  model, or leaves it unset until you choose one.
- Preset shorthand: `hax review` means `hax --preset review`; it also works with `-p`.
- Built-in pickers support Ctrl-J/Ctrl-K to move the selection and Ctrl-W or Alt-Backspace to
  delete a query word, matching fzf.
- `reasoning_required` provider setting for Chat Completions proxies that require a reasoning
  field even when empty; `auto` follows the model catalog.

### Changed

- One-shot runs are now unlimited by default, rather than stopping after 100 model round-trips.
  `max_turns` defaults to `0` in both modes; `auto` is no longer accepted. Set a positive number
  to keep a limit.
- Custom providers must now set `catalog_id` explicitly (for example `"catalog_id": "groq"`)
  to retain models.dev pricing and context metadata. Local servers and proxies without one never
  trigger a catalog download. See [docs/providers.md](docs/providers.md#custom-providers).
- `HAX_REASONING_ROUNDTRIP` is renamed `HAX_OPENAI_REASONING_ROUNDTRIP` for consistency with the
  other `openai-compatible` environment variables; the old name is no longer read.
- `/session` totals survive resume and include undone user turns and retried requests. The report
  shows tokens per model, undone turns, and inherited fork context separately from the fork's own
  usage. Resume also restores the last user turn's stats line.
- Session files are append-only: `/undo` records the cut instead of truncating the file. Scripts
  reading sessions should handle the new records described in [docs/sessions.md](docs/sessions.md).
- Prompt history (Up, Ctrl-R) is now scoped to the working directory, beside its session files.
  The old global `~/.local/state/hax/history` is no longer read; prompts from other projects no
  longer appear in recall.
- Chat Completions providers replay reasoning by default in the field the server streamed,
  preserving thinking models' earlier reasoning on custom and local servers, including Ollama.
  `reasoning_roundtrip` accepts `auto`, `off`, or a field name; `on` now means `auto`, not always
  `reasoning_content`.
- `/model` and `/effort` briefly wait for catalog refreshes to show pricing and context metadata
  on a cold cache. Model listings and catalog downloads now use compression.
- The "enter to continue" hint appears inside the prompt after a pause or interruption;
  continuing no longer leaves an empty prompt row.
- Tool headers wrap long arguments instead of dropping them. Collapsed rows preserve suffixes
  such as line ranges and identify `task_wait` targets on resume.
- Collapsed bash previews cover read-only git commands (`log`, `show`, `diff`, `status`, `blame`)
  and tolerate separators such as `echo ---` between searches.
- Model guidance favors native tools for ordinary file operations and reserves backgrounding for
  useful concurrent work rather than an immediate wait.

### Fixed

- DeepSeek models on OpenCode Go and Zen no longer fail mid-task with missing `reasoning_content`.
  Models whose catalog entry names a reasoning field now receive it even when empty.
- Multi-line YAML skill descriptions, including `>` and `|` block scalars, are read in full
  instead of being dropped or cut off.
- Background task completion notes distinguish "output pending" from "nothing to collect";
  `task_wait` on a collected task returns its final status instead of `no such task`.
- Quitting or switching conversations no longer adds a shutdown delay for each running background
  task. Fast turns no longer wait half a second for the keep-awake helper, and bash commands
  cancelled just after launch respond to SIGTERM without waiting for SIGKILL.
- Credential updates preserve `auth.json` symlinks and no longer lose concurrent changes made
  through different links to the same file.
- Theme colors are more legible, especially quiet text in `light` and the `rose` tint in `dark`.

## [0.5.0] - 2026-09-04

### Added

- `hax --json` (implies `-p`) streams new conversation records as JSONL, followed by a `result`
  record with the outcome, final text, cost, and session id. Plain `-p` output is unchanged, and
  the session-file schema is now a supported read surface. See [docs/sessions.md](docs/sessions.md).
- A resumed one-shot run no longer requires a prompt: `hax --resume=ID -p` (or `--json`)
  continues from where the conversation stopped.
- Codex `/login` now offers a local-browser OAuth flow for organizations that block device login;
  the device flow remains available for ssh sessions. See [docs/providers.md](docs/providers.md#codex).
- Provider blocks accept `metadata_api` to select the `/models` protocol independently of the
  request protocol. All user-facing providers now also honor per-provider `sort_models` and
  `catalog_id` settings. See [docs/providers.md](docs/providers.md#custom-providers).
- `extra_headers` can override or remove provider defaults and interpolate the stable
  `{session_id}` for gateways that route or cache by conversation. See
  [docs/providers.md](docs/providers.md#request-passthrough).

### Changed

- Anthropic-protocol models on OpenCode Zen/Go and `anthropic-compatible` endpoints now use prompt
  caching and choose adaptive or budget thinking from model metadata, as first-party Anthropic now
  does. `thinking_mode` adds `auto` (the default) and `prefer-adaptive`.
- One-shot runs stop cleanly on signals: SIGINT or SIGTERM interrupts the run with status 130,
  while SIGUSR1 pauses at the next turn boundary. Completed work remains resumable, `--json`
  emits a final result when possible, and a second signal still kills immediately. See
  [docs/usage.md](docs/usage.md#cli-modes).
- `max_turns` now bounds one-shot runs as well as interactive turns. Its default is `auto`:
  unlimited interactively and 100 in one-shot mode.
- Token counts and their `k`/`m` config suffixes now use decimal units; byte sizes remain
  1024-based. For example, `context_limit: "272k"` means 272000 tokens.
- `catalog.models` overrides now take precedence over live provider metadata and may be scoped by
  runtime provider id. This allows codex context overrides without changing OpenAI metadata; the
  model picker shows both the served window and its reported ceiling. See
  [docs/providers.md](docs/providers.md#codex).
- Skill discovery now searches `.agents/skills` from the current directory to the repository root,
  then `~/.config/hax/skills` and `~/.agents/skills`; the nearest same-named skill wins. See
  [docs/usage.md](docs/usage.md#project-instructions-and-context).
- Provider routing and prompt-cache keys now remain stable for a conversation across restarts.
  OpenRouter sends this id as `x-session-id`, and `/new` starts with a fresh id.
- The first-party `openai`, `anthropic`, and `openrouter` providers pin their protocol along
  with their endpoint: `providers.<id>.api` now warns instead of switching the wire. Use
  `model_apis` for per-model protocols, or a custom provider.
- The `providers.openrouter.title` and `providers.openrouter.referer` settings and their
  `HAX_OPENROUTER_*` aliases are gone; override or remove the attribution headers through
  `providers.openrouter.extra_headers`. See [docs/providers.md](docs/providers.md#openrouter).

### Fixed

- OpenCode Zen and Go now send the required `x-opencode-session` header; requests without it may
  fail starting 2026-09-06.
- Chat Completions streams now retry upstream failures signaled through `error` or `network_error`
  finish reasons and report an error after retries, instead of returning an empty success.
- Interactively resumed interrupted conversations now show the resume hint and accept empty Enter
  to continue.
- OpenCode Go usage-window limits now surface immediately instead of triggering futile retries.
- The retry indicator shows the active attempt after backoff instead of remaining at
  "retrying in 1s" while the request is in flight.

## [0.4.0] - 2026-08-22

### Added

- OpenCode Zen and Go providers (`opencode-zen`, `opencode-go`): set `OPENCODE_API_KEY`, choose a
  model, and hax selects the API it needs. `/usage` shows OpenCode Go's subscription limits. See
  [docs/providers.md](docs/providers.md#opencode-zen-and-go).
- `/login` signs in to ChatGPT for the codex provider and keeps the token refreshed, so the codex
  CLI is no longer required. Existing codex CLI credentials remain a read-only fallback. See
  [docs/providers.md](docs/providers.md#codex).
- llama.cpp multi-model router support: `/model` shows the server catalog and load state, selecting
  an idle model warms it in the background, and hax never loads a model you did not select.
- Custom gateways can route different models through their required APIs. Provider blocks also
  accept `extra_body` and `extra_headers` for documented gateway features such as routing rules,
  service tiers, and additional credentials. See
  [docs/providers.md](docs/providers.md#custom-providers).
- The transcript records the provider, model, and reasoning effort used for each turn, plus a
  different model or OpenRouter endpoint reported by the response.
- FreeBSD and OpenBSD can now build from source, and Arch Linux users can install the `hax` AUR
  package. Stable releases update both the AUR package and Homebrew tap automatically.

### Changed

- **Breaking:** provider settings now belong to `providers.<id>` blocks and no longer leak between
  endpoints. Several keys and environment variables changed scope; users with advanced provider
  configuration should revisit [docs/providers.md](docs/providers.md) and
  [docs/configuration.md](docs/configuration.md#provider-settings). llama.cpp settings now live under
  the dot-free `providers.llamacpp` config block; the user-facing `llama.cpp` selection remains
  accepted. Auto-selection tries the built-in providers before compatible and custom providers.
- `/model` now uses a version-aware order by default: model families stay together and newer
  versions appear first. Set `sort_models` to `off` to preserve server order.
- Only presets with a `description` are offered to the model as subagent roles. Favorite-only
  presets remain user shortcuts instead of inviting unrequested delegation based on a name alone.
- `/provider` shows human-readable display names while keeping the selectable id visible. Unknown
  or inapplicable provider settings now warn instead of being silently ignored, and `/config` keeps
  provider settings out of its general picker.
- Reasoning effort now applies to Anthropic-compatible models on custom gateways unless an explicit
  `thinking_mode` overrides it.
- Config updates made by hax preserve JSON numbers and booleans instead of rewriting them as
  strings.

### Fixed

- Interrupted and failed responses no longer carry unfinished reasoning into the next request. An
  interrupt before any answer text or tool call leaves the conversation unchanged, while a stream
  that ends unexpectedly is retried automatically from a clean attempt.
- Reasoning now continues correctly across turns for affected Kimi, GLM, DeepSeek, and MiniMax
  models on OpenCode, and OpenAI, Gemini, Kimi, and MiniMax models on OpenRouter.
- Completed tool calls whose arguments arrive all at once, including Grok on OpenCode Go, no longer
  run with empty arguments.
- Markdown headings, multi-part reasoning summaries, wrapped styling, and consecutive reasoning
  blocks render consistently in both the live and history views.
- Transcript, history, editor, and file-picker views preserve non-ASCII text and no longer expose
  terminal escape sequences when used with a plain pager or without a configured locale.
- HTTP traces redact credentials found in request and error bodies, including values loaded from
  environment variables for provider headers.
- Keyless custom providers with a configured URL are selectable even when they do not expose a
  model-list endpoint.
- Custom prompt caching defaults to the same 1h TTL as built-in providers; invalid `cache_ttl`
  values now warn and fall back safely.
- Release-tarball builds no longer pick up the version of an unrelated enclosing Git repository.

## [0.3.0] - 2026-08-12

### Added

- Installable via the `oleksandrchekhovskyi/hax` Homebrew tap. Each stable release points the
  formula at the published source tarball automatically.
- `make install` and `make symlink` complete the from-source flow. `scripts/install_deps.sh`
  now defaults to the full desktop set (build deps plus `fzf`), takes `ci` for the bare set, and
  supports Fedora/RHEL and openSUSE.
- `/session` shows the resolved context window before any request has reported usage
  (`? / 256k`), so the limit is visible up front.

### Changed

- The `task_kill` tool is merged into `task_wait`: a `kill` argument stops the background task
  and returns its final output in the same call — immediately, or after `timeout_seconds` to
  give the task a last window to finish on its own. Stopping a task and collecting its output
  no longer takes two model round trips.
- Compiled-in default model names are gone. Defaults now come only from live state (llama.cpp
  server discovery, or the model Codex mirrors from `~/.codex/config.toml`), so shipped
  binaries no longer park first-time users on a stale or expensive tier. Without a default,
  pick one with `/model` or `--model`.
- An unset `$VISUAL`/`$EDITOR` falls back to the first of `editor`/`nano`/`vim`/`vi` on
  `PATH`, and an unset `$PAGER` to `less -R` or `more`, instead of assuming `vi` and `less`.
  A configured value that does not resolve is reported as an error rather than failing at
  spawn.
- `--help` wraps at the terminal width the same way `/help` does, so it no longer overflows
  narrow terminals.

### Fixed

- `/new` and `/resume` now stop running background tasks and record each task's final state in
  the conversation being left, as quitting always did. Completed work no longer announces
  itself into a conversation that never started it, and task ids restart at `t1` with each
  fresh conversation.
- The parked "working..." spinner no longer blinks off and on around every silent tool call
  (reads, quiet bash). Erase, cluster text, and repark now land as one frame.

## [0.2.0] - 2026-08-08

### Added

- Releases now include fully static Linux binaries for x86_64 and aarch64 with a `SHA256SUMS`
  file. Each tarball contains the binary as `hax`, ready to extract into `PATH`; it runs on any
  distribution with no dependencies.
- The system TLS certificate store is located automatically (override with the standard
  `CURL_CA_BUNDLE`, `SSL_CERT_FILE`, or `SSL_CERT_DIR` environment variable), so HTTPS works
  even when the binary was built for a different distribution. Certificate errors on systems
  with no CA store now say how to fix them.

### Changed

- Unified diffs for write/edit results are computed by an in-tree diff implementation instead
  of shelling out to `diff`, so `diffutils` is no longer a runtime dependency and the write and
  edit tools work on minimal systems where `diff` is absent.

## [0.1.0] - 2026-08-07

Initial public release.
