#!/usr/bin/env ruby
# frozen_string_literal: true

# content/posts/**/index.md のフロントマター title をNFCに正規化する。
# Mediumから来たタイトルは濁点・半濁点が分離したNFD（例: ヒ + U+3099）になっている（ADR-0021）。
#
# 安全策:
#   - title 行だけを書き換え、それ以外はバイト単位で不変であることをアサート
#   - 変更前後のtitleをYAMLとしてパースし、NFC正規化後に同一であることをアサート
#
# Usage:
#   /opt/homebrew/opt/ruby/bin/ruby scripts/title_nfc_normalizer.rb --dry-run
#   /opt/homebrew/opt/ruby/bin/ruby scripts/title_nfc_normalizer.rb

require 'pathname'
require 'yaml'
require 'optparse'

Encoding.default_external = Encoding::UTF_8
$stdout.set_encoding('UTF-8')

POSTS_DIR      = Pathname.new(__dir__).parent / 'content' / 'posts'
FRONTMATTER_RE = /\A(---\n)(.*?)(\n---\n)(.*)\z/m

dry_run = false
OptionParser.new do |opts|
  opts.banner = 'Usage: title_nfc_normalizer.rb [--dry-run]'
  opts.on('--dry-run', 'Preview without writing files') { dry_run = true }
end.parse!

count = 0
POSTS_DIR.glob('**/index.md').sort.each do |path|
  content = File.read(path, encoding: 'utf-8')
  m = content.match(FRONTMATTER_RE) or next
  fm = m[2]
  title_line = fm[/^title:.*$/] or next
  normalized = title_line.unicode_normalize(:nfc)
  next if normalized == title_line

  new_fm = fm.sub(title_line, normalized)
  new_content = "#{m[1]}#{new_fm}#{m[3]}#{m[4]}"

  old_title = YAML.safe_load(fm, permitted_classes: [Date, Time])['title'].to_s
  new_title = YAML.safe_load(new_fm, permitted_classes: [Date, Time])['title'].to_s
  raise "title mismatch: #{path}" unless old_title.unicode_normalize(:nfc) == new_title
  raise "unexpected diff: #{path}" unless new_content.sub(normalized, title_line) == content

  puts "#{path.relative_path_from(POSTS_DIR)}: #{new_title}"
  File.write(path, new_content, encoding: 'utf-8') unless dry_run
  count += 1
end

puts "---"
puts "#{dry_run ? '対象' : '正規化'}: #{count}件"
