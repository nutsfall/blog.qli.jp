#!/usr/bin/env ruby
# frozen_string_literal: true

# 太字にならず ** が記号のまま表示される箇所を直す（ADR-0023）。
#
# 対象:
#   - 閉じの ** の直前が「：」で直後が文字     **料金：**料金プラン → **料金**：料金プラン
#   - かぎ括弧ごと太字で、直後が文字           **「…」**という      → 「**…**」という
#   - エスケープされた **                      \*\*UXD\*\*          → **UXD**
#   - ** の内側に改行がある                    改行を ** の外に出す
#   - 相方のない **（ORPHANS に列挙）          ** を消す
#
# 安全策: ** とバックスラッシュ、空白、移動した記号のほかは変わらないことを、
#         記号類を除いた文字列の一致でアサートする。
#
# Usage:
#   /opt/homebrew/opt/ruby/bin/ruby scripts/bold_fixer.rb --dry-run
#   /opt/homebrew/opt/ruby/bin/ruby scripts/bold_fixer.rb

require 'pathname'
require 'optparse'

Encoding.default_external = Encoding::UTF_8
$stdout.set_encoding('UTF-8')

POSTS_DIR      = Pathname.new(__dir__).parent / 'content' / 'posts'
FRONTMATTER_RE = /\A(---\n.*?\n---\n)(.*)\z/m

COLON_BOLD   = /^(\*\*[^*\n]+?)([：:])\*\*(?=\S)/
COLON_BROKEN = /^\*\*[^*\n]+?[：:]\*\*(?=[\p{L}\p{N}])/
QUOTE_BROKEN = /\*\*「([^*「」\n]+)」\*\*(?=[\p{L}\p{N}])/

# どこまで太字にしたかったか分からないので、** を消すだけにする
ORPHANS = {
  '200609/5fb1e1ed-f604-46f7-a00a-23f0980f7b14' =>
    ['**いわゆる', '入れてます。**', '**16"の場合', 'トラバください。**'],
  '202312/92149fd8-c59d-4c86-a7b6-c91276db5a44' => ['パースペクティブ**]']
}.freeze

def fix(body, key)
  s = body.dup
  # 記事内で「：」の扱いが混ざらないよう、壊れた箇所がある記事では全部そろえる
  s = s.gsub(COLON_BOLD, '\1**\2') if s.match?(COLON_BROKEN)
  s = s.gsub(QUOTE_BROKEN, '「**\1**」')
  s = s.gsub('\*\*', '**')
  s = s.gsub(/^\*\*  \n(?=\S[^*\n]*\*\*)/, "\n**")
  s = s.gsub(/^\*\*([^*\n]+?)  \n\*\*(?=\S)/, "**\\1**  \n")
  ORPHANS.fetch(key, []).each { |t| s = s.sub(t) { t.delete('*') } }
  s
end

def skeleton(text)
  text.gsub(/[*\\\s：:「」]/, '')
end

dry_run = false
OptionParser.new do |opts|
  opts.banner = 'Usage: bold_fixer.rb [--dry-run]'
  opts.on('--dry-run', 'Preview without writing files') { dry_run = true }
end.parse!

count = 0
POSTS_DIR.glob('**/index.md').sort.each do |path|
  content = File.read(path, encoding: 'utf-8')
  m = content.match(FRONTMATTER_RE) or next
  key = path.dirname.relative_path_from(POSTS_DIR).to_s
  body = fix(m[2], key)
  next if body == m[2]
  raise "unexpected diff: #{path}" unless skeleton(body) == skeleton(m[2])

  puts key
  (body.lines - m[2].lines).each { |l| puts "    #{l.strip[0, 60]}" }
  File.write(path, m[1] + body, encoding: 'utf-8') unless dry_run
  count += 1
end

puts '---'
puts "#{dry_run ? '対象' : '修正'}: #{count}件"
