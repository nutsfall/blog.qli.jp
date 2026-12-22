#!/usr/bin/env ruby
# frozen_string_literal: true

# 記事本文のリンクを、指定した一覧に従って直す（ADR-0022, ADR-0023）。
#
#   to も ref もなし: リンクだった跡だけ残す → {{< deadlink "URL" >}}テキスト{{< /deadlink >}}
#   to あり:          別のURL（Wayback Machineの保存版など）に繋ぐ → [テキスト](to)
#   ref あり:         ブログ内の記事に繋ぎ直す → [テキスト]({{< ref "posts/YYYYMM/UUID" >}})
#
# 対象は `[テキスト](URL)`、`<URL>`、地の文に書かれた素のURL。素のURLはURL自体をテキストにする。
# 画像の参照先とフロントマターは対象外。
#
# 入力JSON: [{"path": "content/posts/YYYYMM/UUID/index.md", "url": "http://...", "to": "https://..."}, ...]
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
  path, url, ref, to = fix.values_at('path', 'url', 'ref', 'to')
  file = ROOT / path
  unless file.file?
    errors << "ファイルがない: #{path}"
    next
  end
  if ref && !(ROOT / 'content' / ref / 'index.md').file?
    errors << "ref先の記事がない: #{ref} (#{path})"
    next
  end
  contents[path] ||= file.read(encoding: 'UTF-8').partition(/\A---\n.*?\n---\n/m)

  target = ref ? %({{< ref "#{ref}" >}}) : to&.gsub(/[()\s]/) { |c| format('%%%02X', c.ord) }
  rewrite = ->(text) { target ? "[#{text}](#{target})" : %({{< deadlink "#{url}" >}}#{text}{{< /deadlink >}}) }

  # 記事側では & が &amp; と書かれていることもある
  url_re = Regexp.escape(url).gsub('&', '&(?:amp;)?')
  # テキスト内の対になった [] と改行は許し、空行はまたがない。URLの後ろの "title" 属性は落とす
  link_re = /(?<!!)\[(?<text>(?:\\.|(?!\n\s*\n)[^\[\]\\]|\[\g<text>?\])+)\]\(<?#{url_re}>?(?:[ \t]+"[^"\n]*")?\)/
  auto_re = /<#{url_re}>/
  # 他のリンクのテキストやURLの一部、ショートコードの引数は除く
  bare_re = %r{(?<![\w/\[("'=<>\}])#{url_re}(?![\w/\-?=&%#~+:@]|[.,;][\w/]|[^\[\]\n]*\]\()}

  count = 0
  body = contents[path][2]
  [link_re, auto_re, bare_re].each do |re|
    body = body.gsub(re) do
      m = Regexp.last_match
      before = m[0]
      text = re == link_re ? before[1...before.rindex(/\]\(<?#{url_re}/)].strip : url
      count += 1
      after = rewrite.call(text)
      changes << [path, before, after]
      after
    end
  end
  contents[path][2] = body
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
  contents.each { |path, text| (ROOT / path).write(text.join) }
end
