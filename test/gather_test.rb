# frozen_string_literal: true

require "minitest/autorun"
require "fileutils"
require "json"
require "open3"
require "rbconfig"
require "tmpdir"
require_relative "schema_checker"

class GatherTest < Minitest::Test
  ROOT = File.expand_path("..", __dir__)
  SCRIPT = File.join(ROOT, "bin", "claude-wrapped")
  FIXTURE = File.join(ROOT, "test", "fixtures", "claude")
  SCHEMA = JSON.parse(File.read(File.join(ROOT, "schema.json")))
  GIT_ENVIRONMENT = { "GIT_CONFIG_GLOBAL" => File::NULL, "GIT_CONFIG_NOSYSTEM" => "1", "TZ" => "UTC" }.freeze

  def test_output_validates_against_the_schema
    assert_empty SchemaChecker.new(SCHEMA).errors(wrapped)
  end

  def test_schema_checker_accepts_the_example_and_rejects_a_broken_document
    page = File.read(File.join(ROOT, "index.html"))
    example = JSON.parse(page[%r{<script type="application/json" id="example-data">(.*?)</script>}m, 1])
    too_long = example.merge("projects" => [example["projects"][0].merge("name" => "a" * 101)])
    assert_equal ["$.projects[0].name is longer than 100 characters"], SchemaChecker.new(SCHEMA).errors(too_long)
    broken = example.merge("version" => 2, "tools" => "none", "extra" => true)
    broken["volume"] = example["volume"].merge("prompts_by_month" => [1, 2.5]).reject { |key, _| key == "prompts" }

    assert_empty SchemaChecker.new(SCHEMA).errors(example)
    assert_equal(
      [
        "$.extra is not allowed",
        "$.version is not 1",
        "$.volume.prompts is missing",
        "$.volume.prompts_by_month has fewer than 12 items",
        "$.volume.prompts_by_month[1] is not of type integer",
        "$.tools is not of type [\"object\", \"null\"]"
      ].sort,
      SchemaChecker.new(SCHEMA).errors(broken).sort
    )
  end

  def test_top_level
    assert_equal 1, wrapped["version"]
    assert_equal 2025, wrapped["year"]
    assert_match(/\A\d{4}-\d{2}-\d{2}\z/, wrapped["generated_at"])
  end

  def test_volume_counts_only_the_prompts_of_the_year
    assert_equal(
      {
        "prompts" => 18,
        "sessions" => 6,
        "projects" => 5,
        "active_days" => 9,
        "prompts_by_month" => [9, 0, 4, 0, 0, 5, 0, 0, 0, 0, 0, 0],
        "busiest_day" => { "date" => "2025-01-09", "prompts" => 4 }
      },
      wrapped["volume"]
    )
  end

  def test_projects_fold_claude_worktrees_into_their_repo
    assert_equal(
      [
        { "name" => "teapot", "prompts" => 9, "sessions" => 2 },
        { "name" => "moonbase", "prompts" => 4, "sessions" => 1 },
        { "name" => "garden-hotfix", "prompts" => 2, "sessions" => 1 },
        { "name" => "pixel-garden", "prompts" => 2, "sessions" => 2 },
        { "name" => "garden-copy", "prompts" => 1, "sessions" => 1 }
      ],
      wrapped["projects"]
    )
  end

  def test_rhythm
    hours = Array.new(24, 0)
    hours[2] = 1
    hours[8] = 3
    hours[9] = 3
    hours[10] = 1
    hours[12] = 5
    hours[14] = 3
    hours[16] = 1
    hours[23] = 1

    assert_equal(
      {
        "prompts_by_weekday" => [7, 5, 1, 4, 0, 0, 1],
        "prompts_by_hour" => hours,
        "longest_streak" => { "days" => 4, "from" => "2025-01-06", "to" => "2025-01-09" },
        "latest_prompt" => { "time" => "02:41", "date" => "2025-01-09" },
        "longest_session" => { "prompts" => 5, "hours" => 62.8, "project" => "teapot" }
      },
      wrapped["rhythm"]
    )
  end

  def test_voice
    assert_equal(
      {
        "first_words" => [],
        "one_word_prompts" => [],
        "slash_commands" => [],
        "question_share" => 0.222,
        "please" => 1,
        "thanks" => 1,
        "corrections" => { "no" => 1, "dont" => 2, "wait" => 1, "actually" => 1, "why" => 2 },
        "typos" => ranked("teh" => 2, "shoudl" => 1)
      },
      wrapped["voice"]
    )
  end

  def test_voice_lists_only_the_words_and_commands_used_three_times_or_more
    Dir.mktmpdir do |claude_dir|
      texts = ["yes", "Yes!", "YES.", "yes"] + ["continue", "Continue", "continue?"] + ["hunter"] * 2 + ["/clear"] * 3 + ["/once"] + ["why now?"] * 3
      write_history(claude_dir, texts, "/home/ada/code/teapot")
      voice = run_script("--year", "2025", "--claude-dir", claude_dir)["voice"]

      assert_equal ranked("yes" => 4, "continue" => 3, "why" => 3), voice["first_words"]
      assert_equal ranked("yes" => 4, "continue" => 3), voice["one_word_prompts"]
      assert_equal ranked("/clear" => 3), voice["slash_commands"]
    end
  end

  def test_a_label_is_cut_to_one_hundred_characters
    Dir.mktmpdir do |claude_dir|
      write_history(claude_dir, ["hello"], "/home/ada/code/#{'a' * 120}")
      output = run_script("--year", "2025", "--claude-dir", claude_dir)

      assert_equal "a" * 100, output["projects"][0]["name"]
      assert_equal "a" * 100, output["rhythm"]["longest_session"]["project"]
    end
  end

  def test_setup
    assert_equal(
      {
        "memories" => { "total" => 4, "feedback" => 2, "project" => 1, "reference" => 1, "user" => 0 },
        "skills" => 2,
        "rules_lines" => 9,
        "hooks" => 3
      },
      wrapped["setup"]
    )
  end

  def test_tools_count_each_call_of_the_year_once
    assert_equal(
      {
        "from" => "2025-01-06",
        "to" => "2025-02-10",
        "total_calls" => 5,
        "top" => ranked("Bash" => 2, "Agent" => 1, "Read" => 1, "Skill" => 1),
        "skills" => ranked("code-review" => 1),
        "subagents" => 1
      },
      wrapped["tools"]
    )
  end

  def test_models_count_each_message_once_and_skip_synthetic_ones
    assert_equal(
      {
        "top" => [
          {
            "name" => "claude-opus-4-1", "share" => 0.75,
            "input" => 16, "output" => 27, "cache_read" => 49, "cache_write_5m" => 38, "cache_write_1h" => 0
          },
          {
            "name" => "claude-haiku-4-5", "share" => 0.25,
            "input" => 100, "output" => 200, "cache_read" => 400, "cache_write_5m" => 50, "cache_write_1h" => 250
          }
        ],
        "tokens" => { "total" => 1130, "output" => 227, "cache_read" => 449 }
      },
      wrapped["models"]
    )
  end

  def test_git_counts_the_non_merge_commits_of_the_person_once_for_each_repo_squash_and_rebase
    assert_equal(
      {
        "commits" => 5,
        "repos" => 1,
        "top_repos" => ranked("pixel-garden" => 5),
        "busiest_day" => { "date" => "2025-03-10", "commits" => 2 },
        "subject_first_words" => ranked("Add" => 3, "Fix" => 1),
        "lines_added" => 8,
        "lines_deleted" => 1
      },
      wrapped["git"]
    )
  end

  def test_output_holds_no_prompt_text_paths_emails_or_secrets
    output = JSON.generate(wrapped)
    prompts = File.readlines(File.join(FIXTURE, "history.jsonl")).map { |line| JSON.parse(line)["display"] }
    long_prompts = prompts.select { |prompt| prompt.include?(" ") }
    private_fragments = %w[
      sk-ant SECRET example.com /home/ada file.txt kettle build config deploy garden\ changes
      ada@example.com grace@example.com spout routes
    ] + [self.class.workspace]

    (long_prompts + private_fragments).each do |text|
      refute_includes output, text
    end
  end

  def test_a_claude_dir_with_no_transcripts_gives_null_tools_and_models
    Dir.mktmpdir do |claude_dir|
      File.write(
        File.join(claude_dir, "history.jsonl"),
        JSON.generate("display" => "hello", "timestamp" => 1_736_154_000_000, "project" => "/home/ada/code/teapot", "sessionId" => "s1") + "\n"
      )
      output = run_script("--year", "2025", "--claude-dir", claude_dir)

      assert_nil output.fetch("tools")
      assert_nil output.fetch("models")
      assert_nil output.fetch("git")
      assert_equal 1, output["volume"]["prompts"]
      assert_equal({ "total" => 0, "feedback" => 0, "project" => 0, "reference" => 0, "user" => 0 }, output["setup"]["memories"])
      assert_empty SchemaChecker.new(SCHEMA).errors(output)
    end
  end

  def test_a_line_that_claude_code_is_still_writing_is_skipped
    Dir.mktmpdir do |claude_dir|
      prompt = JSON.generate("display" => "hello", "timestamp" => 1_736_154_000_000, "project" => "/home/ada/code/teapot", "sessionId" => "s1")
      File.write(File.join(claude_dir, "history.jsonl"), "#{prompt}\n\n#{prompt[0, 40]}")
      FileUtils.mkdir_p(File.join(claude_dir, "projects", "teapot"))
      File.write(File.join(claude_dir, "projects", "teapot", "s1.jsonl"), '{"type":"assistant","message":{"model":"claude-op')
      output = run_script("--year", "2025", "--claude-dir", claude_dir)

      assert_equal 1, output["volume"]["prompts"]
      assert_nil output.fetch("tools")
    end
  end

  def test_rules_files_that_import_each_other_count_once
    Dir.mktmpdir do |claude_dir|
      prompt = JSON.generate("display" => "hello", "timestamp" => 1_736_154_000_000, "project" => "/home/ada/code/teapot", "sessionId" => "s1")
      File.write(File.join(claude_dir, "history.jsonl"), "#{prompt}\n")
      File.write(File.join(claude_dir, "CLAUDE.md"), "@more.md\n")
      File.write(File.join(claude_dir, "more.md"), "Be kind.\n@CLAUDE.md\n")
      output = run_script("--year", "2025", "--claude-dir", claude_dir)

      assert_equal 3, output["setup"]["rules_lines"]
    end
  end

  def test_a_project_in_a_folder_of_a_repo_counts_the_commits_of_that_repo
    Dir.mktmpdir do |claude_dir|
      folder = File.join(self.class.workspace, "pixel-garden", "docs")
      FileUtils.mkdir_p(folder)
      prompt = JSON.generate("display" => "hello", "timestamp" => 1_736_154_000_000, "project" => folder, "sessionId" => "s1")
      File.write(File.join(claude_dir, "history.jsonl"), "#{prompt}\n")
      output = run_script("--year", "2025", "--claude-dir", claude_dir)

      assert_equal 5, output["git"]["commits"]
    end
  end

  def test_commits_with_the_same_time_and_subject_in_two_repos_count_twice
    Dir.mktmpdir do |folder|
      repos = %w[api web].map { |name| File.join(File.realpath(folder), name) }
      repos.each do |repo|
        FileUtils.mkdir_p(repo)
        self.class.git(repo, "init", "--quiet", "--initial-branch=main")
        self.class.git(repo, "config", "user.email", "ada@example.com")
        self.class.git(repo, "config", "user.name", "Ada")
        self.class.commit(repo, "Update dependencies", { "lock.txt" => "#{File.basename(repo)}\n" }, authored: "2025-04-01T09:00:00")
      end
      claude_dir = File.join(folder, "claude")
      FileUtils.mkdir_p(claude_dir)
      lines = repos.map { |repo| JSON.generate("display" => "hello", "timestamp" => 1_736_154_000_000, "project" => repo, "sessionId" => "s1") }
      File.write(File.join(claude_dir, "history.jsonl"), lines.join("\n") + "\n")
      output = run_script("--year", "2025", "--claude-dir", claude_dir)

      assert_equal 2, output["git"]["commits"]
      assert_equal 2, output["git"]["repos"]
    end
  end

  def test_the_script_tells_the_person_to_load_the_file_into_the_page
    _output, error, _status = Open3.capture3(GIT_ENVIRONMENT, RbConfig.ruby, SCRIPT, "--year", "2025", "--claude-dir", FIXTURE)

    assert_match(/click "Open your wrapped.json" and select the file/, error)
  end

  def test_open_writes_a_page_that_holds_the_data_and_opens_it
    Dir.mktmpdir do |directory|
      opened = File.join(directory, "opened")
      %w[open xdg-open].each do |command|
        File.write(File.join(directory, command), %(#!/bin/sh\necho "$1" > "#{opened}"\n))
        File.chmod(0o755, File.join(directory, command))
      end
      environment = GIT_ENVIRONMENT.merge("PATH" => "#{directory}:#{ENV["PATH"]}")

      output, error, status = Open3.capture3(environment, RbConfig.ruby, SCRIPT, "--open", "--year", "2025", "--claude-dir", File.join(self.class.workspace, "claude"), chdir: directory)

      assert status.success?, error
      page = File.read(File.join(directory, "my-wrapped.html"))
      own_data = JSON.parse(page[%r{<script type="application/json" id="own-data">(.*?)</script>}m, 1])
      assert_equal wrapped, own_data
      assert_includes page, '<script type="application/json" id="example-data">'
      assert_match(/Wrote .*my-wrapped\.html/, output)
      assert_equal "my-wrapped.html\n", File.read(opened)
    end
  end

  def test_a_year_with_no_prompts_exits_with_a_message
    output, error, status = Open3.capture3(RbConfig.ruby, SCRIPT, "--year", "1999", "--claude-dir", FIXTURE)

    refute status.success?
    assert_empty output
    assert_match(/No prompts found for 1999/, error)
  end

  def self.workspace
    @workspace ||= build_workspace
  end

  def self.build_workspace
    workspace = File.realpath(Dir.mktmpdir("claude-wrapped-test"))
    Minitest.after_run { FileUtils.remove_entry(workspace) }
    repo = File.join(workspace, "pixel-garden")
    hotfix = File.join(workspace, "garden-hotfix")
    clone = File.join(workspace, "garden-copy")
    build_repo(repo, hotfix)
    git(workspace, "clone", "--quiet", repo, clone)
    git(clone, "config", "user.email", "ada@example.com")

    claude_dir = File.join(workspace, "claude")
    FileUtils.cp_r(FIXTURE, claude_dir)
    history = File.join(claude_dir, "history.jsonl")
    File.write(history, File.read(history).gsub("{{REPO}}", repo).gsub("{{HOTFIX}}", hotfix).gsub("{{CLONE}}", clone))
    workspace
  end

  def self.build_repo(repo, hotfix)
    FileUtils.mkdir_p(repo)
    git(repo, "init", "--quiet", "--initial-branch=main")
    git(repo, "config", "user.email", "ada@example.com")
    git(repo, "config", "user.name", "Ada")

    commit(repo, "Add the year before", { "old.txt" => "old\n" }, authored: "2024-12-30T12:00:00", committed: "2025-01-05T12:00:00")
    commit(repo, "Add teapot", { "a.txt" => "one\ntwo\nthree\n" }, authored: "2025-03-10T12:00:00")
    commit(repo, "Fix spout", { "a.txt" => "one\n2\nthree\n" }, authored: "2025-03-10T13:00:00")
    git(repo, "checkout", "--quiet", "-b", "side")
    commit(repo, "Add lid", { "b.txt" => "lid\nknob\n" }, authored: "2025-06-01T12:00:00")
    git(repo, "checkout", "--quiet", "main")
    commit(repo, "Remove handle", { "a.txt" => "one\n2\n" }, authored: "2025-06-02T12:00:00", email: "grace@example.com")
    commit(repo, "[wip] Tune spout", { "c.txt" => "tune\n" }, authored: "2025-06-03T12:00:00")
    git(repo, "branch", "--quiet", "unmerged-copy", "side")
    git(repo, "checkout", "--quiet", "-b", "saucer")
    commit(repo, "Add saucer", { "d.txt" => "saucer\n" }, authored: "2025-07-01T12:00:00")
    git(repo, "checkout", "--quiet", "main")
    commit(repo, "Add saucer (#7)", { "d.txt" => "saucer\n" }, authored: "2025-07-02T12:00:00")
    git(repo, "checkout", "--quiet", "-b", "rebased-lid")
    commit(repo, "Add lid", { "e.txt" => "lid\nknob\n" }, authored: "2025-06-01T12:00:00", committed: "2025-07-03T12:00:00")
    git(repo, "checkout", "--quiet", "main")
    merge_environment = { "GIT_AUTHOR_DATE" => "2025-06-04T12:00:00+0000", "GIT_COMMITTER_DATE" => "2025-06-04T12:00:00+0000" }
    git(repo, "merge", "--quiet", "--no-ff", "-m", "Merge side", "side", environment: merge_environment)

    git(repo, "worktree", "add", "--quiet", File.join(repo, ".claude", "worktrees", "calm-fox"), "side")
    git(repo, "worktree", "add", "--quiet", "--detach", hotfix)
  end

  def self.commit(repo, subject, files, authored:, committed: authored, email: "ada@example.com")
    files.each { |name, content| File.write(File.join(repo, name), content) }
    git(repo, "add", ".")
    environment = {
      "GIT_AUTHOR_EMAIL" => email,
      "GIT_AUTHOR_DATE" => "#{authored}+0000",
      "GIT_COMMITTER_DATE" => "#{committed}+0000"
    }
    git(repo, "commit", "--quiet", "-m", subject, environment: environment)
  end

  def self.git(repo, *arguments, environment: {})
    output, status = Open3.capture2e(GIT_ENVIRONMENT.merge(environment), "git", "-C", repo, *arguments)
    raise "git #{arguments.join(' ')} failed: #{output}" unless status.success?
  end

  private

  def wrapped
    @@wrapped ||= run_script("--year", "2025", "--claude-dir", File.join(self.class.workspace, "claude"))
  end

  def write_history(claude_dir, texts, project)
    lines = texts.map do |text|
      JSON.generate("display" => text, "timestamp" => 1_736_154_000_000, "project" => project, "sessionId" => "s1")
    end
    File.write(File.join(claude_dir, "history.jsonl"), lines.join("\n") + "\n")
  end

  def run_script(*arguments)
    output, error, status = Open3.capture3(GIT_ENVIRONMENT, RbConfig.ruby, SCRIPT, *arguments)
    assert status.success?, error
    JSON.parse(output)
  end

  def ranked(counts)
    counts.map { |name, count| { "name" => name, "count" => count } }
  end
end
