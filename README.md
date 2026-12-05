# Skills.zip

**Use hundreds of agent skills without paying for them in every prompt.**
Skills.zip keeps your skills "zipped" outside the agent's context and lets the agent find and open only the one it needs, when it needs it. Built for [pi coding agent](https://pi.dev).

[Español](README.es.md)

## The problem

pi implements the [Agent Skills](https://agentskills.io/specification) standard. At startup it scans its skill folders (`~/.agents/skills`, packages, ...) and puts the **name, description and path of every skill** into the system prompt. The body of a skill is only read when it is used, but that catalog is paid in **every session, whether you use the skills or not**.

A few skills are fine. Hundreds are not. In a real setup with about 400 skills, one security collection alone (79 skills with long descriptions) added roughly **13,500 tokens** to every session, and a large package added tens of thousands more. Besides the cost, a huge catalog makes the model worse at choosing the right skill.

Note that `disable-model-invocation: true` does not help with this: it stops the model from picking a skill by itself, but pi's documentation describes no exception for it in the startup catalog. The only way to pay nothing for a skill is to not load it.

## How Skills.zip works

```
 pi startup                              when a task needs a skill
 ──────────                              ─────────────────────────
 ~/.agents/skills/                       agent: python3 -I ~/skills-zip/search.py react testing
   skills-zip/SKILL.md   <- only this      -> 8 best matches (~500 tokens)
                            is loaded    agent: cat <path>/SKILL.md
                            (~150 tokens)  -> follows it like a loaded skill
 ~/skills-zip/           <- NOT scanned
   CATALOG.md               by pi
   <collection>/<skill>/SKILL.md
   external.conf  -> skills of pi packages, kept where they are
```

1. **One small router skill** (`skills-zip`) is the only thing loaded at startup. Its description tells the agent to use it before technical tasks, when it wonders whether a skill exists, and when the user asks to add or move skills.
2. **The real skills live in `~/skills-zip`**, a folder pi does not scan, so they cost nothing at startup.
3. **`CATALOG.md`** indexes every stored skill (`name | description | path`). The agent never reads it whole: **`search.py`** ranks the matches (IDF-weighted, simple stemming) and prints only the top 8, about 2 KB.
4. The agent **reads the chosen `SKILL.md` with its normal file tools** and follows it. A skill is just text (plus optional `references/` and `scripts/`), so no registration in pi is needed.
5. Optionally, a block in **`AGENTS.md`** makes the agent search Skills.zip on its own before specialized work.

Skills.zip starts **empty**. You fill it with your own skills.

## Requirements

- [pi coding agent](https://pi.dev)
- `bash`, `git`, `python3`
- `node` (used to validate skill YAML with pi's own `yaml` package; pi itself needs Node 22+)

## Install

```bash
git clone https://github.com/fernando433566/skills.zip.git
cd skills.zip
./install.sh --agents-md     # drop --agents-md if you don't want AGENTS.md touched
```

Then run `/reload` in pi. The installer:

- copies the scripts to `~/skills-zip` (change it with `--home DIR` or `SKILLS_ZIP_HOME`),
- writes the router skill to `~/.agents/skills/skills-zip/SKILL.md`,
- with `--agents-md`, adds a marked block to `~/.pi/agent/AGENTS.md` (backup created; re-running replaces the block instead of duplicating it).

Re-run `./install.sh` after a `git pull` to update the scripts; stored skills are kept.

## Usage

You can do everything by asking the agent ("add `owner/repo` to Skills.zip", "move my skills to Skills.zip", "is there a skill for X?"). The router skill tells it which commands to run. By hand:

### Find a skill

```bash
python3 -I ~/skills-zip/search.py sql injection
python3 -I ~/skills-zip/search.py react testing -n 15
```

Descriptions are usually in English, so English keywords work best.

### Add new skills

```bash
bash ~/skills-zip/add_skill.sh owner/repo --dry-run          # fetch, validate, keep a copy in /tmp to review
bash ~/skills-zip/add_skill.sh owner/repo                    # every skill in the repo
bash ~/skills-zip/add_skill.sh owner/repo@skill-name         # one skill (skills.sh format)
bash ~/skills-zip/add_skill.sh https://github.com/owner/repo/tree/main/skills/foo
bash ~/skills-zip/add_skill.sh /path/to/local/skill --collection mine
```

The installer validates each `SKILL.md` with pi's YAML parser, refuses duplicate names (`--replace` to overwrite), lists any scripts so you can review them, records the source in `SOURCES.tsv` and rebuilds the index. Skills are third-party content: review them before installing.

### Move skills you already have

Loose skills (for example in `~/.agents/skills`):

```bash
bash ~/skills-zip/add_skill.sh ~/.agents/skills/some-skill --move --dry-run
bash ~/skills-zip/add_skill.sh ~/.agents/skills/some-skill --move
```

`--move` copies the skill into Skills.zip and deletes the original, so pi stops loading it. Point it at a folder with several skills to move them all.

Skills that come from a **pi package** (`packages` in `~/.pi/agent/settings.json`) should not be moved, because updating the package would bring them back. Instead:

```bash
python3 -I ~/skills-zip/import_package.py --list
python3 -I ~/skills-zip/import_package.py "git:github.com/owner/repo" --dry-run
python3 -I ~/skills-zip/import_package.py "git:github.com/owner/repo"
```

**Skills that belong to an extension cannot go into Skills.zip.** When a package ships an extension, its skills are usually the manual for that extension's tools and commands (for example, a `scheduled-tasks` skill that explains the extension's `scheduled_tasks` tools). If they are not loaded, the extension is still there but the model no longer knows when or how to use it. That dependency cannot be detected reliably from the code, so `import_package.py` **refuses packages that ship an extension** and prints the tools and commands the extension registers. If you are sure the extension does not need its skills (for example, it only adds hooks or a diagnostic command), confirm it with `--allow-extension`. `add_skill.sh --move` also refuses to move skills out of a package folder.

For packages without an extension (or confirmed with `--allow-extension`), this rewrites that package entry in `settings.json` to the object form with `"skills": []`, which [pi documents](https://github.com/earendil-works/pi/blob/main/packages/coding-agent/docs/packages.md) as "load none of that type": the package keeps its extensions, prompts (slash commands) and themes, and only its skills stop loading. The package's skill folders are added to `external.conf`, so they are still searchable from Skills.zip. A backup of `settings.json` is made; `--revert` undoes it.

Run `/reload` in pi after moving skills.

### Other commands

```bash
bash ~/skills-zip/regen.sh        # rebuild CATALOG.md (done automatically by the scripts)
```

`external.conf` lists extra folders to index without copying them (`Label=/path`, one per line).

## Files

| Path | What it is |
|---|---|
| `~/.agents/skills/skills-zip/SKILL.md` | The router skill, the only one loaded at startup |
| `~/skills-zip/CATALOG.md` | Index of every stored skill (generated) |
| `~/skills-zip/<collection>/<skill>/` | Stored skills |
| `~/skills-zip/external.conf` | Extra folders to index (pi packages, etc.) |
| `~/skills-zip/SOURCES.tsv` | Where each added skill came from |
| `~/skills-zip/search.py` | Ranked search, top N results |
| `~/skills-zip/add_skill.sh` | Add or move skills |
| `~/skills-zip/import_package.py` | Move the skills of a pi package into Skills.zip |
| `~/skills-zip/validate.cjs` | Validates SKILL.md frontmatter with pi's YAML parser |
| `~/skills-zip/regen.sh`, `gen_catalog.py` | Build the index |

## Good to know

- **Small or free models** sometimes ignore the instruction to search first. The `AGENTS.md` block helps; you can also just say "search Skills.zip for ...".
- **YAML gotcha:** pi parses frontmatter strictly. An unquoted `description` that contains `: ` fails with "Nested mappings are not allowed in compact mappings". Put the description in quotes.
- pi warns about descriptions longer than 1024 characters. Inside Skills.zip that no longer matters (they are not loaded at startup), and the index truncates them.
- If your `AGENTS.md` restricts where the agent may write, the block added by `--agents-md` includes the exception needed for Skills.zip.
- Skills that belong to an extension stay loaded: see [Move skills you already have](#move-skills-you-already-have).
- `npx skills update` may reinstall in `~/.agents/skills` a skill you moved out, if it was installed with `npx skills`.

## Uninstall

```bash
./uninstall.sh
```

It removes the router skill and the `AGENTS.md` block, and leaves `~/skills-zip` in place. If you used `import_package.py`, run it with `--revert` for each package first.

## License

[MIT](LICENSE)
