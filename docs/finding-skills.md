# Finding skills

Where Skelf looks for skills, and when it shows one as off.

## The places

| Place | What it finds |
| :-- | :-- |
| `~/.claude/skills`, `~/.config/claude/skills`, `$CLAUDE_CONFIG_DIR`, `$XDG_CONFIG_HOME/claude` | Your own skills |
| `.agents/skills` in your home folder, `~/Dev` and projects | Skills installed with `npx skills`, with their source from its lock file |
| `plugins/` in Claude's config folder | The skills of installed plugins, and whether each plugin is on |
| `~/Library/Application Support/Claude` | The skills that come with the Claude app. Those built into Claude Code have no files, so Skelf keeps a list of them. |
| `~/Dev`, `~/Developer`, `~/Projects`, `~/code` and similar | Projects with a `.claude/skills` or `.agents/skills` folder |

Skelf watches these places and shows a change within moments.

## If one is missing

**Settings ▸ Skills** shows how many skills were found and where. From there you can search your whole home folder for projects kept somewhere else, or add a folder of your own to look in.

`SKILLS_DEV_DIR=…` changes the base folder of the installer, which is `~/Dev`.

## On, off and twice

A skill shows as off when Claude Code's settings turn it or its plugin off, or when the installer has no link for it in `.claude/skills`. The same skill in two places shows once.

## Who made it

A creator with two or more skills gets a folder. Skelf learns the creator from the plugin, the installer's records, or the skill's own files: its license, its repository, its source. What comes with Claude goes in a folder named Claude.
