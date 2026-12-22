#!/usr/bin/env ruby
# frozen_string_literal: true

# 記事本文の Markdown リンク `[テキスト](URL)` を、指定した一覧に従って直す（ADR-0022）。
#
#   ref なし: リンクだった跡だけ残す → {{< deadlink "URL" >}}テキスト{{< /deadlink >}}
#   ref あり: ブログ内の記事に繋ぎ直す → [テキスト]({{< ref "posts/YYYYMM/UUID" >}})
#
# 入力JSON: [{"path": "content/posts/YYYYMM/UUID/index.md", "url": "http://...", "ref": "posts/YYYYMM/UUID"}, ...]
#
# 1件でも適用できないもの（リンクが見つからない・ref先がない等）があれば、何も書き換えずに終了する。
#
# Usage:
#   /opt/homebrew/opt/ruby/bin/ruby scripts/link_fixer.rb fixes.json --dry-run
#   /opt/homebrew/opt/ruby/bin/ruby scripts/link_fixer.rb fixes.json

require 'json'
require 'pathname'

ROOT = Pathname.new(__dir__).parent
dry_run = !ARGV.delete('--dry-run').nil?
abort "usage: #{$PROGRAM_NAME} fixes.json [--dry-run]" unless ARGV.size == 1

fixes = JSON.parse(File.read(ARGV[0], encoding: 'UTF-8'))
errors = []
contents = {}
changes = []

fixes.each do |fix|
  path, url, ref = fix.values_at('path', 'url', 'ref')
  file = ROOT / path
  unless file.file?
    errors << "ファイルがない: #{path}"
    next
  end
  if ref && !(ROOT / 'content' / ref / 'index.md').file?
    errors << "ref先の記事がない: #{ref} (#{path})"
    next
  end
  contents[path] ||= file.read(encoding: 'UTF-8')

  # テキスト内の対になった [] と改行は許し、空行はまたがない。
  # 画像 ![]() は対象外。URLの後ろの "title" 属性は落とす
  link_re = /(?<!!)\[(?<text>(?:\\.|(?!\n\s*\n)[^\[\]\\]|\[\g<text>\])+)\]\(#{Regexp.escape(url)}(?:[ \t]+"[^"\n]*")?\)/
  count = 0
  contents[path] = contents[path].gsub(link_re) do
    before = Regexp.last_match(0)
    text = before[1...before.rindex("](#{url}")].strip
    count += 1
    after = ref ? %([#{text}]({{< ref "#{ref}" >}})) : %({{< deadlink "#{url}" >}}#{text}{{< /deadlink >}})
    changes << [path, before, after]
    after
  end
  errors << "リンクが見つからない: #{url} (#{path})" if count.zero?
end

changes.each { |path, before, after| puts path, "  - #{before}", "  + #{after}" }
puts "#{changes.size}件 / #{changes.map(&:first).uniq.size}記事"

unless errors.empty?
  warn errors
  abort '適用できないものがあるため、何も書き換えていない'
end

if dry_run
  puts '(dry-run: 書き換えていない)'
else
  contents.each { |path, text| (ROOT / path).write(text) }
end
