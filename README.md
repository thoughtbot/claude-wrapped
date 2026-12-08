# Claude Wrapped

Your year with Claude Code, as a set of slides.

[See the demo](https://thoughtbot.github.io/claude-wrapped/), which shows example data.

![The final slide of Claude Wrapped, with example data](screenshot.png)

## Usage

You need Ruby 2.6 or later. The script uses no gems.

The script reads the files that Claude Code writes on your computer. It is tested with Claude Code in the terminal only. It cannot see chats on claude.ai or Claude Code sessions on the web, because those are not on your computer. The desktop app is not tested: the script needs `~/.claude/history.jsonl`, and stops with "No prompts found" without it.

```sh
git clone https://github.com/thoughtbot/claude-wrapped.git
cd claude-wrapped
bin/claude-wrapped --open
```

This writes `my-wrapped.html`, a copy of the page with your data inside it, and opens it in your browser.

To get only the data, run `bin/claude-wrapped > wrapped.json`. Then open `index.html` or [the demo](https://thoughtbot.github.io/claude-wrapped/), click "Open your wrapped.json" and select the file. The page does not read `wrapped.json` by itself, so it shows example data until you do this.

- `--year YYYY` selects a year. The default is the current year.
- `--claude-dir PATH` selects a directory other than `~/.claude`.
- The `m` key or the sound button turns the music off and on.
- The share button on the last slide makes an image of your summary. It opens the share sheet of your device, or copies the image, or downloads it.

## What the file holds

The script reads `~/.claude` and the git repos among your Claude projects. It sends nothing over the network, and the page uploads nothing.

`wrapped.json` holds totals and labels, and `my-wrapped.html` holds the same data. It holds no prompt text and no file paths. The labels are the names of your project folders, repos, skills, tools and slash commands, and the single words that you use 3 times or more in prompts. Read the file before you share it. Git ignores both files.

## How it works

- `bin/claude-wrapped` gathers the data. `index.html` presents it. `schema.json` defines the file between them.
- Prompts and times come from `~/.claude/history.jsonl`, for the whole year.
- Tools, models and tokens come from the session transcripts. Claude Code removes old transcripts, so this part often covers less than the year.
- Commits are your non-merge commits in those repos. A commit counts once when a rebase or a squash merge made a copy of it.
- The cost on the tokens slide is an estimate at the Claude API list prices. The prices are in `API_PRICES` in `index.html`.
- The page makes the music itself, so there are no audio files.

## Tests

```sh
ruby test/gather_test.rb
```

## License

Claude Wrapped is Copyright (c) thoughtbot, inc. It contains free software that may be redistributed under the terms specified in the [LICENSE](LICENSE.txt) file.

The page includes the Bowlby One and JetBrains Mono fonts, under the SIL Open Font License 1.1.

<!-- START /templates/footer.md -->

## About thoughtbot

![thoughtbot](https://thoughtbot.com/thoughtbot-logo-for-readmes.svg)

This repo is maintained and funded by thoughtbot, inc. The names and logos for
thoughtbot are trademarks of thoughtbot, inc.

We love open source software! See [our other projects][community]. We are
[available for hire][hire].

[community]: https://thoughtbot.com/community?utm_source=github&utm_medium=readme&utm_campaign=claude-wrapped
[hire]: https://thoughtbot.com/hire-us?utm_source=github&utm_medium=readme&utm_campaign=claude-wrapped

<!-- END /templates/footer.md -->
