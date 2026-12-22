# Usage

Run hax from the directory you want it to work in. Sessions, project instructions, file completion,
and the environment shown to the model are all based on the current directory.

## Workflow

1. Start `hax` in the repository and choose a provider/model with `/provider` if needed.
2. State the goal, constraints, and how the result should be verified. Mention relevant files with
   `@path` rather than pasting large files into the prompt.
3. Let hax inspect the project before prescribing an implementation. Put durable build, test,
   formatting, and safety rules in `AGENTS.md`.
4. Press Esc once when you want to pause after the current step and steer. Use Esc twice only when
   the current model request or command must stop immediately.
5. Review the diff and validation results before accepting the work. Outside ACP mode, hax has no
   per-command approval prompts. It is not a security boundary; use OS-level isolation for
   untrusted work.

## Options

Without `-p`, hax starts the interactive REPL. A positional PROMPT, its words joined with spaces,
is submitted as the first message, as if typed; stdin is not read for it. After `-c` or `--resume`,
it becomes the next message of the resumed conversation. A first word that names a preset selects
that preset and is not part of the prompt.

```sh
hax                              # interactive
hax "fix the failing test"       # interactive, with a first prompt
hax -p "fix the failing test"    # one-shot
printf "explain x" | hax -p      # one-shot prompt from stdin
git diff | hax -p "review"       # one-shot prompt with piped context
hax -c                           # continue the latest session here
hax --resume                     # pick a session for this directory
hax --resume=ID -p "continue"    # resume non-interactively
hax --usage                      # account usage across providers
```

| Option | Purpose |
| --- | --- |
| `-p`, `--print` | Run to completion and print the final assistant message to stdout. |
| `--json` | One-shot (implies `-p`) with stdout as JSON-line conversation records, closed by a `result` record. |
| `--acp` | Serve the Agent Client Protocol on stdin and stdout for an editor or other client. |
| `-c`, `--continue` | Resume the newest session for the current directory. |
| `--resume[=ID]` | Pick a session, or resume an id/unique prefix. The id form works with `-p`; without a prompt it continues the run. A prompt becomes the next message. |
| `--no-session` | Do not record this run or add its prompts to persistent recall. |
| `--raw` | Send only the prompt: no system/context sections and no tools. |
| `--bare` | Keep the base prompt, environment, and tools, but omit project/delegation context. |
| `--provider=NAME` | Select a provider for this run. |
| `--model=ID` | Select a model for this run. |
| `--effort=LEVEL` | Select reasoning effort for this run. |
| `--preset=NAME` | Apply a named preset; explicit provider/model/effort flags still win. `hax NAME` is a shortcut for it. |
| `--usage` | Print account usage, as `/usage` does, and exit. Reports on the provider `--provider` or `--preset` selects, or else on every provider that reports usage and has credentials. |
| `--md[=WHEN] [FILE]` | Print a Markdown file, or piped stdin, and exit: formatted on a terminal as in the REPL, with long documents paged; unchanged when piped or redirected. `--md=always` formats it wherever it goes, as for `less -R`. |
| `-h`, `--help` | Show current CLI help. |
| `-v`, `--version` | Show the version. |

A picker needs a terminal, so use `--resume=ID` rather than bare `--resume` with `-p`. `--raw` and
`--bare` still record the conversation; combine either with `--no-session` for a disposable run.

### One-shot mode

In one-shot mode, positional arguments are joined with spaces. Input piped or redirected into hax is
added after them as context; with no arguments, that input is the prompt itself. hax reads that
input until it ends, so redirect from `/dev/null` when hax should not read stdin, such as inside a
`while read` loop or when started by a program that leaves stdin open.

```sh
gh pr diff 123 | hax -p "any issues with these changes?"
hax -p "summarize the failures" <build.log
```

The final answer goes to stdout; the provider banner, usage stats, errors, and resume hint go to
stderr. This makes `hax -p` safe to pipe without losing diagnostics:

```sh
answer=$(hax -p "summarize the public API")
hax -p "produce JSON only" >result.json 2>run.log
```

On a terminal, the answer is shown as formatted Markdown, as in the REPL. Piped or redirected, it
is the model's text without formatting.

For orchestrators and scripts that want to observe a run as it happens — turns, tool calls,
cost — `--json` (which implies `-p`) turns stdout into a JSONL event stream: the run's session
records live as they are appended, closed by a `result` record with the outcome, final text,
usage, and the session id for a follow-up `--resume=ID -p`. The stderr banner and stats are
omitted; errors and warnings still go there. The records are described in
[sessions.md](./sessions.md).

```sh
hax --json "fix the failing test" |
    jq 'select(.kind == "tool_call" or .type == "result")'
```

A one-shot run is unlimited by default; set `max_turns` to abort after that many provider
round-trips.

A one-shot run responds to signals the way the REPL responds to Esc: SIGUSR1 pauses cleanly after
the current step, or at once if the model has not started answering (outcome `paused`), and SIGINT
(Ctrl-C) or SIGTERM interrupts at once, saving completed work (outcome `interrupted`, exit status
130); a second signal kills the process. The session stays resumable: `hax --resume=ID -p`
without a prompt continues where the run stopped, and a new prompt steers it instead.

### ACP mode

`hax --acp` serves the [Agent Client Protocol](https://agentclientprotocol.com/protocol/overview),
version 1, on stdin and stdout. An editor such as Zed, or any other ACP client, starts it as an agent
server and sends it prompts. stdout carries only protocol messages; banners, warnings, and errors go
to stderr. `--provider`, `--model`, `--effort`, `--preset`, `--raw`, `--bare`, and `--no-session`
apply as usual. `-p`, `--json`, `--continue`, `--resume`, and prompt words are refused. A message
line over 16 MiB is discarded with a parse error.

- Each new session starts a conversation in the directory the client names, and tools run there.
  The session id is the hax session id, so `hax --resume=ID` in that directory continues it in a
  terminal.
- The client can reopen a recorded session by its full id. hax replays its prompts, replies, and tool calls, then
  continues it. A cut-off reply replays without the `[interrupted]` marker the client never saw. The run's provider and model stay in effect; the session's recorded ones are not
  restored. With `--no-session`, nothing is recorded and reopening is not offered.
- Before each `bash`, `edit`, or `write` call, and each `task_wait` that kills, hax asks the
  client for permission. `read` and other waits run unasked. "Always allow" and "Always reject" cover that tool for the rest of the
  session. A rejected or cancelled request denies the call, and the model is told so.
- A cancel from the client stops the model request or command at once, like Esc pressed twice. The
  completed work is saved. Closing stdin cancels the running prompt and every queued one.
- A background task belongs to the session that started it. Only that session can wait on it or
  hear that it finished.
- Reply text, reasoning, and tool calls stream as they happen. A retried request sends only text
  the client does not have; a retry whose text differs or stops short is sent in full after a blank
  line. A reply cut off by a full context also gets a blank line before its retry. A reply
  cut off by an output limit ends with `max_tokens`, and a provider's refusal with `refusal`. After each prompt, hax reports
  context use and the session's total cost when the model's context window is known.
- MCP servers named by the client are ignored, with a warning on stderr.
- hax keeps reading the client's messages while its own output waits to be read, so a client
  writing to hax never blocks on it. Once about 1 MiB of output is unread, the running prompt
  pauses until the client reads again. Warnings go to stderr: a client that captures stderr must
  read it too, or let hax inherit it, since a full stderr pipe stops hax.
- The client can define tools of its own, as described below.

A client defines tools by listing them in `_meta.hax.tools` on the request that opens or reopens
a session. Each entry takes MCP's tool shape: a `name` of up to 64 letters, digits, `_` or `-`; an
optional `description`; and an `inputSchema` JSON Schema object with `"type": "object"`. An
invalid entry fails the request. Session files do not store the tools, so send them again when
reopening a session in a new process. A session that is already open keeps its original tools.

```json
{"_meta": {"hax": {"tools": [{
  "name": "lookup_order",
  "description": "Return the contents of an order.",
  "inputSchema": {
    "type": "object",
    "properties": {"order_id": {"type": "string"}},
    "required": ["order_id"]}}]}}}
```

When the model calls one, hax sends the client a `_hax/tool_call` request with `sessionId`,
`toolCallId`, `name`, and `arguments`, and waits. The client answers with MCP's result shape,
`{"content": [{"type": "text", "text": "..."}], "isError": false}`. hax joins the text parts for
the model and ignores other content. Text over `tool_output_cap` is truncated, as hax's own tool
output is. Setting `isError`, or sending a JSON-RPC error, passes the model `error:` and the
message.

- A client tool asks no permission: the client decides whether it runs.
- A client tool named `bash`, `edit`, `read`, `write`, or `task_wait` replaces the built-in for
  that session.
- A cancel while the client holds a call leaves the call unrun, and a late answer is dropped.
- A call the client has not answered within `acp.tool_timeout` (default 10 minutes) fails, and
  the model is told the client did not answer. While hax waits, the client's other requests
  queue behind the call.
- The answer must carry the request's `id`. hax also takes the same number sent as a string, or
  a null `id` on an error, and warns on stderr. It drops any other `id`, also with a warning.
- A line hax cannot parse, or one over 16 MiB, arriving while a call waits fails that call at
  once. So does an answer to the call that has neither `result` nor `error`, which gets no reply.
  The model is told what was wrong with the client's answer.
- When hax gives up on a call the client received, because of a cancel or the timeout, it sends
  a `_hax/tool_call_abandoned` notification with `sessionId`, `toolCallId`, and `reason`
  (`cancelled` or `timeout`). The client can stop the work; hax drops any answer that follows.
- Subagents do not see client tools.
- `initialize` reports `agentCapabilities._meta.hax.hostTools` when hax accepts client tools.

## REPL commands

Type `/help` for the authoritative live list.

| Command | Purpose |
| --- | --- |
| `/new [preset]` | Start a fresh conversation, optionally with a preset. `/clear` is an alias. |
| `/resume` | Pick a past session for this directory. |
| `/fork [n]` | Create a new session before an earlier prompt; `/fork 0` clones the current tip. |
| `/undo [n]` | Roll the conversation back to before an earlier prompt. |
| `/provider [id]` | Switch provider. |
| `/model [id]` | Switch the current provider's model. |
| `/effort [level]` | Set reasoning effort, when the model supports it. |
| `/preset [name]` | Apply a config-defined preset. |
| `/preset-save <name> [tint]` | Save the current provider/model/effort as a preset. |
| `/config [key [value]]` | Inspect settings or change one for this process. |
| `/compact [focus]` | Summarize older context, optionally emphasizing a focus. |
| `/copy` | Copy the latest assistant response. |
| `/tasks [kill <id>... \| kill all]` | List or stop background tasks. |
| `/session` | Show the session's selection and usage totals. |
| `/usage` | Query provider account/subscription usage when supported. |
| `/login [provider]` | Log in to a provider account with a hax-managed token (ChatGPT/codex). |
| `/logout [provider]` | Revoke and remove a hax-managed login. |
| `/help` | List commands and keyboard shortcuts. |

Without an argument, `/provider`, `/model`, and `/effort` open pickers, and the provider and model
pickers continue to the settings that depend on them. With an argument they switch directly:
`/provider <id>` starts on the provider's default model, or none until `/model` picks one, and
`/model <id>` keeps the current effort where the new model allows it. Model ids complete from the
provider's model list, fetched in the background; where that isn't available, open the `/model`
picker once.

Prefer `/fork` when trying an alternative: the original session stays intact. `/undo` has no redo;
the removed user turns still count toward the session's usage totals.

## Keyboard shortcuts

The editor supports common readline-style movement and history keys. Notable hax bindings:

| Key | Action |
| --- | --- |
| Enter | Submit; at a paused empty prompt, continue without adding a message. |
| Shift-Enter | Insert a newline in supported terminal setups. Otherwise, use Ctrl-J or Alt-Enter, or configure your terminal to send LF. |
| Up / Down | Recall previous/next prompts. |
| Ctrl-R | Search prompt history. |
| Esc | Pause after the current step so you can steer. |
| Esc Esc | Interrupt the model or running tool immediately. |
| Ctrl-C | Clear the current prompt; twice on an empty prompt quits. |
| Ctrl-D | Quit on an empty prompt. |
| Ctrl-L | Clear the screen and redraw the prompt. |
| Ctrl-G | Edit the prompt in `$VISUAL` or `$EDITOR`. |
| Ctrl-O | Open the rendered conversation in `$PAGER`. |
| Ctrl-T | Open the model-facing transcript in `$PAGER`. |
| Ctrl-V | Paste an image, or clipboard text when no image is available. |
| Tab | Complete a `/` command name or argument. |
| `@` + Tab | Choose a project file with `fzf`. |

Ctrl-O is the best view for reviewing what happened. Ctrl-T includes the system prompt, tool schemas,
model-visible tool calls/results, and post-compaction context; use it when diagnosing why the model
behaved a certain way. Both default to `less -R` when `$PAGER` is unset.

## Project instructions and context

Unless `--raw` is used, hax gives the model:

1. the built-in base prompt, plus configured prompt additions;
2. an Environment section with the working directory, platform, shell, model, Git root, and useful
   command-line tools;
3. discovered `AGENTS.md` instructions and skill descriptions; and
4. tools for reading, editing, writing, and running commands.

`AGENTS.md` is intended for stable instructions, not task-specific prompts. Useful contents include:

- build, test, lint, and formatting commands;
- where important modules live;
- project naming and structure conventions;
- commands or files that must not be changed;
- the expected validation before work is considered complete.

hax loads a global `~/.config/hax/AGENTS.md` first. In a Git worktree, it
then loads files from the repository root down to the current directory, allowing narrower rules to
follow broader ones. Outside Git, it considers only `./AGENTS.md`.

Skills are discovered at `<dir>/.agents/skills/<name>/SKILL.md`, searched in this order:

1. the current directory, then each parent up to the repository root (outside Git, only the current
   directory);
2. `~/.config/hax/skills/`, for skills meant only for hax;
3. `~/.agents/skills/`, the cross-agent location other tools install into and read from.

The directory name is the skill's name, and the first match for a name wins, so a nearer directory
shadows a wider one. hax only reads `~/.agents/skills` and never writes to it. The model sees each
skill's name and the `description` from the YAML front matter that opens its `SKILL.md`, and reads
the whole file when a task matches, so the description should say when to use the skill. A skill
should explain when and how to use a CLI or repeatable workflow; project policy usually belongs in
`AGENTS.md` instead.

Use `--bare` for a task that needs tools but should not receive project instructions, skills, or
subagent guidance. Use `--raw` only when you want a plain model chat with no tools. Individual
context sections can also be turned off with the `no_*` settings in
[configuration.md](./configuration.md).

## Files and images

Mention a file as ordinary prompt text, for example `@src/main.c`. With `fzf` installed, type an
`@`-prefixed fragment and press Tab to search project files. In a Git repository the picker includes
tracked and untracked-but-not-ignored files. `@../`, `@~/`, and absolute prefixes search from the
named directory. Selecting a file inserts its path; the model reads it only if needed.

Ctrl-V copies a clipboard image to a temporary file and inserts its path. On Linux and the BSDs
this requires `wl-paste` (Wayland) or `xclip` (X11); macOS works without an extra utility. If no
image is present, Ctrl-V pastes text. Image understanding also depends on the selected
model/provider; hax detects support when metadata is available, and `image_input` can override
detection.

## Sessions and prompt history

Non-empty conversations are recorded as JSONL session files under:

```text
~/.local/state/hax/sessions/<encoded-cwd>/
```

Sessions are scoped to the current directory. `-c`, `--resume`, and `/resume` therefore list the
sessions for where hax is running, not every repository. Sessions inactive for 30 days are removed
by default; set `session_retention_days` to another value or `0` to keep them indefinitely. The
file format is documented in [sessions.md](./sessions.md) and is safe to read from scripts.

Prompt history (Up, Ctrl-R) is scoped the same way: each directory keeps its own `history` file
beside its session files, so recall stays within the project.

Resuming restores the provider, model, effort, and preset last used by that conversation. A CLI
selection flag deliberately overrides the restored choice:

```sh
hax --resume=ID --model=other-model
hax --resume=ID --preset=review
```

The new selection is recorded in the resumed session. If its old provider or preset is unavailable,
hax reports the problem rather than silently choosing another backend: a one-shot run exits with an
error naming what the session recorded, while the REPL warns and resumes without it.

`--no-session` (or `no_session`) prevents new session and prompt-history writes. It does not hide
existing sessions or disable prompt recall.

## Running inside herdr

In a [herdr](https://herdr.dev) pane, the REPL reports its state to herdr: `working` during a turn
and `idle` at the prompt. Once the conversation is recorded, hax also reports
`hax --resume=<id>`, so herdr reopens the conversation after a restart. herdr runs that command
by name, so it starts the first `hax` on `PATH`. Quitting releases the pane. One-shot runs report
nothing.

## Pausing and steering

The first Esc requests a clean pause. Work already in flight normally finishes, including tool calls
and compaction, and hax returns to a prompt before the next model request. If the compaction ran
for a message you just sent, the message returns to the prompt unsent. At that prompt:

- press Enter on an empty line to continue;
- type a message to add new direction before the next model request; or
- use commands such as `/model`, `/compact`, or `/session` before continuing.

Esc again requests an immediate interrupt. Answer text already shown and completed tool activity
remain visible, but unfinished reasoning is discarded so it cannot confuse the next request. If the
model had not yet produced answer text or a tool call, the conversation is left unchanged; press
Enter on an empty line to retry. `max_turns` provides the same kind of periodic check-in after a
configured number of model round-trips. In one-shot mode, SIGUSR1 and SIGINT request the same
pause and interrupt from outside; see [One-shot mode](#one-shot-mode).

Resuming an interrupted conversation (`--resume`, `-c`, `/resume`) offers the same empty-Enter
continue at the first prompt.

A spinner that only waits, such as fetching models, usage, or model details, has nothing to pause:
the first Esc ends it and returns to the prompt. A message you just sent that was waiting on model
details comes back to the prompt unsent.

## Terminal notifications

hax tells the terminal whether it is working, waiting for you, done, or failed (OSC 7501), so
terminals that show program status can mark the tab that needs you. These reports never include
your prompts or the model's answers. Set `program_status` to `off` to stop them.

When hax finishes or stops after the terminal window lost focus, it also rings the bell. Until the
terminal reports a focus change, hax assumes you are watching, so a terminal that does not report
focus never rings; tmux reports it only with `set -g focus-events on`. Set `notify` to `bel` to ring
every time, to `osc9` for a desktop notification that previews the answer instead, or to `off` for
neither.

## Background tasks and delegation

Long-running commands may detach into managed background tasks instead of being killed at the bash
timeout. `/tasks` shows them. The model can wait for a task, collect its output, or stop it; completed
tasks are reported without polling. Tasks belong to the conversation and are stopped when you leave
it. In one-shot mode, tasks not awaited before the final answer are stopped.

Set `no_tasks` to disable this behavior and make command timeouts kill the command. Related timeout
and concurrency settings are listed under Tools and transport in
[configuration.md](./configuration.md#tools-and-transport).

When explicitly asked to use subagents, hax can run additional `hax -p` processes as background
tasks. They inherit the current provider/model/effort by default. Presets with a `description` are
advertised to the model as named roles; favorite-only presets remain private picker shortcuts. Keep
delegation for independent work that benefits from parallel context — ordinary small tasks are
faster and cheaper in one conversation.

Delegation has limits. By default a subagent may start its own subagents, but theirs refuse to
run (`subagent.max_depth`). You can also cap, for everything below one run, the number of
subagents started (`subagent.max_agents`), the tokens they use (`subagent.max_tokens`), and their
spend in US dollars (`subagent.max_cost`). Once a budget is spent:

- A running subagent finishes its current tool calls, then gets one more model request. That
  request tells it to stop using tools and give its final answer. Any tool call it makes anyway is
  refused. It prints the answer on stdout and the reason on stderr, then exits 1 with its
  conversation intact, so you can resume it. The extra request can overshoot the budget by one
  response per running subagent.
- A new subagent refuses to start, and the model is told to do the task itself.

Spend comes from the provider's reported cost or the model catalog's prices. When a response's
cost is unknown, a dollar budget counts as spent, so pair an unpriced model with
`subagent.max_tokens` instead. These limits guard against runaway delegation; they do not confine
a model that sets out to bypass them.

## Context, compaction, and usage

When hax finishes working on a prompt, it shows how long that took, the current context use, and
the conversation's spend so far, as far as the provider or model metadata can supply them. A `~`
marks estimated cost. One-shot runs print the same line on stderr when they finish.

`/session` shows the conversation's totals, including undone user turns and retried requests, with
a token row per model when models were switched; a resumed session shows the same totals. `/usage`
asks the provider for account-level usage, such as subscription limits or remaining credit, when
supported; `hax --usage` does the same without starting a conversation.

Automatic compaction summarizes the older part of the conversation as it nears a known context
window: at 85%, or earlier on a small window to leave room for the summary. It runs only when the
conversation goes on, so a conversation you leave is never summarized for nothing. Use `/compact`
earlier when the conversation has accumulated obsolete exploration, optionally naming what the
summary must preserve. Manual compaction works even when the model's context limit is unknown.

If the conversation outgrows the context window, even one whose size hax does not know, hax
compacts it and carries on; with automatic compaction off, `/compact` recovers it. A conversation
too large to summarize whole is shortened first, oldest detail first, so restate anything from
early on that still matters. If hax does not recognize a server's context-overflow error, add its
wording to the provider's `overflow_phrases` setting (see [providers.md](./providers.md)).

After three automatic compactions fail with none succeeding in between, hax stops trying and says
so. A successful `/compact`, a change of provider, model, effort, or any `/config` setting, `/undo`,
`/fork`, or a new conversation lets it try again.

For local servers, configure a context window large enough for the system prompt, project context,
conversation, and response. A small server-side context often appears as truncated answers rather
than a hax error; see the provider-specific notes in [providers.md](./providers.md).
