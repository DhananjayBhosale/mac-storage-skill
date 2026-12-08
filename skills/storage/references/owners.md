# Finding and informing the owners of project data

Project data (checkouts, worktrees, build folders, test output, simulators and emulators made for a project) belongs to the agent session or thread that works on that project. This file explains how to find that owner and tell them what you measured. The rule is the same everywhere: **inform, never delete, never ask or push them to delete.** Use the message template in `SKILL.md` unchanged.

## Matching data to an owner

- **Worktrees and checkouts:** a session owns the folder it works in. Agent tools usually create worktrees in their own folder (see below), so the path often names the tool and the project.
- **Build folders and test output:** they belong to the checkout they are in.
- **Simulators and emulators:** their names often contain the project name (for example "Example App iOS" or "Example_API36"). Search sessions for that name.
- **Several sessions on one project:** inform the one that owns the main checkout, or the most recently active one, and give the whole project's sizes. Do not message every session.
- **No owner found:** the project goes to the human's decisions list.

## T3 Code

T3 Code threads can message each other, so inform owners directly.

- Worktrees live in `~/.t3/worktrees/<project>/<worktree>`. T3 Code creates and removes them. Never remove one by hand and never clear files inside one; archiving a finished thread in T3 Code removes its worktree, and that is the human's action.
- The T3 tools may be deferred. Load them first (for example with ToolSearch).
- **Find owners:** `t3_thread_list` with `allProjects: true` (add `statuses` to see which are running), and `t3_thread_search` with the project name, worktree folder name, or simulator or emulator name. `t3_worktree_list` with a `threadId` shows that thread's checkout paths.
- **Inform:** `t3_thread_send` with `mode: "auto"`, one message per owning thread. `auto` starts an idle thread, steers a running one, or queues. Never use `restart`.
- Each message wakes or steers that thread and uses its account's usage, so send one message per project, never one per item. Do not message archived threads: their leftover data goes to the human's decisions list.
- In the report, name each thread by the `link` T3 Code returns.
- A scheduled or headless run cannot message. List the owners in the report instead.

## Claude Code

- Worktrees made with `claude --worktree` are usually inside the repository, in `.claude/worktrees/<name>`.
- If your session has the `ListAgents` and `SendMessage` tools, list the other local sessions, match them to projects by their working folder, and send each owner the template.
- Without those tools, sessions cannot message each other. List each project with its sizes in the report, and say which session folder it belongs to if you can tell.
- Session history lives in the Claude config folder (`~/.claude`, or the folder `CLAUDE_CONFIG_DIR` names). It holds sign-ins and transcripts: measure it, never delete inside it. Its size is a decision for the human.

## Codex, Cursor and other agents

- These tools do not offer a way for one session to message another. List each project with its sizes in the report for the human.
- Their worktrees and history are their own data, for example `~/.codex` for Codex and `~/.cursor` for Cursor. Measure them with `scan.sh --extra`, never delete inside them, and report their size as a decision for the human.

## No agent tool at all

Running the scripts by hand, or from a scheduled job: there is nobody to message. Put every project's data in the decisions list.
